#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
[[ $(uname -m) == aarch64 ]]
mkdir -p output
work=$(mktemp -d)
root=$work/root
mkdir -p "$root" "$work/pkg"
loop=
cleanup() {
  for p in dev proc sys boot/efi; do umount -R "$root/$p" 2>/dev/null || true; done
  umount "$root" 2>/dev/null || true
  [[ -z $loop ]] || losetup -d "$loop" || true
  rm -rf "$work"
}
trap cleanup EXIT
(cd kernel; sha256sum -c SHA256SUMS)
mapfile -t pkgs < <(find kernel -name 'linux-asahi-lts-*.pkg.tar.zst' ! -name '*headers*')
[[ ${#pkgs[@]} == 1 ]]
bsdtar -xf "${pkgs[0]}" -C "$work/pkg"
mapfile -t versions < <(find "$work/pkg/usr/lib/modules" -mindepth 1 -maxdepth 1 -type d -printf '%f\n')
[[ ${#versions[@]} == 1 ]]
kver=${versions[0]}
mod="$work/pkg/usr/lib/modules/$kver"
test -s "$mod/vmlinuz"
find "$mod" -name '*j413.dtb' | grep -q .
base=https://dl-4.alpinelinux.org/alpine/v3.25/releases/aarch64
file=alpine-minirootfs-3.25.0-aarch64.tar.gz
(cd "$work"; curl -fsSLO "$base/$file"; curl -fsSLO "$base/$file.sha256"; sha256sum -c "$file.sha256")
img=$work/alpine.img
truncate -s 8G "$img"
parted -s "$img" mklabel gpt mkpart ESP fat32 1MiB 513MiB set 1 esp on mkpart root btrfs 513MiB 100%
loop=$(losetup --find --show --partscan "$img")
udevadm settle
mkfs.vfat -F32 "${loop}p1"
mkfs.btrfs -f -L ALPINE "${loop}p2"
mount "${loop}p2" "$root"
tar -xzf "$work/$file" -C "$root"
mkdir -p "$root/boot/efi" "$root/dev" "$root/proc" "$root/sys"
mount "${loop}p1" "$root/boot/efi"
for p in dev proc sys; do mount --rbind "/$p" "$root/$p"; mount --make-rslave "$root/$p"; done
cp -L /etc/resolv.conf "$root/etc/resolv.conf"
printf '%s\n' https://dl-4.alpinelinux.org/alpine/v3.25/main https://dl-4.alpinelinux.org/alpine/v3.25/community > "$root/etc/apk/repositories"
chroot "$root" apk add alpine-base alpine-conf busybox-initscripts openrc kbd kbd-bkeymaps tzdata ca-certificates linux-firmware mkinitfs btrfs-progs efibootmgr iwd dbus openresolv rsync cpio util-linux e2fsprogs sudo kmod mesa-dri-gallium mesa-vulkan-asahi pipewire wireplumber bluez alsa-utils
# Restrict the older repository to explicitly tagged GRUB packages.
printf '%s\n' '@grubcompat https://dl-4.alpinelinux.org/alpine/v3.23/main' >> "$root/etc/apk/repositories"
chroot "$root" apk add 'grub@grubcompat=2.12-r8' 'grub-efi@grubcompat=2.12-r8'
chroot "$root" grub-install --version | grep -E '2\.12([[:space:]]|$)'
bash build-userspace.sh "$root" "$PWD/lts-source"
mkdir -p "$root/lib/modules/$kver"
cp -a "$mod/." "$root/lib/modules/$kver/"
install -m644 "$mod/vmlinuz" "$root/boot/vmlinuz-asahi-lts"
rm -f "$root/lib/modules/$kver/build" "$root/lib/modules/$kver/source"
chroot "$root" depmod "$kver"
# Include the Apple platform providers, not just generic USB host drivers.
mkdir -p "$root/etc/mkinitfs/features.d"
(cd "$root/lib/modules/$kver"; find kernel -type f \( -name '*.ko' -o -name '*.ko.*' \) | grep -E '^kernel/(drivers/(usb|phy|reset|soc|clk|pinctrl|iommu|power|regulator|mailbox|spi|hid|input|scsi|block|nvme|i2c|mfd|extcon|gpio|dma|nvmem|firmware)/|fs/btrfs/)' | sort) > "$root/etc/mkinitfs/features.d/asahi.modules"
test -s "$root/etc/mkinitfs/features.d/asahi.modules"
printf 'features="base btrfs nvme usb asahi"\n' > "$root/etc/mkinitfs/mkinitfs.conf"
chroot "$root" mkinitfs -o /boot/initramfs-asahi-lts "$kver"
# Audit the actual archive, including compressed kernel modules.
bsdtar -tf "$root/boot/initramfs-asahi-lts" > output/initramfs-contents.txt
for pattern in 'dwc3' 'btrfs' 'usb.storage' 'apple'; do
  grep -Ei "$pattern" output/initramfs-contents.txt >/dev/null || grep -Ei "$pattern" "$root/lib/modules/$kver/modules.builtin" >/dev/null || { echo "Missing early boot support: $pattern" >&2; exit 1; }
done
uuid=$(blkid -s UUID -o value "${loop}p2")
esp=$(blkid -s UUID -o value "${loop}p1")
printf 'UUID=%s / btrfs defaults,rw 0 0\nUUID=%s /boot/efi vfat defaults 0 2\n' "$uuid" "$esp" > "$root/etc/fstab"
mkdir -p "$root/boot/grub" "$root/boot/efi/EFI/BOOT"
cat > "$root/boot/grub/grub.cfg" <<GRUB
set timeout=5
menuentry 'Alpine Asahi LTS' {
 search --no-floppy --fs-uuid --set=root $esp
 linux /alpine/Image root=UUID=$uuid rootfstype=btrfs rw init=/sbin/init rootwait rootdelay=15 firmware_class.path=/lib/firmware/vendor
 initrd /alpine/initramfs
}
GRUB
# Embed configuration and modules so startup does not depend on a disk prefix.
chroot "$root" grub-mkstandalone -O arm64-efi --modules="part_gpt fat btrfs normal linux search search_fs_uuid configfile" -o /boot/efi/EFI/BOOT/BOOTAA64.EFI "boot/grub/grub.cfg=/boot/grub/grub.cfg"
# FAT-based direct U-Boot fallback, using the live firmware device tree.
mkdir -p "$root/boot/efi/alpine" "$root/boot/efi/extlinux"
cp "$root/boot/vmlinuz-asahi-lts" "$root/boot/efi/alpine/Image"
cp "$root/boot/initramfs-asahi-lts" "$root/boot/efi/alpine/initramfs"
partuuid=$(blkid -s PARTUUID -o value "${loop}p2")
cat > "$root/boot/efi/extlinux/extlinux.conf" <<EXTLINUX
DEFAULT alpine
TIMEOUT 30
LABEL alpine
  MENU LABEL Alpine Asahi LTS (direct)
  LINUX /alpine/Image
  INITRD /alpine/initramfs
  APPEND root=PARTUUID=$partuuid rootfstype=btrfs rw init=/sbin/init rootwait rootdelay=15 firmware_class.path=/lib/firmware/vendor
EXTLINUX
printf '%s\n' "$partuuid" > output/root-partuuid.txt
chroot "$root" grub-install --version > output/grub-version.txt
printf 'alpine-asahi\n' > "$root/etc/hostname"
for s in devfs dmesg mdev hwdrivers; do chroot "$root" rc-update add "$s" sysinit; done
for s in root modules sysctl hostname bootmisc syslog; do chroot "$root" rc-update add "$s" boot; done
cp -a overlay/. "$root/"
install -d "$root/usr/sbin"
ln -sf /usr/local/sbin/setup-asahi "$root/usr/sbin/setup-asahi"
ln -sf /usr/local/sbin/asahi-firmware-import "$root/usr/sbin/asahi-firmware-import"
# GitHub uploads may strip executable bits; enforce installed modes.
chmod 0755 "$root/etc/init.d/asahi-firmware" \
  "$root/usr/local/sbin/asahi-firmware-import" \
  "$root/usr/local/sbin/setup-asahi"
for s in /etc/init.d/asahi-firmware /usr/local/sbin/asahi-firmware-import /usr/local/sbin/setup-asahi; do
  test -x "$root$s"
done
chroot "$root" rc-update add localmount boot
chroot "$root" rc-update add dbus default
chroot "$root" rc-update add asahi-firmware boot
chroot "$root" rc-update add iwd default
# Explicitly restore native Alpine boot sequence, even if bootstrap inittab was container-oriented.
sed -i '/^[[:space:]]*::\(sysinit\|wait\|shutdown\|ctrlaltdel\):/d' "$root/etc/inittab"
cat > "$work/inittab" <<'INIT'
::sysinit:/sbin/openrc sysinit
::sysinit:/sbin/openrc boot
::wait:/sbin/openrc default
::shutdown:/sbin/openrc shutdown
::ctrlaltdel:/sbin/reboot
INIT
cat "$root/etc/inittab" >> "$work/inittab"
cp "$work/inittab" "$root/etc/inittab"
chroot "$root" apk info -e kbd-bkeymaps tzdata alpine-base
chroot "$root" test -x /usr/sbin/setup-asahi
# Use standard BusyBox getty/login; avoid a custom first-login process.
# Temporary local USB credential: change immediately after logging in.
sed -i '/^[[:space:]]*tty1:/d' "$root/etc/inittab"
printf '%s\n' 'tty1::respawn:/sbin/getty 38400 tty1' >> "$root/etc/inittab"
printf '%s\n' 'root:alpine-asahi' | chroot "$root" /bin/busybox chpasswd
rm -f "$root/etc/asahi-first-login.pending"
grep -Fx 'tty1::respawn:/sbin/getty 38400 tty1' "$root/etc/inittab"
awk -F: '$1=="root" && $2 ~ /^\$/ {ok=1} END {exit !ok}' "$root/etc/shadow"
printf '%s\n' 'Alpine Asahi USB v5.1 - local root login; change temporary password immediately.' > "$root/etc/issue"
printf '%s\n' 'v5.1' > output/image-version.txt
chroot "$root" grub-script-check /boot/grub/grub.cfg
cmp "$root/boot/vmlinuz-asahi-lts" "$root/boot/efi/alpine/Image"
cmp "$root/boot/initramfs-asahi-lts" "$root/boot/efi/alpine/initramfs"
rm -f "$root/etc/resolv.conf"
touch "$root/etc/resolv.conf"
test -s "$root/boot/efi/EFI/BOOT/BOOTAA64.EFI"
test -s "$root/boot/initramfs-asahi-lts"
cp kernel/run-id output/kernel-run-id.txt
printf '%s\n' "$kver" > output/kernel-version.txt
# Export a deployment tree without mounted virtual filesystems or ESP.
for p in dev proc sys; do umount -R "$root/$p"; done
umount "$root/boot/efi"
tar --numeric-owner --xattrs --acls -C "$root" -cpf - . | zstd -T2 -6 -o output/alpine-asahi-rootfs.tar.zst
umount "$root"
losetup -d "$loop"; loop=
zstd -T2 -6 "$img" -o output/alpine-asahi.img.zst
(cd output; sha256sum *.zst *.txt > SHA256SUMS)
