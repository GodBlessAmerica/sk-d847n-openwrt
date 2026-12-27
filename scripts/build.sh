#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
umask 077
export LC_ALL=C
TOP=$(cd "$(dirname "$0")/.." && pwd)
WORK="$TOP/work"
MODE=${1:-}
case "$MODE" in bootstrap|device|kit) ;; *) echo "Usage: NPU_FIRMWARE=/path/to/mcode.bin $0 bootstrap|device [private-eeprom.bin] OR $0 kit" >&2; exit 2;; esac
[[ $EUID != 0 ]] || { echo "Run as a regular build user, not root" >&2; exit 2; }
verify() { printf '%s  %s\n' "$1" "$2" | sha256sum -c -; }
if [[ $MODE != kit ]]; then
[[ -n ${NPU_FIRMWARE:-} && -f $NPU_FIRMWARE ]] || { echo "Supply the exact authorized NPU firmware locally via NPU_FIRMWARE" >&2; exit 2; }
NPU_FIRMWARE=$(realpath "$NPU_FIRMWARE")
verify 056da8ecb66d8aa13248eb974a87b81ad97d96507fc5c526edbe2b98cc992b40 "$NPU_FIRMWARE"
fi
if [[ $MODE != device && $# != 1 ]]; then echo "Unexpected extra arguments" >&2; exit 2; fi
if [[ $MODE == device ]]; then
    [[ $# == 2 && -f $2 ]] || { echo "Supply this unit's extracted EEPROM as argument 2" >&2; exit 2; }
    EEPROM=$(realpath "$2")
    [[ $(wc -c < "$EEPROM") == 4096 && $(od -An -tx1 -N2 "$EEPROM" | tr -d ' \n') == 1679 ]] || { echo "Invalid MT7916 calibration file" >&2; exit 2; }
fi
for c in git make gcc python3 curl tar patch cpio dtc fdtput fdtget mkimage gzip sha256sum; do command -v "$c" >/dev/null || { echo "Missing host command: $c" >&2; exit 2; }; done
JOBS=${JOBS:-$(nproc)}
mkdir -p "$WORK"
OW="$WORK/openwrt"
REF="$WORK/zwrt"
L="$WORK/linux-7.3.10"
FW="$WORK/firmware-$MODE"
OUT="$WORK/out-$MODE"
[[ ! -e $OUT && ! -e $FW ]] || { echo "Move previous $OUT and $FW aside before rebuilding (no automatic deletion)" >&2; exit 2; }
mkdir -p "$FW/zte/zx279133" "$OUT"
if [[ $MODE != kit ]]; then cp "$NPU_FIRMWARE" "$FW/zte/zx279133/mcode_intel.bin"; fi
pin_clone() {
    local url=$1 commit=$2 dir=$3
    if [[ ! -d $dir/.git ]]; then
        git init "$dir"
        git -C "$dir" remote add origin "$url"
        git -C "$dir" fetch --depth 1 origin "$commit"
        git -C "$dir" checkout --detach FETCH_HEAD
    fi
    [[ $(git -C "$dir" rev-parse HEAD) == "$commit" ]] || { echo "Unexpected checkout: $dir" >&2; exit 1; }
}
pin_clone https://github.com/openwrt/openwrt.git 64900e756efa667774214f9c6b17c113222e01f7 "$OW"
pin_clone https://github.com/fxfall/ZWRT.git b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67 "$REF"
if git -C "$OW" apply --check "$TOP/patches/openwrt-mtd-utils.patch" 2>/dev/null; then
    git -C "$OW" apply "$TOP/patches/openwrt-mtd-utils.patch"
else
    git -C "$OW" apply --reverse --check "$TOP/patches/openwrt-mtd-utils.patch"
fi
(
    cd "$OW"
    cp "$TOP/config/feeds.conf" feeds.conf
    ./scripts/feeds update -a
    ./scripts/feeds install -a
    # The pinned feed has a weechat choice dependency cycle, not needed here.
    ./scripts/feeds uninstall luci-app-weechat
    cp "$TOP/config/openwrt.config" .config
    printf '\nCONFIG_TARGET_ROOTFS_INITRAMFS=y\n' >> .config
    make defconfig
    make -j"$JOBS" download
    make -j"$JOBS"
)
BIN="$OW/bin/targets/armsr/armv8"
TC=$(find "$OW/staging_dir" -maxdepth 1 -type d -name 'toolchain-aarch64_generic_gcc-14.3.0_musl' -print -quit)
[[ -n $TC && -x $TC/bin/aarch64-openwrt-linux-musl-gcc ]]
export STAGING_DIR="$OW/staging_dir/target-aarch64_generic_musl"
export PATH="$TC/bin:$PATH"
CROSS=aarch64-openwrt-linux-musl-
if [[ $MODE == device || $MODE == kit ]]; then
    mkdir -p "$FW/mediatek"
    (
        cd "$OW"
        make package/kernel/mt76/download V=s
        make package/firmware/wireless-regdb/download V=s
    )
    MT="$OW/dl/mt76-2026.03.19~39c960c3.tar.zst"
    REG="$OW/dl/wireless-regdb-2026.09.03.tar.xz"
    verify 7a9f8ea21eee5324e6638ace627dd305b3650ae6ca86109317d9ee83702140eb "$MT"
    verify b22e0901227b820cd1c280abe681a15b773a5103a5e10dc442e94ebb34cbf58d "$REG"
    if [[ $MODE == device ]]; then
    for f in mt7916_wa.bin mt7916_wm.bin mt7916_rom_patch.bin; do
        tar -xOf "$MT" "mt76-2026.03.19~39c960c3/firmware/$f" > "$FW/mediatek/$f"
    done
    cp "$EEPROM" "$FW/mediatek/mt7916_eeprom.bin"
    fi
    tar -xOf "$REG" wireless-regdb-2026.09.03/regulatory.db > "$FW/regulatory.db"
    tar -xOf "$REG" wireless-regdb-2026.09.03/regulatory.db.p7s > "$FW/regulatory.db.p7s"
fi
# The source is copied and patched once; no vendor binaries are committed here.
if [[ ! -f "$L/.skd847n-patched" ]]; then
    [[ ! -e $L ]] || { echo "Incomplete kernel tree; move it aside and retry" >&2; exit 1; }
    TAR="$WORK/linux-7.3.10.tar.xz"
    if [[ ! -f $TAR ]]; then
        curl -fL --retry 3 https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.10.tar.xz -o "$TAR.part"
        mv "$TAR.part" "$TAR"
    fi
    verify 42d0e97a7573f377b98f372b69a71c4e7551c9694937917134f076d4961030a1 "$TAR"
    tar -xf "$TAR" -C "$WORK"
    for d in "$REF"/target/linux/generic/files "$REF"/target/linux/generic/files-7.3 "$REF"/target/linux/zte/files "$REF"/target/linux/zte/files-7.3 "$REF"/target/linux/zte/zx279133/files; do
        if [[ -d $d ]]; then cp -a "$d/." "$L/"; fi
    done
    (
        cd "$L"
        shopt -s nullglob
        for d in "$REF"/target/linux/generic/{backport,pending,hack}-7.3 "$REF"/target/linux/zte/patches-7.3; do
            for p in "$d"/*.patch; do
                patch --dry-run --batch --forward -p1 < "$p"
                patch --batch --forward -p1 < "$p"
            done
        done
        touch .skd847n-patched
    )
fi
cp "$TOP/config/kernel.config" "$L/.config"
"$L/scripts/config" --file "$L/.config" --set-str EXTRA_FIRMWARE_DIR "$FW"
if [[ $MODE == bootstrap ]]; then
    # No radio probe and no generic/fabricated calibration in the read-only bootstrap.
    "$L/scripts/config" --file "$L/.config" --disable MT7915E --disable MAC80211 --disable CFG80211 --disable WLAN_VENDOR_MEDIATEK --disable WLAN --set-str EXTRA_FIRMWARE zte/zx279133/mcode_intel.bin
elif [[ $MODE == kit ]]; then
    # Radio probing must occur only after the unit's EEPROM is extracted.
    # The NPU blob is inserted in the local RAM/root filesystem, not the kernel.
    "$L/scripts/config" --file "$L/.config" --module MT7915E --module MT76_CORE --module MT76_CONNAC_LIB --set-str EXTRA_FIRMWARE "regulatory.db regulatory.db.p7s"
fi
make -C "$L" ARCH=arm64 CROSS_COMPILE="$CROSS" olddefconfig
if [[ $MODE == kit ]]; then
    grep -qx 'CONFIG_MT7915E=m' "$L/.config"
    grep -qx 'CONFIG_MT76_CORE=m' "$L/.config"
    grep -qx 'CONFIG_MT76_CONNAC_LIB=m' "$L/.config"
    grep -qx 'CONFIG_EXTRA_FIRMWARE="regulatory.db regulatory.db.p7s"' "$L/.config"
fi
make -C "$L" ARCH=arm64 CROSS_COMPILE="$CROSS" -j"$JOBS" Image
gzip -n -9 -c "$L/arch/arm64/boot/Image" > "$OUT/Image-v2.0.gz"
if [[ $MODE == kit ]]; then
    command -v modinfo >/dev/null || { echo "Install host kmod (modinfo)" >&2; exit 2; }
    make -C "$L" ARCH=arm64 CROSS_COMPILE="$CROSS" -j"$JOBS" modules
    mkdir -p "$OUT/common/usr/lib/skd847n/modules" "$OUT/common/usr/sbin"
    python3 "$TOP/scripts/stage-modules.py" "$L" "$OUT/common/usr/lib/skd847n/modules"
    "${CROSS}strip" --strip-debug "$OUT/common/usr/lib/skd847n/modules/"*.ko
    "${CROSS}gcc" -Wall -Wextra -O2 -I"$STAGING_DIR/usr/include" \
        -L"$STAGING_DIR/usr/lib" "$REF/package/zte/zte-wlan-caldata/src/zte-wlan-caldata.c" \
        -o "$OUT/common/usr/sbin/zte-wlan-caldata" -lz
    cp "$TOP/scripts/calibration-on-device.sh" "$OUT/common/usr/sbin/skd847n-calibration"
    chmod 755 "$OUT/common/usr/sbin/skd847n-calibration"
    cp "$BIN/openwrt-armsr-armv8-rootfs.cpio.gz" "$OUT/rootfs.cpio.gz"
    cp "$BIN/openwrt-armsr-armv8-generic-rootfs.tar.gz" "$OUT/rootfs.tar.gz"
    cp "$L/.config" "$OUT/kernel.config"
    # Never package a local absolute path.
    sed -i 's|^CONFIG_EXTRA_FIRMWARE_DIR=.*|CONFIG_EXTRA_FIRMWARE_DIR="firmware"|' "$OUT/kernel.config"
    printf '%s\n' 'sk-d847n-kit-v1' > "$OUT/KIT"
    git -C "$TOP" rev-parse HEAD > "$OUT/SOURCE-COMMIT" 2>/dev/null || echo unversioned > "$OUT/SOURCE-COMMIT"
    (cd "$OUT"; find . -type f ! -name SHA256SUMS -print0 | sort -z | xargs -0 sha256sum > SHA256SUMS)
    echo "Generic kit (NOT bootable yet) in $OUT. Assemble locally with authorized firmware."
    exit 0
fi
# Copy safe defaults into the initramfs archive. The device mode has a
# persistent, locally generated pair of addresses tied to that EEPROM.
python3 "$TOP/scripts/network-config.py" "$MODE" "$OUT/overlay" "$OUT" ${EEPROM:+"$EEPROM"}
gzip -dc "$BIN/openwrt-armsr-armv8-rootfs.cpio.gz" > "$OUT/rootfs-v2.0.cpio"
(cd "$OUT/overlay" && find . -print0 | cpio --null -o -H newc --owner=0:0) >> "$OUT/rootfs-v2.0.cpio"
cd "$OUT"
dtc -q -I dts -O dtb -o sk-d847n-v2.0-check.dtb "$TOP/board/sk-d847n-check.dts"
PART=/soc/spi@10d0f000/flash@0/partitions
UBI=/ubi-concat/partitions/partition@0
I=sk-d847n-v2.0-installer.dtb
P=sk-d847n-v2.0-permanent.dtb
cp sk-d847n-v2.0-check.dtb "$I"
if [[ $MODE == bootstrap ]]; then
    # The bootstrap has no writable MTD partitions or auto-attach.
    sed 's/V2.0 Installer/V2.0 Read-only Bootstrap/g' "$TOP/board/installer.its" > bootstrap.its
    mkimage -f bootstrap.its sk-d847n-bootstrap.itb
    sha256sum sk-d847n-bootstrap.itb > SHA256SUMS
    echo "Read-only bootstrap built in $OUT"
    exit 0
fi
cp sk-d847n-v2.0-check.dtb "$P"
for offset in 200000 2200000 5c00000; do fdtput -d "$I" "$PART/partition@$offset" read-only; done
for offset in 200000 5c00000; do fdtput -d "$P" "$PART/partition@$offset" read-only; done
for x in "$I" "$P"; do fdtput -d "$x" "$UBI" read-only; done
fdtput -t s "$P" "$UBI" compatible linux,ubi
fdtput -t s "$P" /chosen bootargs 'earlycon console=ttyAMA0,115200n8 root=/dev/ubiblock0_0 rootfstype=squashfs ro rootwait pci=pcie_bus_safe'
cp "$TOP/board/"{installer,permanent}.its .
mkimage -f installer.its sk-d847n-installer.itb
mkimage -f permanent.its sk-d847n-permanent.itb
python3 "$REF/target/linux/zte/mkfw/zte-onu-mkfw.py" --slot-size 0x2000000 --spare-blocks 4 -v "25.12.6-v2" -p "Skyworth SK-D847N" sk-d847n-permanent.itb kernel1.bin
# Extract as an unprivileged user, preserving mode bits; all source entries
# must be owned by root/root before mksquashfs -all-root remaps them.
ROOT="$OUT/rootfs"
ARCHIVE="$BIN/openwrt-armsr-armv8-generic-rootfs.tar.gz"
[[ $(tar --numeric-owner -tvzf "$ARCHIVE" | awk '{print $2}' | sort -u) == 0/0 ]]
mkdir "$ROOT"
tar -xzpf "$ARCHIVE" -C "$ROOT"
install -m 644 "$OUT/overlay/etc/config/network" "$ROOT/etc/config/network"
install -m 755 "$OUT/overlay/etc/uci-defaults/99-skd847n" "$ROOT/etc/uci-defaults/99-skd847n"
sed -i "s/option auto '0'/option auto '1'/" "$ROOT/etc/config/network"
# Generic 6.12 modules cannot run on the patched 7.3 kernel.
rm -rf -- "$ROOT/lib/modules"
# Disable the target-specific generic-kernel feed, but keep other official feeds.
if [[ -d $ROOT/etc/apk ]]; then
    while IFS= read -r -d '' f; do
        sed -i '\|^[[:space:]]*https\?://.*/targets/armsr/armv8/|s|^|# incompatible kernel feed: |' "$f"
    done < <(find "$ROOT/etc/apk" -type f \( -name '*.list' -o -name repositories \) -print0)
fi
"$OW/staging_dir/host/bin/mksquashfs4" "$ROOT" rootfs.squashfs -comp xz -b 256k -all-root -noappend -processors 4
sha256sum sk-d847n-installer.itb kernel1.bin rootfs.squashfs > SHA256SUMS
echo "Private DEVICE-SPECIFIC artifacts in $OUT. Do not upload or share!"
