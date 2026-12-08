# Alpine 3.25 Asahi writable USB (experimental)
Run the included workflow on a native ARM64 runner. It consumes the existing Asahi-LTS kernel artifact. Flash the decompressed image to a USB drive only. Interrupt existing Asahi U-Boot and run `run bootcmd_usb0`. Root console autologin is intentionally enabled on live media; no SSH server is enabled. Changes persist on Btrfs.

Firmware is imported from the internal paired ESP, never redistributed. `iwctl` configures Wi-Fi. `setup-alpine` and other alpine-conf scripts are included; do not use automatic whole-disk partitioning on a Mac. Use `setup-asahi ROOT_PARTITION SYSTEM_ESP` for a dedicated Asahi UEFI-only environment with an empty preformatted Btrfs partition and its paired FAT ESP. It refuses an existing fallback EFI loader and never formats or repartitions. Boot the USB from that dedicated environment, not an existing OS's paired environment. Back up first. The installer copies the live system including any local changes and Wi-Fi credentials. Set a root password when prompted. Existing m1n1/U-Boot must be compatible with the kernel DTBs; this kit does not update them.

CI and physical boot have not been tested. Firmware import, kernel initramfs USB support, package availability and cross-repository artifact permissions require validation. Standard Alpine setup-disk is not Apple-aware.

## v3
Enforce executable modes after copying the overlay, including the OpenRC firmware service and both helper scripts. Enable localmount for the firmware service dependency.

## v4 experimental userspace integration
Uses the exact kernel run source commit and matching m1n1 artifact. Requires a full successful LTS run with both artifacts. Builds patched libfprint and fprintd in Alpine; Meson options and musl compatibility are not yet CI verified. Installs directly, not native APKs yet. Asahi scripts staged for review; update-m1n1 must not be run without checking boot paths. No automatic boot-chain update, SEP provisioning, or PAM changes. U-Boot remains the existing installed bootloader. Hardware testing required.

## v4.1
Remove unsupported fprintd Meson doc option; retain libfprint doc option. CI validation pending.

## v4.2
Use elogind and elogind-dev for fprintd sd-login compatibility; replace its Meson libsystemd dependency with libelogind while retaining -Dsystemd=false. No systemd init installation. CI and hardware validation pending.

### v4.4
Add Perl to the temporary build dependencies and check pod2man before configuring fprintd.

### v4.5
Explicitly link fprintd and its PAM module with libintl on musl; retain libintl at runtime.

### v4.6
Use Bash for the upstream asahi-scripts Makefile recipes, including brace expansion. Arch service files remain staged only.

## v4.7 boot compatibility
GRUB and grub-efi are pinned to Alpine v3.23 ARM64 2.12-r8 via a tagged repository. This is a temporary compatibility downgrade, not a claim of security equivalence with current GRUB. All other packages retain v3.25 repositories. The installer checks the existing EFI fallback loader before copying the root and refuses to replace it. No shared-ESP dual boot installation is implemented.

The USB ESP includes /alpine/Image, /alpine/initramfs and /extlinux/extlinux.conf for direct U-Boot fallback. At the U-Boot prompt, use `usb start`, `fatls usb 0:1 /alpine`, then `sysboot usb 0:1 fat ${scriptaddr} /extlinux/extlinux.conf` (if supported). Adjust USB index as needed. If sysboot is unavailable, manually load Image and initramfs and use booti with the firmware device tree. See root-partuuid.txt for root argument. Hardware validation pending. The kernel must support raw ARM64 Image boot for this fallback.

## v4.8
Standalone GRUB 2.12, expanded early hardware module feature, archive audit, root delay. Existing EFI loader remains protected. CI and hardware validation pending.

### v4.9
Bound libfprint/fprintd Git downloads to three 90-second attempts with progress, verify cloned commit IDs, then try commit-addressed GitLab archives with bounded retries. Archive fallback uses the same upstream and is not independently checksum-verified. Boot scripts unchanged.

### v4.10
Audit the compressed initramfs using host bsdtar (already installed by CI), rather than unavailable lsinitfs. Explicitly retain libelogind after build dependency cleanup.

### v4.11
GRUB selects the USB FAT filesystem by its UUID and loads /alpine/Image and /alpine/initramfs, passing the separate Btrfs UUID to Linux. First boot on tty1 prompts for a root password, then starts normal getty; no default password. The internal installer generates target-specific FAT and Btrfs UUIDs and still refuses an existing fallback EFI loader. No changes to kernel or initramfs selection. CI and hardware validation pending.

## v4.12 login correction (supersedes v4.11 first-login instructions)
Standard BusyBox getty and login, temporary USB root password `alpine-asahi`. Change it immediately with `passwd` before enabling networking or installing. No automatic password prompt. The internal installer still requests a separate root password. Build checks that root has an unlocked password hash. Physical validation pending.
