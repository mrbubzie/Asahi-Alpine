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
