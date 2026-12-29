#!/bin/bash
# Copyright (C) MMVIII - MMXXVI Execute Software.  All rights reserved.
# SPDX-License-Identifier: MIT
# Invoked by ./photon deb with an absolute output path.
set -euo pipefail
umask 022
source scripts/environment.sh
target=$1
[[ $target = /*.deb && ! -e $target && ! -L $target ]] || fail "Choose a new .deb file."
for tool in desktop-file-validate dpkg-deb dpkg-shlibdeps dpkg-gencontrol; do
  command -v "$tool" >/dev/null || fail "Missing $tool. Install dpkg-dev and desktop-file-utils."
done
[[ $(dpkg --print-architecture) = amd64 ]] || fail "Photon requires an amd64 build host."
release=$(<version)
[[ $release =~ ^v([0-9]+)(-rc\.([0-9]+))?$ ]] || fail "Unexpected Photon version."
base=${BASH_REMATCH[1]}.0${BASH_REMATCH[3]:+~rc${BASH_REMATCH[3]}}
export SOURCE_DATE_EPOCH=${SOURCE_DATE_EPOCH:-$(date +%s)}
stamp=$(date -u -d "@$SOURCE_DATE_EPOCH" +%Y%m%d%H%M%S)
version="$base+local$stamp-1"
package=anomalous-photon
app=org.anomalous.photon
stage=$(mktemp -d "$(dirname "$target")/.photon-deb.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT
tree=debian/$package
payload=$tree/usr/lib/$package
mkdir -p "$stage/$tree/usr/lib"
# Use the portable layout verbatim, including the Djinn build and notices.
./photon package "$stage/$payload" | sed '/^Launch /d'
cp scripts/debian/control "$stage/debian/"
cd "$stage"
find "$payload" -type d -exec chmod 755 {} +
find "$payload" -type f -exec chmod 644 {} +
chmod 755 "$payload/photon" "$payload/lib/photon" "$payload/lib/engine"
mkdir "$tree/DEBIAN" "$tree/usr/bin"
ln -s "../lib/$package/photon" "$tree/usr/bin/photon"
entry=$tree/usr/share/applications/$app.desktop
install -Dm644 "$root/scripts/debian/$app.desktop" "$entry"
desktop-file-validate "$entry"
install -Dm644 "$payload/share/photon.svg" "$tree/usr/share/icons/hicolor/scalable/apps/$app.svg"
install -Dm644 "$payload/license" "$tree/usr/share/doc/$package/copyright"
ln -s "../../../lib/$package/readme.md" "$tree/usr/share/doc/$package/README.md"

cat >debian/changelog <<CHANGELOG
$package ($version) unstable; urgency=medium

  * Local Linux build of Photon $release.

 -- Photon local build <root@localhost>  $(date -uR -d "@$SOURCE_DATE_EPOCH")
CHANGELOG
(cd "$tree" && find usr -type f -print0 | LC_ALL=C sort -z | xargs -0 md5sum > DEBIAN/md5sums)
dpkg-shlibdeps "$payload/lib/photon" "$payload/lib/engine" "$payload/lib/libnilwebview.so"
dpkg-gencontrol -P"$tree"
dpkg-deb --root-owner-group --build "$tree" photon.deb
# Publish only a complete package. Never follow or replace an existing target.
ln -T photon.deb "$target"
echo "Built $target ($version)"
