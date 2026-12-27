# Verification and limitations

## Observed on one physical unit (original experimental build)
- Stock U-Boot 2021.01-svn308776, 64-bit CPU, 512 MiB physical DDR, 256 MiB Winbond SPI NAND (128 KiB erase / 2048 B page / 128 B OOB).
- Automatic stock `zxboot` selected kernel1 after the former kernel0 area was formatted as UBI, correctly booted the vendor-header-wrapped FIT `conf@133`.
- Linux 7.3.10 recognized concatenated UBI 196 MiB; zero bad blocks in that tested UBI area. UBI rootfs and rootfs_data verified, NAND kernel and rootfs read-back matched source SHA256.
- SquashFS mounted as /rom, UBIFS as /overlay, overlayfs as /. About 160.8 MiB available initially. Rootfs type squashfs; serial boot no TFTP.
- RAM test confirmed IPv4 forwarding, firewall4 nft rules, WAN DHCP and DNS, SSH and LuCI; both Wi-Fi bands could operate as AP; a phone reached Internet.
- On initial PHY bring-up WAN DHCP sometimes needed `ifdown wan; sleep 2; ifup wan`. Do not claim stable 2.5GbE operation or offload throughput until measured.
- Boot args are forced by the kernel config. The auto-UBI-root patch finds ubiblock0_0. Bootloader may ignore the DTS explicit root= setting.
- MT7916 logged “eeprom load fail, use default bin” in the original permanent image: the intended default firmware was the unit's own extracted EEPROM, NOT a generic template. Verify actual calibration and both radio MACs before enabling wireless. If uncertain, keep radios disabled.
- Generic armsr userspace has stale 6.12 kernel package metadata; 7.3.10 kmodloader warning expected from removed incompatible modules. Target-specific generic feed is disabled in the new source recipe; ABI mismatch remains. Do not install generic kmods or do blanket upgrades.
- U-Boot early clock/VID and old kernel0 warnings appeared on the tested device; not proof that all variants can boot. Never change VID, bootloader, environment or factory partition solely to silence messages.

## Acceptance checklist (public source recipe, still untested end-to-end)
- [ ] Clean build at pinned commits using only locally authorized microcode.
- [ ] Read-only bootstrap starts on independently owned hardware; no Wi-Fi probe or flash writes.
- [ ] Device matches all MTD names/sizes/permissions and boot mode; export local factory data.
- [ ] Extract the per-unit calibration successfully and build private installer; validate radio calibration.
- [ ] Transfer with local SHA256 manifest; check installer MTD protections.
- [ ] Validate both mounted filesystems, kernel and rootfs read-back; keep serial recovery available.
- [ ] Boot from NAND without TFTP; /rom and /overlay shown in mount; set root password.
- [ ] Create a harmless /etc test file, reboot, verify and remove it.
- [ ] Test firewall, WAN DHCP/NAT, LAN DHCP, both Wi-Fi bands with country set for actual location, strong credentials and no WAN management.
- [ ] Cold power cycle and confirm configuration persists; benchmark throughput and stability.
- [ ] Separate recovery/sysupgrade work before considering a stable universal release.

No public binary release exists yet. The original experiment used a device-specific embedded EEPROM and local wired MACs; revised scripts intentionally build a read-only radio-disabled bootstrap and independently generate private per-device MACs. These changes have not yet been tested on-device.

## Experimental generic kit gate (new)
- [ ] Successful clean GitHub Actions kit build, checked module dependency closure and manifest.
- [ ] Locally assembled read-only RAM image boots with NPU firmware loaded from the filesystem.
- [ ] The new installer preflights target calibration before any erasure.
- [ ] Permanent NAND boot uses the same external NPU blob and matching modules.
- [ ] No MT7915E probe before own EEPROM preparation; validate both radio addresses and actual calibration source.
- [ ] Test two different physical units; no duplicate locally generated wired IDs or cross-device calibration.
- [ ] Confirm warm/cold boot, no WAN management, and persistence. Review all redistribution licenses before any public flashable Release.

The source checks exercise shell syntax, generic network config and mocked Linux module dependency ordering only. They are not a build or hardware test.
