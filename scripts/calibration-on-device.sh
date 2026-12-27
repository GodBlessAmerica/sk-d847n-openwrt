#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-only
# Read only the target unit's factory partitions. No RF defaults are invented.
set -eu
umask 077
fail() { echo "SK-D847N calibration: $*" >&2; exit 1; }
mode=${1:-}
case "$mode" in --check|--prepare) ;; *) fail "use --check or --prepare";; esac
[ "$(tr -d '\000' </proc/device-tree/model)" = "Skyworth SK-D847N" ] || fail "wrong model"
for spec in '4:parameter tags' '7:wlan'; do
    n=${spec%%:*}; label=${spec#*:}; p=/sys/class/mtd/mtd$n
    [ "$(cat "$p/name")" = "$label" ] &&
    [ "$(cat "$p/size")" = 4194304 ] &&
    [ "$(cat "$p/flags")" = 0x0 ] &&
    [ -c "/dev/mtd${n}ro" ] || fail "unexpected factory partition"
done
if [ "$mode" = --prepare ]; then
    grep -q ' /rom squashfs ' /proc/mounts &&
    grep -q ' /overlay ubifs ' /proc/mounts &&
    grep -q '^overlay[^ ]* / overlay ' /proc/mounts || fail "persistent overlay not mounted"
    [ ! -d /sys/module/mt7915e ] || fail "radio driver already loaded"
fi
tmp=$(mktemp -d /tmp/skd847n-cal.XXXXXX)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
dd if=/dev/mtd7ro of="$tmp/wlan" bs=131072 2>/dev/null
dd if=/dev/mtd4ro of="$tmp/param" bs=131072 2>/dev/null
[ "$(wc -c < "$tmp/wlan")" = 4194304 ] &&
[ "$(wc -c < "$tmp/param")" = 4194304 ] || fail "short factory read"
# Derive local wired addresses from the unit's original bytes, not another unit.
identity=$( (sha256sum < "$tmp/wlan"; sha256sum < "$tmp/param") | sha256sum | cut -d' ' -f1)
valid() {
    [ "$(wc -c < "$1")" = 4096 ] &&
    [ "$(od -An -tx1 -N2 "$1" | tr -d ' \n')" = 1679 ] || return 1
    a=$(od -An -tx1 -j4 -N6 "$1" | tr -d ' \n')
    b=$(od -An -tx1 -j10 -N6 "$1" | tr -d ' \n')
    [ "${#a}" = 12 ] && [ "${#b}" = 12 ] && [ "$a" != "$b" ] || return 1
    for m in "$a" "$b"; do
        case "$m" in 000000000000|ffffffffffff|000c43*|?[13579bdf]*) return 1;; esac
    done
    return 0
}
# Suppress output containing factory identity, but fail on extraction errors.
# Always extract on the target; an EEPROM from another device is never accepted.
/usr/sbin/zte-wlan-caldata -i "$tmp/wlan" -p "$tmp/param" -e "$tmp/eeprom" >"$tmp/extract.log" 2>&1 ||
    fail "factory EEPROM extraction failed; keep Wi-Fi disabled"
valid "$tmp/eeprom" || fail "unexpected calibration length or chip ID"
if [ "$mode" = --check ]; then
    echo "SK-D847N: local EEPROM extraction passed (no flash writes)"
    exit 0
fi
mac() {
    h=$(printf '%s:%s' "$identity" "$1" | sha256sum | cut -c1-10)
    printf '02:%s\n' "$(printf '%s' "$h" | sed 's/../&:/g;s/:$//')"
}
# Do not replace user-selected wired addresses.
for spec in 'brlan:lan' 'wan_dev:wan'; do
    section=${spec%%:*}; role=${spec#*:}
    [ "$(uci -q get "network.$section")" = device ] || fail "missing $section"
    if [ -z "$(uci -q get "network.$section.macaddr" || true)" ]; then
        uci set "network.$section.macaddr=$(mac "$role")"
    fi
done
uci commit network
fw=/lib/firmware/mediatek
mkdir -p "$fw"
# Reuse the persisted, target-derived EEPROM only if both the factory
# identity and its recorded checksum match, otherwise fail closed.
state=/etc/skd847n-calibration
if [ -e "$state" ] || [ -e "$fw/mt7916_eeprom.bin" ]; then
    [ -f "$state" ] && [ -f "$fw/mt7916_eeprom.bin" ] || fail "partial calibration state; review locally"
    valid "$fw/mt7916_eeprom.bin" || fail "stored EEPROM invalid"
    [ "$(sed -n '1p' "$state")" = "$identity" ] &&
    [ "$(sed -n '2p' "$state")" = "$(sha256sum < "$fw/mt7916_eeprom.bin" | cut -d' ' -f1)" ] ||
        fail "stored calibration identity/checksum mismatch"
else
    cp "$tmp/eeprom" "$fw/mt7916_eeprom.bin.new"
    chmod 600 "$fw/mt7916_eeprom.bin.new"
    mv "$fw/mt7916_eeprom.bin.new" "$fw/mt7916_eeprom.bin"
    printf '%s\n%s\n' "$identity" "$(sha256sum < "$fw/mt7916_eeprom.bin" | cut -d' ' -f1)" > "$state.new"
    mv "$state.new" "$state"
    sync
fi
echo "SK-D847N: local EEPROM ready; radio driver can be loaded"
