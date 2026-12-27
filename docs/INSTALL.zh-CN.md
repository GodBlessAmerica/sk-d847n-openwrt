# SK-D847N 实验版安装指南

**仅限自行拥有并允许改造的设备。请先读完本文。** 初次 NAND 格式化将不可逆地清除旧光猫系统；不是官方升级方式。不同硬件版本、引导程序和 NAND 可能不兼容。不要因型号相同就跳过校验。保留原厂固件/引导与校准备份和可用的串口恢复手段。请勿在带电时插拔板上串口线。

## 1. 准备本地构建环境

Ubuntu 22.04 / WSL2，普通非 root 编译账户，建议 Linux 文件系统内有 60 GiB 以上空闲。典型依赖（通过系统管理员安装）：

```bash
sudo apt update
sudo apt install build-essential clang flex bison g++ gawk gcc-multilib g++-multilib gettext git libncurses-dev libssl-dev libelf-dev python3 python3-setuptools python3-dev rsync swig unzip zlib1g-dev file wget curl cpio device-tree-compiler u-boot-tools xz-utils zstd bc patch tar bzip2 quilt
git clone https://github.com/GodBlessAmerica/sk-d847n-openwrt.git
cd sk-d847n-openwrt
```

按授权从本地取得与 [SOURCES.md](SOURCES.md) 中 SHA256 相同的 ZX279133 NPU 微码。不得将它、任何备份或生成的固件上传到仓库。此前实验使用 pinned ZWRT 源码树中 `package/firmware/zte/flies/zx279133-npu.bin` 的对应微码。它未作为本项目附件分发。若不能取得合法且一致的版本，请停止。

## 2. 构建只读 bootstrap

```bash
NPU_FIRMWARE=/absolute/path/to/authorized-mcode.bin JOBS=8 bash scripts/build.sh bootstrap
```

输出 `work/out-bootstrap/sk-d847n-bootstrap.itb` 和 `SHA256SUMS`。此新脚本尚未在另一台机器验证完整构建；若失败，记录报错并停止，不要随意跳过哈希或补丁检查。若中途中断，保留日志，将本次对应的 `out-bootstrap`、`firmware-bootstrap` 移走再重试；不完整的内核源码树也应移走，脚本不会自动删除它。构建不会写入硬件。

## 3. 串口与 TFTP

- 断开光纤和上游 WAN，只接电脑与一个 LAN 网口。
- 断电后检查 PCB 的 JM01（原实验板标为 GND/VCC/RX/TX）。先确认电平；使用匹配逻辑电压的 USB-TTL，GND 共地、TX/RX 交叉。**不连接板上 VCC 或 5V 电源线**，设备用自己的电源供电。若不确定电平，先测量。
- PuTTY 串口 115200、8 data bits、none parity、1 stop bit、flow control none；通电后中断自动启动，进入 U-Boot `=>`。
- 电脑直连网卡设置 192.168.50.100/24，无默认网关；TFTP server 仅绑定该接口，根目录放 bootstrap，核验文件哈希。
- 只临时设置 U-Boot 网络环境，不执行 saveenv、nand erase/write、downver 等命令。

```text
setenv ipaddr 192.168.50.1
setenv serverip 192.168.50.100
ping 192.168.50.100
tftpboot 0x88000000 sk-d847n-bootstrap.itb
bootm 0x88000000#conf@133
```

如果不通，检查网口、TFTP根目录和防火墙规则，不要修改闪存。如果 U-Boot 无法中断、硬件或启动日志不匹配，停止。

## 4. 核对分区，提取本机校准

预期布局（大小与偏移为物理分区；mtd9 为虚拟拼接分区）：

| MTD | label | offset | size |
|---|---|---|---|
| 0 | boot | 0x00000000 | 2 MiB |
| 1 | ubiconcat0 | 0x00200000 | 32 MiB |
| 2 | kernel1 | 0x02200000 | 32 MiB |
| 3 | others | 0x04200000 | 6 MiB |
| 4 | parameter tags | 0x04800000 | 4 MiB |
| 5 | usercfg | 0x04c00000 | 8 MiB |
| 6 | middleware | 0x05400000 | 4 MiB |
| 7 | wlan | 0x05800000 | 4 MiB |
| 8 | ubiconcat1 | 0x05c00000 | 164 MiB |
| 9 | ubi | 拼接 1 + 8 | 196 MiB |

只读 bootstrap 应运行于 tmpfs，且所有 MTD 的 flags 都是 0x0，无 UBI 自动挂载，不启用无线。

```sh
cat /proc/mtd
cat /proc/mounts
for m in /sys/class/mtd/mtd[0-9]*; do
    [ -f "$m/name" ] || continue
    echo "$(basename "$m") $(cat "$m/name") flags=$(cat "$m/flags")"
done
ls -l /sys/class/ubi
```

确认准确后才读取以下文件；不要公开它们。完整的原厂固件恢复备份仍建议另行保存（包括坏块/OOB 信息，按设备支持的方式获取）。

