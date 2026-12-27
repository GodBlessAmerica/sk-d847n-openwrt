# SK-D847N OpenWrt port

**v2.1 experimental kit · Not a validated universal flashable release.**

将中国移动版 Skyworth SK-D847N XG-PON 光猫改成独立启动的双频 Wi-Fi 6 有线路由器。只使用以太网，不提供光纤接入、OMCI、电话等原光猫业务。

The project ports OpenWrt 25.12.6 userspace to Skyworth SK-D847N (ZTE ZX279133), using a separately built Linux 7.3.10 kernel with ZWRT hardware patches. This is **not an official upstream OpenWrt target** or a redistribution of ZWRT's userspace.

## 状态 / Status

| 项目 | 状态 |
|---|---|
| 单台 SK-D847N，原厂 U-Boot 2021.01-svn308776 | 已实机验证 NAND 自动启动 |
| SquashFS + UBI/UBIFS overlay | 已实机挂载，约 160.8 MiB 初始可用空间 |
| WAN DHCP / LAN / DNS / DHCP / NAT / firewall / SSH / LuCI | 已在 RAM 测试中验证 |
| MT7916 双频 AP | 已在 RAM 测试中验证；永久版需逐机确认校准和重启 |
| 2.5GbE 端口 | 硬件识别，1Gbps 链路已验证；未跑满 2.5Gbps |
| 通用构建脚本、只读 bootstrap、自动刷写脚本 | **根据实机流程整理，尚未完整独立重编译/实机验证** |
| 官方 sysupgrade / 在线升级 / 光纤功能 | 不支持 |

## 快速复用 / Build once, assemble locally

新增通用构建包路径（实验性）：[GitHub Actions 构建](https://github.com/GodBlessAmerica/sk-d847n-openwrt/actions/workflows/build-kit.yml) → 下载中间构建包 → 本地加入授权固件组装 → 同硬件设备复用。无线校准在各台设备上本地读取，模块延迟加载。**尚未完成通用包实机验证；不直接发布可闪写二进制。**

- [中文通用构建包说明](docs/KIT.zh-CN.md) / [English kit guide](docs/KIT.en.md)
- [自动源码检查](https://github.com/GodBlessAmerica/sk-d847n-openwrt/actions/workflows/check.yml)

原来的单机专用编译路径保留：

## 开始 / Getting started

1. Read [中文构建与安装指南](docs/INSTALL.zh-CN.md) / [English overview](docs/INSTALL.en.md).
2. Build and boot a **read-only wired-only bootstrap**. Back up each device's own WLAN calibration and factory parameter partition.
3. Extract the 4 KiB EEPROM locally and build a device-specific installer and NAND images. Do not share these images.
4. Compare SHA256 and NAND geometry; use serial console and preserve the factory bootloader.

**不要直接下载并刷写其他型号的固件。不要将旧光猫的校准数据或本项目生成的 per-device 镜像上传至 GitHub。** 目前没有通用预编译 Release；没有任何自动刷机操作会在电脑上运行，写入脚本只在目标 RAM Installer 上手动运行。

## 目录

- `config/`: 去除本地路径的内核配置、官方 OpenWrt 配置和 feeds 固定版本
- `board/`: 只读 DTS 和 FIT 模板（来源见下方）
- `patches/`: 最小 OpenWrt 包构建调整
- `scripts/build.sh`: 本地构建 bootstrap / 单机固件 / 通用 kit
- `scripts/assemble-kit.sh`: 通用 kit + 本地授权固件 → 可复用镜像
- `scripts/calibration-on-device.sh` / `radio-init.sh`: 逐机校准及延迟加载无线驱动
- `.github/workflows/`: 自动源码检查及通用 kit 构建（不发布可直接刷写镜像）
- `scripts/extract-calibration.sh`: 本地提取单机 EEPROM
- `scripts/flash.sh`: 带型号、分区权限和 SHA256 检查的 NAND 安装工具
- `docs/`: 安装说明、来源、限制及验证清单

Build work, device identity and firmware are ignored in git. Keep own backups outside this repository. Do **not** use `git add -f work/` or publish generated images. Only publish source/configuration files and CI's explicitly allowlisted intermediate kit; never upload locally assembled flashable images or per-unit material.

## 安全及升级限制

首次启动接 LAN、断开 WAN，设置强 root 密码。默认没有启用的无线 AP；在确认每台设备的原厂校准后按实际所在地配置合法无线区域及 WPA2/WPA3 密码。不同内核 ABI 不能混用官方 armsr/armv8 的 6.12 kmods。不要全量 `apk upgrade`，不要在 LuCI 中刷官方通用固件。永久版的 kernel1 分区设置只读，更新需经单独的恢复安装流程。

- [来源、固定版本和授权 / Sources and licensing](docs/SOURCES.md)
- [验证及局限 / Verification](docs/VERIFICATION.md)

## Acknowledgements

OpenWrt, Linux, ZWRT (fxfall), mt76 and wireless-regdb contributors. Hardware adaptation is derived from ZWRT; attribution and upstream licensing apply. No proprietary firmware blobs or unit-specific calibration/serials are included.
