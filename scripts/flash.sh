#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Run only on the writable device-specific RAM installer. Destructive.
set -eu
fail() { echo "STOP: $*" >&2; exit 1; }
[ "$#" = 5 ] && [ "$5" = '--erase-skd847n' ] || fail "Usage: sh $0 kernel1.bin SHA256 rootfs.squashfs SHA256 --erase-skd847n"
K=$1; KH=$2; R=$3; RH=$4
[ "$(tr -d '\000' < /proc/device-tree/model)" = 'Skyworth SK-D847N' ] || fail "Wrong model"
grep -q '^tmpfs / tmpfs ' /proc/mounts || fail "Not the RAM installer"
for c in ubiformat ubiattach ubimkvol ubiupdatevol ubinfo ubiblock flash_erase nandwrite sha256sum head od mount umount; do command -v "$c" >/dev/null || fail "Missing $c"; done
check_mtd() {
    s="/sys/class/mtd/mtd$1"
    [ "$(cat "$s/name")" = "$2" ] && [ "$(cat "$s/size")" = "$3" ] && [ "$(cat "$s/flags")" = "$4" ] && [ "$(cat "$s/erasesize")" = 131072 ] || fail "Unexpected MTD$1 geometry or permissions"
}
check_mtd 0 boot 2097152 0x0
check_mtd 1 ubiconcat0 33554432 0x400
check_mtd 2 kernel1 33554432 0x400
check_mtd 3 others 6291456 0x0
check_mtd 4 'parameter tags' 4194304 0x0
check_mtd 5 usercfg 8388608 0x0
check_mtd 6 middleware 4194304 0x0
check_mtd 7 wlan 4194304 0x0
check_mtd 8 ubiconcat1 171966464 0x400
check_mtd 9 ubi 205520896 0x400
[ "$(cat /sys/class/mtd/mtd2/bad_blocks)" = 0 ] || fail "kernel1 has bad blocks; manual review needed"
[ ! -e /sys/class/ubi/ubi0 ] || fail "UBI already attached; no automatic destructive retry"
for u in /sys/class/ubi/ubi[0-9]*; do [ ! -e "$u" ] || fail "UBI already attached"; done
[ -f "$K" ] && [ -f "$R" ] || fail "Missing image"
[ "$(sha256sum "$K" | awk '{print $1}')" = "$KH" ] || fail "Kernel SHA256 mismatch"
[ "$(sha256sum "$R" | awk '{print $1}')" = "$RH" ] || fail "Rootfs SHA256 mismatch"
KS=$(wc -c < "$K"); RS=$(wc -c < "$R")
[ "$KS" -gt 480 ] && [ "$KS" -le 33030144 ] && [ "$RS" -gt 4096 ] && [ "$RS" -le 33554432 ] || fail "Unexpected image size"
magic() { od -An -tx1 -j "$2" -N "$3" "$1" | tr -d ' \n'; }
[ "$(magic "$K" 0 16)" = 999999994444444455555555aaaaaaaa ] && [ "$(magic "$K" 480 4)" = d00dfeed ] || fail "Invalid kernel container"
[ "$(magic "$R" 0 4)" = 68737173 ] || fail "Invalid SquashFS"
if [ -e /etc/skd847n-kit-installer ]; then
    /usr/sbin/skd847n-calibration --check || fail "local calibration preflight failed"
fi
echo "ERASING stock OS areas on mtd9 and mtd2. Do not disconnect power."
ubiformat /dev/mtd9 -y
ubiattach -m 9 -d 0
ubimkvol /dev/ubi0 -N rootfs -n 0 -t dynamic -s "$RS"
ubiupdatevol /dev/ubi0_0 "$R"
[ "$(head -c "$RS" /dev/ubi0_0 | sha256sum | awk '{print $1}')" = "$RH" ] || fail "Rootfs read-back mismatch"
ubimkvol /dev/ubi0 -N rootfs_data -n 1 -t dynamic -m
if [ ! -b /dev/ubiblock0_0 ]; then ubiblock --create /dev/ubi0_0; fi
M=$(mktemp -d /tmp/skd847n-check.XXXXXX)
mkdir "$M/root" "$M/overlay"
mount -t squashfs -o ro /dev/ubiblock0_0 "$M/root"
[ -f "$M/root/etc/openwrt_release" ] || fail "Rootfs missing release metadata"
mount -t ubifs ubi0:rootfs_data "$M/overlay"
umount "$M/overlay"
umount "$M/root"
rmdir "$M/root" "$M/overlay" "$M"
sync
flash_erase /dev/mtd2 0 0
nandwrite -p /dev/mtd2 "$K"
sync
[ "$(cat /sys/class/mtd/mtd2/bad_blocks)" = 0 ] || fail "kernel1 bad block appeared; inspect"
[ "$(head -c "$KS" /dev/mtd2ro | sha256sum | awk '{print $1}')" = "$KH" ] || fail "Kernel read-back mismatch"
ubinfo -a
echo "Verified both images. No automatic reboot; inspect serial log, then reboot manually."