```sh
dd if=/dev/mtd7ro of=/tmp/wlan.bin bs=131072
dd if=/dev/mtd4ro of=/tmp/parameter-tags.bin bs=131072
dd if=/dev/mtd0ro of=/tmp/boot.bin bs=131072
sha256sum /tmp/wlan.bin /tmp/parameter-tags.bin /tmp/boot.bin
passwd
dropbearkey -y -f /etc/dropbear/dropbear_ed25519_host_key
```

Windows PowerShell 中进入自行创建的本地私有备份目录，连接前核对串口显示的 SSH 主机指纹。新 RAM 启动时 host key 可能变化，只有确认是本机新启动后才清理对应旧 known_hosts 项。

```powershell
cmd.exe /c "ssh -T root@192.168.50.1 cat /tmp/wlan.bin > wlan.bin"
cmd.exe /c "ssh -T root@192.168.50.1 cat /tmp/parameter-tags.bin > parameter-tags.bin"
cmd.exe /c "ssh -T root@192.168.50.1 cat /tmp/boot.bin > boot.bin"
Get-FileHash wlan.bin,parameter-tags.bin,boot.bin -Algorithm SHA256
```

不要用文本重定向传输二进制。比较 SHA256 后，在 WSL 源码仓库中提取本机 EEPROM（替换以下文件路径）：

```bash
mkdir -p private
chmod 700 private
bash scripts/extract-calibration.sh /path/to/wlan.bin /path/to/parameter-tags.bin private/mt7916-eeprom.bin
```

提取必须返回成功，文件为 4096 B、芯片 ID 0x7916。若无法提取，不要使用别人的 EEPROM 或通用默认 EEPROM。

## 5. 生成本机专用固件

```bash
NPU_FIRMWARE=/absolute/path/to/authorized-mcode.bin bash scripts/build.sh device private/mt7916-eeprom.bin
```

生成 `work/out-device/` 下的：
- `sk-d847n-installer.itb`：RAM 安装环境，只开放目标 MTD。
- `kernel1.bin`：带 480 字节厂商引导头的永久内核。
- `rootfs.squashfs`：永久系统。
- `SHA256SUMS`：本地校验清单。

**这些文件包含/绑定本机身份与射频校准，只能供本机使用，不得公开发布。** 在 TFTP 目录仅临时放 installer，操作完删除；源代码中没有任何人的身份数据。

用上面相同的 U-Boot TFTP 步骤启动 installer（文件名改成 sk-d847n-installer.itb）。检查型号、mtd 布局，只有 1、2、8、9 flags 应为 0x400；0、3–7 必须保持 0x0。不要启动其他 UBI 自动格式化命令。

## 6. 正式写入（不可逆）

仅在已核验、已备份的目标设备上执行。在 RAM installer 中设置临时 root 密码、核对新 SSH 指纹。电脑端在输出目录下通过二进制安全方式传输两个镜像及 `scripts/flash.sh` 到光猫 /tmp（将脚本复制到输出目录再传输）：

```powershell
cmd.exe /c "ssh -T root@192.168.50.1 tee /tmp/kernel1.bin < kernel1.bin > NUL"
cmd.exe /c "ssh -T root@192.168.50.1 tee /tmp/rootfs.squashfs < rootfs.squashfs > NUL"
cmd.exe /c "ssh -T root@192.168.50.1 tee /tmp/flash.sh < flash.sh > NUL"
```

在串口比对 `sha256sum /tmp/kernel1.bin /tmp/rootfs.squashfs` 与当地生成的清单。脚本会格式化 mtd9 (物理 1+8)、建 rootfs 和 rootfs_data、写入并挂载检查，最后擦写 mtd2 并再次读回验证。**自动脚本是依据实测的逐条命令整理的，但尚未实机测试脚本本身。** 建议熟悉 NAND 的用户先审核每个命令，保持供电稳定。真实哈希从本机 SHA256SUMS 得到，不使用示例值：

```sh
sh /tmp/flash.sh /tmp/kernel1.bin KERNEL_SHA256 /tmp/rootfs.squashfs ROOTFS_SHA256 --erase-skd847n
```

任何错误立即停止，不强制继续，不使用整片擦除。如果已格式化后失败，保持 RAM 和串口环境，按实际 UBI 状态修复；不要直接重复全流程。成功后手动 `sync; reboot`，不要拦截 U-Boot 自启动。

## 7. 首次永久启动与恢复

断开 WAN，设置强 root 密码后，通过 LAN 打开 http://192.168.50.1。确认 `ubus call system board` 的 rootfs_type 为 squashfs，`df -h` /rom 和 /overlay 正常。配置应能在重启后保留，详见 [验证清单](VERIFICATION.md)。首次开放 Wi-Fi 前核对本机校准及实际使用地的监管区域。不要把个人配置加入 GitHub。

如果 NAND 启动失败，重新进入 U-Boot 用 TFTP 加载已保存的 **本机** RAM installer（或只读 bootstrap 排查）。不要修改原厂引导区、VID 或永久环境。此移植尚不具备官方 sysupgrade 支持，任何其他型号升级包都不能使用。
