#!/bin/bash
set -euo pipefail
root=$1
src=$2
mkdir -p "$root/tmp/asahi-port" "$root/usr/lib/asahi-boot"
cp -a "$src/userspace/packages/." "$root/tmp/asahi-port/"
cp -a "$src/integration/asahi-scripts" "$root/tmp/asahi-port/scripts"
install -m644 m1n1.bin "$root/usr/lib/asahi-boot/m1n1.bin"
chroot "$root" apk add bash coreutils gzip python3 keyutils linux-pam polkit eudev elogind libelogind libintl glib libgusb libgudev openssl pixman cairo
chroot "$root" apk add --virtual .asahi-build perl build-base git curl ca-certificates meson ninja pkgconf glib-dev libgusb-dev libgudev-dev openssl-dev pixman-dev cairo-dev gobject-introspection-dev eudev-dev linux-pam-dev elogind-dev polkit-dev dbus-dev python3-dev py3-packaging gettext-dev linux-headers
chroot "$root" /bin/bash -se <<'BUILD'
cd /tmp/asahi-port
# Bound network operations; never silently switch source versions.
fetch_release() {
    local name=$1 tag=$2 commit=$3 url=$4 attempt actual archive
    for attempt in 1 2 3; do
        echo "Fetching $name $tag (Git attempt $attempt/3)"
        rm -rf -- "$name"
        if timeout -k 10 90 git -c http.lowSpeedLimit=1024 -c http.lowSpeedTime=30 clone --progress --depth 1 --branch "$tag" "$url.git" "$name"; then
            actual=$(git -C "$name" rev-parse HEAD)
            if [[ "$actual" != "$commit" ]]; then
                echo "Unexpected revision: $actual (expected $commit)" >&2
                return 1
            fi
            return 0
        fi
        sleep 3
    done
    rm -rf -- "$name"
    archive="$PWD/$name-source.tar.gz"
    for attempt in 1 2 3; do
        echo "Fetching $name archive at pinned commit $commit (attempt $attempt/3)"
        rm -f -- "$archive"
        if curl --fail --location --show-error --connect-timeout 15 --max-time 90 --output "$archive" "$url/-/archive/$commit/$name-$commit.tar.gz"; then
            mkdir -p "$name"
            tar -xzf "$archive" --strip-components=1 -C "$name"
            test -s "$name/meson.build"
            rm -f -- "$archive"
            echo "Archive fetched by pinned commit URL; archive content is not independently hash-verified."
            return 0
        fi
        sleep 3
    done
    echo "Unable to download $name from upstream" >&2
    return 1
}
p=$PWD/libfprint-asahi-lts
fetch_release libfprint v1.94.100 80a4b5ec612892c5c056c48dddaa561452cf37ec https://gitlab.freedesktop.org/libfprint/libfprint
 git -C libfprint apply --check "$p/libfprint-1.94.100-apple-sep.patch"
 git -C libfprint apply "$p/libfprint-1.94.100-apple-sep.patch"
install -Dm644 "$p/apple-sep.h" /tmp/asahi-port/include/linux/apple-sep.h
CFLAGS=-I/tmp/asahi-port/include meson setup libfprint/build libfprint --prefix=/usr --libdir=lib -Ddrivers=default -Dintrospection=true -Dgtk-examples=false -Ddoc=false -Dinstalled-tests=false
meson compile -C libfprint/build
meson install -C libfprint/build
fetch_release fprintd v1.94.5 b54a007ccf58ac0ae074c7151b223f35cbd17306 https://gitlab.freedesktop.org/libfprint/fprintd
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
