# Source provenance

These exact source versions were used in the successful single-device experiment. The scripts attempt to reproduce this software composition, not a byte-for-byte reproducible image.

| Component | Pinned source |
|---|---|
| OpenWrt userspace | [v25.12.6 / 64900e756efa667774214f9c6b17c113222e01f7](https://github.com/openwrt/openwrt/tree/64900e756efa667774214f9c6b17c113222e01f7) |
| ZWRT hardware patches, board and vendor FIT wrapper | [b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67](https://github.com/fxfall/ZWRT/tree/b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67) |
| Kernel source | [Linux 7.3.10](https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.10.tar.xz), SHA256 `42d0e97a7573f377b98f372b69a71c4e7551c9694937917134f076d4961030a1` |
| MediaTek binary firmware source archive | OpenWrt mt76 39c960c3ada558b4c2e7915772483d3731573d09, archive SHA256 `7a9f8ea21eee5324e6638ace627dd305b3650ae6ca86109317d9ee83702140eb` |
| Wireless regulatory database | wireless-regdb-2026.09.03, SHA256 `b22e0901227b820cd1c280abe681a15b773a5103a5e10dc442e94ebb34cbf58d` |
| NPU microcode | Local authorized input only, expected SHA256 `056da8ecb66d8aa13248eb974a87b81ad97d96507fc5c526edbe2b98cc992b40` |

References:
- [Original SK-D847N board DTS](https://github.com/fxfall/ZWRT/blob/b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67/target/linux/zte/files/arch/arm64/boot/dts/zte/zx279133-skyworth-sk-d847n.dts), originally SPDX GPL-2.0-only OR BSD-2-Clause. The decompiled/adapted read-only DTS here preserves that identifier.
- [Original hardware kernel patches](https://github.com/fxfall/ZWRT/tree/b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67/target/linux/zte/patches-7.3).
- The original ZWRT EEPROM extractor and vendor header maker are used from the pinned checkout rather than copied into this repository. Keep all copyright, license notices and source obligations when redistributing binaries.
- `config/feeds.conf` pins official OpenWrt feed commits. Generic OpenWrt is used only as a rootfs/toolchain build target; its packaged kernel is not flashed.
- `patches/openwrt-mtd-utils.patch` removes the generic NAND_SUPPORT package gate so the RAM image contains MTD tools. It does not change kernel MTD behavior.

Our scripts carry SPDX GPL-2.0-only. Upstream components retain their respective licenses. Vendor blobs are not included; verify the right to use them locally and do not redistribute without permission. This repository does not contain full device backups, hardware-specific EEPROM, actual MACs, serial numbers, closed firmware or secrets. Release binaries would require a separate licensing and privacy review.

The new intermediate kit compiles the original calibration extractor from the exact pinned ZWRT source and uses the pinned kernel patches, official rootfs and signed regulatory database. It does not embed NPU microcode or MT7916 runtime firmware/EEPROM. The optional Actions artifact includes the effective kernel configuration, source commit, checksums and the relevant built kernel modules; this repository and the fixed upstream sources above are the corresponding build recipe. Local assembly requires the hash-checked authorized NPU and mt76 source archive and preserves all upstream notices. A public flashable release is deliberately disabled pending redistribution and hardware validation.
