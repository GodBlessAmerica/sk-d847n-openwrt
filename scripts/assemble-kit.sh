#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Turn a generic build kit into reusable local firmware, without cross-compiling.
set -euo pipefail
umask 077
export LC_ALL=C
TOP=$(cd "$(dirname "$0")/.." && pwd)
fail() { echo "STOP: $*" >&2; exit 1; }
[[ $# == 2 ]] || fail "Usage: NPU_FIRMWARE=... MT76_ARCHIVE=... $0 KIT_DIRECTORY OUTPUT_DIRECTORY"
[[ $EUID != 0 ]] || fail "run as a non-root user"
KIT=$(realpath "$1")
OUT=$(realpath -m "$2")
[[ -f "$KIT/KIT" && $(cat "$KIT/KIT") == sk-d847n-kit-v1 ]] || fail "unknown kit"
[[ ! -e "$OUT" ]] || fail "output directory already exists"
[[ -f ${NPU_FIRMWARE:-} && -f ${MT76_ARCHIVE:-} ]] || fail "provide authorized local NPU_FIRMWARE and pinned MT76_ARCHIVE inputs"
NPU_FIRMWARE=$(realpath "$NPU_FIRMWARE")
MT76_ARCHIVE=$(realpath "$MT76_ARCHIVE")
verify() { printf '%s  %s\n' "$1" "$2" | sha256sum -c -; }
verify 056da8ecb66d8aa13248eb974a87b81ad97d96507fc5c526edbe2b98cc992b40 "$NPU_FIRMWARE"
verify 7a9f8ea21eee5324e6638ace627dd305b3650ae6ca86109317d9ee83702140eb "$MT76_ARCHIVE"
(cd "$KIT"; sha256sum --strict -c SHA256SUMS)
if [[ -d "$TOP/.git" ]]; then
    [[ $(cat "$KIT/SOURCE-COMMIT") == "$(git -C "$TOP" rev-parse HEAD)" ]] ||
        fail "checkout the kit's exact SOURCE-COMMIT before assembling"
fi
for c in git python3 tar cpio dtc fdtput mkimage gzip sha256sum; do command -v "$c" >/dev/null || fail "missing $c"; done
SQUASH="${MKSQUASHFS:-$TOP/work/openwrt/staging_dir/host/bin/mksquashfs4}"
if [[ ! -x "$SQUASH" ]]; then SQUASH=$(command -v mksquashfs) || fail "install squashfs-tools"; fi
REF="${ZWRT_SOURCE:-$TOP/work/zwrt}"
[[ $(git -C "$REF" rev-parse HEAD 2>/dev/null) == b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67 ]] || fail "provide ZWRT_SOURCE at the pinned commit"
mkdir -p "$OUT"
cd "$OUT"
cp "$KIT/Image-v2.0.gz" .
python3 "$TOP/scripts/network-config.py" bootstrap "$OUT/overlay" "$OUT"
# Both images get the locally authorized NPU; no per-device data is copied.
install -D -m 644 "$NPU_FIRMWARE" overlay/lib/firmware/zte/zx279133/mcode_intel.bin
install -D -m 755 "$KIT/common/usr/sbin/zte-wlan-caldata" overlay/usr/sbin/zte-wlan-caldata
install -D -m 755 "$TOP/scripts/calibration-on-device.sh" overlay/usr/sbin/skd847n-calibration
chmod 755 overlay/lib overlay/lib/firmware overlay/lib/firmware/zte overlay/lib/firmware/zte/zx279133 overlay/usr overlay/usr/sbin
# Read-only recovery image before writable installer creation.
gzip -dc "$KIT/rootfs.cpio.gz" > rootfs-v2.0.cpio
(cd overlay; find . -print0 | cpio --null -o -H newc --owner=0:0) >> rootfs-v2.0.cpio
PART=/soc/spi@10d0f000/flash@0/partitions
UBI=/ubi-concat/partitions/partition@0
I=sk-d847n-v2.0-installer.dtb
P=sk-d847n-v2.0-permanent.dtb
dtc -q -I dts -O dtb -o "$I" "$TOP/board/sk-d847n-check.dts"
cp "$I" "$P"
# FIT incbin paths are relative to the ITS file. Always use local templates.
cp "$TOP/board/"{installer,permanent}.its .
sed 's/V2.0 Installer/Kit Read-only Recovery/g' installer.its > bootstrap.its
mkimage -f bootstrap.its sk-d847n-initramfs.itb
for offset in 200000 2200000 5c00000; do fdtput -d "$I" "$PART/partition@$offset" read-only; done
for offset in 200000 5c00000; do fdtput -d "$P" "$PART/partition@$offset" read-only; done
for x in "$I" "$P"; do fdtput -d "$x" "$UBI" read-only; done
fdtput -t s "$P" "$UBI" compatible linux,ubi
fdtput -t s "$P" /chosen bootargs 'earlycon console=ttyAMA0,115200n8 root=/dev/ubiblock0_0 rootfstype=squashfs ro rootwait pci=pcie_bus_safe'
mkdir -p installer-extra/etc installer-extra/usr/sbin
chmod 755 installer-extra installer-extra/etc installer-extra/usr installer-extra/usr/sbin
touch installer-extra/etc/skd847n-kit-installer
chmod 644 installer-extra/etc/skd847n-kit-installer
install -m 755 "$TOP/scripts/flash.sh" installer-extra/usr/sbin/skd847n-flash
(cd installer-extra; find . -print0 | cpio --null -o -H newc --owner=0:0) >> rootfs-v2.0.cpio
mkimage -f installer.its sk-d847n-installer.itb
mkimage -f permanent.its sk-d847n-permanent.itb
python3 "$REF/target/linux/zte/mkfw/zte-onu-mkfw.py" --slot-size 0x2000000 --spare-blocks 4 -v "25.12.6-kit1" -p "Skyworth SK-D847N" sk-d847n-permanent.itb kernel1.bin
# Generic rootfs, matching 7.3 Wi-Fi modules, and late on-device calibration.
[[ $(tar --numeric-owner -tvzf "$KIT/rootfs.tar.gz" | awk '{print $2}' | sort -u) == 0/0 ]] || fail "rootfs source owners unexpected"
mkdir rootfs
tar -xzpf "$KIT/rootfs.tar.gz" -C rootfs
cp -a overlay/. rootfs/
rm -rf -- rootfs/lib/modules
mkdir -p rootfs/usr/lib/skd847n/modules
cp "$KIT/common/usr/lib/skd847n/modules/"* rootfs/usr/lib/skd847n/modules/
chmod 755 rootfs/usr/lib/skd847n rootfs/usr/lib/skd847n/modules
chmod 644 rootfs/usr/lib/skd847n/modules/*
install -D -m 755 "$TOP/scripts/radio-init.sh" rootfs/etc/init.d/skd847n-radio
ln -s ../init.d/skd847n-radio rootfs/etc/rc.d/S18skd847n-radio
sed -i "s/option auto '0'/option auto '1'/" rootfs/etc/config/network
mkdir -p rootfs/lib/firmware/mediatek
chmod 755 rootfs/lib/firmware/mediatek
[[ ! -e rootfs/lib/firmware/mediatek/mt7916_eeprom.bin ]] || fail "unexpected default EEPROM"
for f in mt7916_wa.bin mt7916_wm.bin mt7916_rom_patch.bin; do
    tar -xOf "$MT76_ARCHIVE" "mt76-2026.03.19~39c960c3/firmware/$f" > "rootfs/lib/firmware/mediatek/$f"
    [[ -s "rootfs/lib/firmware/mediatek/$f" ]] || fail "empty firmware: $f"
    chmod 644 "rootfs/lib/firmware/mediatek/$f"
done
if [[ -d rootfs/etc/apk ]]; then
    while IFS= read -r -d '' f; do
        sed -i '\|^[[:space:]]*https\?://.*/targets/armsr/armv8/|s|^|# incompatible kernel feed: |' "$f"
    done < <(find rootfs/etc/apk -type f \( -name '*.list' -o -name repositories \) -print0)
fi
"$SQUASH" rootfs rootfs.squashfs -comp xz -b 256k -all-root -noappend -processors 4
cp "$TOP/scripts/flash.sh" flash.sh
sha256sum sk-d847n-initramfs.itb sk-d847n-installer.itb kernel1.bin rootfs.squashfs flash.sh > SHA256SUMS
echo "Local reusable kit firmware in $OUT (experimental; NOT validated on hardware)."
echo "Contains licensed firmware inputs; do not publicly distribute without permission."
