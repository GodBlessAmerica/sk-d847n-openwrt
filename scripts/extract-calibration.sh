#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
umask 077
TOP=$(cd "$(dirname "$0")/.." && pwd)
REF="$TOP/work/zwrt"
[[ $# == 3 ]] || { echo "Usage: $0 private-wlan.bin private-parameter-tags.bin output-eeprom.bin" >&2; exit 2; }
[[ $(git -C "$REF" rev-parse HEAD) == b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67 ]]
[[ $(wc -c < "$1") == 4194304 && $(wc -c < "$2") == 4194304 ]] || { echo "Expected two 4 MiB partitions" >&2; exit 2; }
[[ ! -e $3 ]] || { echo "Output already exists" >&2; exit 2; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
gcc -Wall -Wextra -O2 "$REF/package/zte/zte-wlan-caldata/src/zte-wlan-caldata.c" -o "$TMP/extractor" -lz
"$TMP/extractor" -i "$1" -p "$2" -e "$TMP/eeprom.bin"
[[ $(wc -c < "$TMP/eeprom.bin") == 4096 && $(od -An -tx1 -N2 "$TMP/eeprom.bin" | tr -d ' \n') == 1679 ]]
install -m 600 "$TMP/eeprom.bin" "$3"
echo "Private EEPROM extracted. Do not upload it."
