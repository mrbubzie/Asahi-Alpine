# Alpine Asahi v5.2
Native ARM64 GitHub Actions build. Official Alpine 3.25 minirootfs is expanded with signed Alpine system packages into a persistent disk installation; this is not a prebuilt standard ISO. Existing v4.12 GRUB 2.12 and initramfs approach retained. Root password alpine-asahi (change immediately). No SSH enabled by this kit.

Upload all files including .github/workflows. Run workflow manually. Flash decompressed image to USB (destructive to USB). Boot via existing Asahi U-Boot. Check rc-status -a, mount, setup-keymap, iwctl device list. Firmware importer reads paired ESP without modifying it. setup-alpine may still need network for optional packages; do not select internal disk in stock installer.

Internal installation: setup-asahi /dev/nvme0n1p6 /dev/nvme0n1p4 only after verifying partition identities and empty Btrfs target. Does not format; preserves default EFI loader and installs separate EFI/alpine/BOOTAA64.EFI, which must be chainloaded manually. Back up first. Touch ID userspace retained, experimental provisioning not enabled. No hardware or CI testing performed for this revision.

v5.2: firmware import tries the paired ESP first, then internal NVMe FAT partitions read-only. It caches extracted firmware and requires successful import or cached firmware before iwd starts. No Apple firmware is redistributed. First-time Wi-Fi credentials must still be entered using iwctl. Check rc-service asahi-firmware status and dmesg if Wi-Fi is absent. Hardware testing is required.

## v5.2
Removed unavailable busybox-initscripts from explicit APK dependencies; retains alpine-base, OpenRC and explicit inittab setup. CI and hardware testing pending.
