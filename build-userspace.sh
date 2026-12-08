#!/bin/bash
set -euo pipefail
root=$1
src=$2
mkdir -p "$root/tmp/asahi-port" "$root/usr/lib/asahi-boot"
cp -a "$src/userspace/packages/." "$root/tmp/asahi-port/"
cp -a "$src/integration/asahi-scripts" "$root/tmp/asahi-port/scripts"
install -m644 m1n1.bin "$root/usr/lib/asahi-boot/m1n1.bin"
chroot "$root" apk add bash coreutils gzip python3 keyutils linux-pam polkit eudev elogind libintl glib libgusb libgudev openssl pixman cairo
chroot "$root" apk add --virtual .asahi-build perl build-base git meson ninja pkgconf glib-dev libgusb-dev libgudev-dev openssl-dev pixman-dev cairo-dev gobject-introspection-dev eudev-dev linux-pam-dev elogind-dev polkit-dev dbus-dev python3-dev py3-packaging gettext-dev linux-headers
chroot "$root" /bin/bash -se <<'BUILD'
cd /tmp/asahi-port
p=$PWD/libfprint-asahi-lts
git clone --depth 1 --branch v1.94.100 https://gitlab.freedesktop.org/libfprint/libfprint.git libfprint
 git -C libfprint apply --check "$p/libfprint-1.94.100-apple-sep.patch"
 git -C libfprint apply "$p/libfprint-1.94.100-apple-sep.patch"
install -Dm644 "$p/apple-sep.h" /tmp/asahi-port/include/linux/apple-sep.h
CFLAGS=-I/tmp/asahi-port/include meson setup libfprint/build libfprint --prefix=/usr --libdir=lib -Ddrivers=default -Dintrospection=true -Dgtk-examples=false -Ddoc=false -Dinstalled-tests=false
meson compile -C libfprint/build
meson install -C libfprint/build
 git clone --depth 1 --branch v1.94.5 https://gitlab.freedesktop.org/libfprint/fprintd.git fprintd
# OpenRC: use elogind's sd-login compatibility library instead of libsystemd.
python3 - <<'PATCH'
from pathlib import Path
p = Path('fprintd/meson.build')
s = p.read_text()
assert "'libsystemd'" in s, 'Expected libsystemd dependency not found'
# Preserve Meson option names; only redirect dependency resolution.
import re
s = re.sub(r"dependency\(\s*'libsystemd'", "dependency('libelogind'", s)
s = re.sub(r"dependency\(\s*get_option\('libsystemd'\)", "dependency('libelogind'", s)
p.write_text(s)
PATCH
pkg-config --exists libelogind
command -v pod2man
# gettext on musl requires explicit libintl linkage, including PAM.
meson setup fprintd/build fprintd --prefix=/usr --libdir=lib -Dsystemd=false -Dc_link_args=-lintl
meson compile -C fprintd/build
meson install -C fprintd/build
cd /tmp/asahi-port/asahi-lts-touchid
install -Dm755 asahi-lts-enroll /usr/bin/asahi-lts-enroll
install -Dm755 asahi-sep-probe /usr/bin/asahi-sep-probe
for f in extract-mesa-calibration.py apfs-xart-inspect.py; do install -Dm755 "$f" "/usr/lib/asahi-lts-touchid/$f"; done
install -Dm644 asahi-lts-safe.conf /etc/modprobe.d/asahi-lts-safe.conf
for f in README.md XART-SAFETY.md load-driver; do install -Dm644 "$f" "/usr/share/doc/asahi-lts-touchid/$f"; done
cd /tmp/asahi-port
 git clone https://github.com/AsahiLinux/asahi-scripts.git upstream
python3 scripts/apply.py upstream
# Replace Arch-only DTB discovery with the imported kernel tree.
python3 - <<'PY'
from pathlib import Path
p=Path('upstream/update-m1n1'); s=p.read_text(); a='if [ -z "$DTBS" ]; then'; assert a in s
s=s.replace(a, 'if [ -z "$DTBS" ]; then\n    DTBS=$(find /lib/modules -path "*/dtbs/*" -name "*.dtb")\nfi\n'+a,1); p.write_text(s)
PY
make -C upstream SHELL=/bin/bash PREFIX=/usr DESTDIR=/tmp/asahi-port/stage install-arch
# Keep maintenance tools staged for explicit review; do not install pacman hooks.
mkdir -p /usr/share/asahi-lts/scripts
cp -a /tmp/asahi-port/stage/. /usr/share/asahi-lts/scripts/
install -Dm755 upstream/update-m1n1 /usr/bin/update-m1n1
apk del .asahi-build
BUILD
rm -rf "$root/tmp/asahi-port"
