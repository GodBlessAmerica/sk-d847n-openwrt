#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-only
"""Create local network defaults; unit-specific material never enters git."""
import hashlib
import os
import secrets
import sys
from pathlib import Path

def main():
    mode, overlay, out, *args = sys.argv[1:]
    if mode not in ("bootstrap", "device") or len(args) != (mode == "device"):
        raise SystemExit("Usage: network-config.py bootstrap|device overlay out [eeprom]")
    os.umask(0o077)
    overlay, out = Path(overlay), Path(out)
    network = overlay / "etc/config/network"
    network.parent.mkdir(parents=True, exist_ok=True)
    defaults = overlay / "etc/uci-defaults/99-skd847n"
    defaults.parent.mkdir(parents=True, exist_ok=True)
    mac_lines = ["", ""]
    if mode == "device":
        data = Path(args[0]).read_bytes()
        if len(data) != 4096 or data[:2] != b"\x16\x79":
            raise SystemExit("Invalid MT7916 EEPROM")
        # Persist a private random identity separately for each calibration file.
        private = out.parent / "private"
        private.mkdir(exist_ok=True)
        identity = private / ("network-" + hashlib.sha256(data).hexdigest())
        if not identity.exists():
            a = b"\x02" + secrets.token_bytes(5)
            b = a[:-1] + bytes([a[-1] ^ 1])
            identity.write_text(a.hex(":") + "\n" + b.hex(":") + "\n")
        macs = identity.read_text().splitlines()
        if len(macs) != 2 or macs[0] == macs[1] or any(len(bytes.fromhex(m.replace(":", ""))) != 6 or not m.startswith("02:") for m in macs):
            raise SystemExit("Invalid stored network identity")
        mac_lines = [f"        option macaddr '{m}'\n" for m in macs]
    network.write_text(f"""config interface 'loopback'
        option device 'lo'
        option proto 'static'
        option ipaddr '127.0.0.1/8'

config device 'brlan'
        option name 'br-lan'
        option type 'bridge'
        list ports 'lan2'
        list ports 'lan3'
        list ports 'lan4'
{mac_lines[0]}
config device 'wan_dev'
        option name 'lan1'
{mac_lines[1]}
config interface 'lan'
        option device 'br-lan'
        option proto 'static'
        option ipaddr '192.168.50.1/24'
        option ip6assign '60'

config interface 'wan'
        option device 'lan1'
        option proto 'dhcp'
        option auto '0'
""")
    network.chmod(0o644)
    defaults.write_text("""#!/bin/sh
uci set dhcp.lan.start='110'
uci set dhcp.lan.limit='100'
uci commit dhcp
exit 0
""")
    defaults.chmod(0o755)
    for directory in [overlay, *[p for p in overlay.rglob("*") if p.is_dir()]]:
        directory.chmod(0o755)

if __name__ == "__main__":
    main()
