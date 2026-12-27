# 通用构建包（实验版）· 编译一次，本地组装，多台刷机

这是与原 v2.0 单机专用固件并列的新方案，不是已验证的稳定刷机版本。它改变了两个关键部分：NPU 微码改由根文件系统提供，MT7915E/MT7916 改为匹配本内核的后加载模块。两者均需要实机验证。支持范围仍为与已测 SK-D847N 的 SoC、NAND、分区、U-Boot 一致的硬件；不支持光纤、OMCI、电话或官方 sysupgrade。

## 1. 获取 GitHub 构建包

打开 [Actions / Build experimental generic kit](https://github.com/GodBlessAmerica/sk-d847n-openwrt/actions/workflows/build-kit.yml)，选 main，在 **Run workflow** 手动触发；首次提交工作流也会触发一次。只有构建成功的运行才有 `sk-d847n-experimental-kit` artifact（保留 14 天）。它是中间构建包而非可直接刷写的 Release，不包含专有 NPU 微码、MT7916 EEPROM、设备 MAC 或个人配置。

下载后解压最外层 ZIP，在 WSL 中核对 SHA256 并解包：

```bash
sha256sum -c sk-d847n-experimental-kit.tar.gz.sha256
mkdir -p kit
tar -xzf sk-d847n-experimental-kit.tar.gz -C kit
(cd kit && sha256sum -c SHA256SUMS)
```

获取与 `kit/SOURCE-COMMIT` 相同的源码提交。下载地址只是方便复用；SHA256 用于完整性检查，并不替代可信的 GitHub 来源。

```bash
git clone https://github.com/GodBlessAmerica/sk-d847n-openwrt.git
cd sk-d847n-openwrt
git checkout --detach "$(cat /absolute/path/to/kit/SOURCE-COMMIT)"
```

也可按 [原指南第 1 节](INSTALL.zh-CN.md) 安装工具及依赖（另装 `kmod squashfs-tools`），然后自己编译，不依赖 Actions：

```bash
JOBS=12 bash scripts/build.sh kit
```

得到 `work/out-kit`，含内核、同版本无线模块、通用 rootfs、目标设备校准提取程序及哈希清单。这个模式无需本机 EEPROM 或 NPU 文件。

## 2. 一次性在本地组装刷机镜像

准备合法取得的 NPU 微码、固定版本的 mt76 源码归档（含无线运行固件），以及 pinned ZWRT 源码（只使用其封装程序）。具体哈希见 [SOURCES](SOURCES.md)。这三项可以直接使用以前构建时保留的本地文件；无需使用任何老设备的 EEPROM 或 MAC。

若还没有 ZWRT 源码，获取固定提交：

```bash
mkdir -p work
git init work/zwrt
git -C work/zwrt remote add origin https://github.com/fxfall/ZWRT.git
git -C work/zwrt fetch --depth 1 origin b3bbdd69ff3f9d1de95e8ab4d20d217a054fbe67
git -C work/zwrt checkout --detach FETCH_HEAD
```

mt76 归档可使用已构建的官方 OpenWrt 源码目录 `dl/mt76-2026.03.19~39c960c3.tar.zst`，或通过 pinned OpenWrt 的 `make package/kernel/mt76/download` 取得。需使用与 SOURCES 一致的哈希。组装脚本会再次核验输入，不自动从互联网获取专有文件。

```bash
NPU_FIRMWARE=/absolute/path/to/authorized-npu.bin \
MT76_ARCHIVE=/absolute/path/to/mt76-2026.03.19~39c960c3.tar.zst \
bash scripts/assemble-kit.sh /absolute/path/to/kit "$PWD/work/local-images"
```

本地生成：

| 文件 | 用途 |
|---|---|
| sk-d847n-initramfs.itb | 只读 RAM 检查/救援 |
| sk-d847n-installer.itb | 有条件开放目标分区的 RAM 安装环境 |
| kernel1.bin | 永久启动内核及厂商 FIT 封装 |
| rootfs.squashfs | 原生 OpenWrt 根文件系统 |
| flash.sh / SHA256SUMS | 守卫式安装脚本及完整性清单 |

这组镜像**不绑定某台设备的 EEPROM 或 MAC**，设计上可以复用；但含本地授权的微码及无线固件，不得在未确认再分发权时上传或转发。无需为每台设备再编译，且不得把私有备份和生成的镜像提交到 git。

## 3. 每台设备的安装步骤

1. 断开上游 WAN 及光纤，按 [原指南第 3–4 节](INSTALL.zh-CN.md) 连接 TTL/TFTP，启动 `sk-d847n-initramfs.itb`（U-Boot `bootm 0x88000000#conf@133`）。
2. 核对 U-Boot、NAND 几何、型号、全部分区名、偏移、只读权限及有线网络。先在 RAM 中运行 `/usr/sbin/skd847n-calibration --check`，只在 /tmp 提取并检查本机 4 KiB 校准。不满足条件立即停止。按原指南备份原厂数据。
3. 启动 `sk-d847n-installer.itb`，验证仅 mtd1、2、8、9 可写。传输本地 `kernel1.bin` 和 `rootfs.squashfs` 到 /tmp；核对 SHA256。
4. 参考 [原指南第 6 节](INSTALL.zh-CN.md)，在 RAM 安装器中手动运行其内置命令（用本地清单的真实哈希替换两个占位符）：

```sh
/usr/sbin/skd847n-flash /tmp/kernel1.bin KERNEL_SHA256 /tmp/rootfs.squashfs ROOTFS_SHA256 --erase-skd847n
```

**步骤 4 不可逆，会清除旧系统；不得在未完成实机验证时直接用于批量刷机。** 脚本先检查型号、MTD、镜像和校准，随后格式化 UBI 并写入 kernel1，最后核验读回。不修改 boot、parameter tags、wlan 或其他只读厂商分区。成功后人工重启；故障时停止并使用串口恢复，不强制清空整片 NAND。

## 4. 首次启动

持久 overlay 挂载后，启动脚本从各台设备自己的只读 WLAN/parameter tags 提取校准，并将 EEPROM 保存在本机。它同时为未设置的有线接口生成稳定的、本地管理 MAC；不声称复制原厂有线 MAC。无线模块仅在校准检查成功后加载，而且不放入普通模块自动加载目录。无线默认禁用，不应自动开启无密码 AP。若校准或驱动失败，保留有线管理，检查串口日志，禁止用随机默认 EEPROM 替代。

确认 `/rom`、`/overlay`、`iw phy`、真实校准加载日志、WAN DHCP、LuCI、防火墙、双频和断电持久化。设强 root 密码、实际使用地监管区域及无线密码后才开放 WAN/Wi-Fi。详见 [验证清单](VERIFICATION.md)。不要在公开 issue 或日志中粘贴本机 MAC、EEPROM、密钥、密码和原厂备份。

## 5. 发布门槛

- GitHub Actions 成功只能证明构建完成，不能证明成功刷机。
- 必须验证外置 NPU 微码在 RAM / NAND 启动时均正常、延迟加载 Wi-Fi 模块使用本机 EEPROM、UBI/overlay 正常以及两台独立设备无重复身份。
- 目前未获得专有微码公开分发授权，且上述通用流程尚未实机验证，所以不发布可直接刷写的公开 Release。
- 原 `build.sh bootstrap/device` 路线保持可用，作为已有单机适配的回退路径。
