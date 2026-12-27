#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
for x in scripts/build.sh scripts/assemble-kit.sh scripts/extract-calibration.sh; do bash -n "$x"; done
for x in scripts/flash.sh scripts/calibration-on-device.sh scripts/radio-init.sh; do sh -n "$x"; done
python3 -m unittest discover -s tests -v
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
python3 scripts/network-config.py bootstrap "$tmp/overlay" "$tmp"
! grep -q 'option macaddr' "$tmp/overlay/etc/config/network"
grep -q "option auto '0'" "$tmp/overlay/etc/config/network"
grep -q 'CONFIG_MT7915E=m' scripts/build.sh
grep -q 'local calibration preflight failed' scripts/flash.sh
echo "Source syntax and dependency-order tests passed; no hardware tests performed."
