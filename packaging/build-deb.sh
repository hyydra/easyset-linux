#!/usr/bin/env bash
# Build dist/easyset_<version>_all.deb  (needs: dpkg-deb, make)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
VERSION="$(cat VERSION)"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

make install DESTDIR="$STAGE" PREFIX=/usr >/dev/null
# Python cache left in the source tree (by the tests, for example) is not part of the package
find "$STAGE" -type d -name __pycache__ -prune -exec rm -rf {} +
install -D -m 644 packaging/debian/copyright "$STAGE/usr/share/doc/easyset/copyright"
# automatic updates of the package itself (desktop/update/auto-update.sh)
install -D -m 644 packaging/apt/easyset-archive-keyring.gpg "$STAGE/usr/share/keyrings/easyset-archive-keyring.gpg"
install -D -m 644 packaging/debian/easyset-update.service "$STAGE/usr/lib/systemd/system/easyset-update.service"
install -D -m 644 packaging/debian/easyset-update.timer "$STAGE/usr/lib/systemd/system/easyset-update.timer"
# normalise permissions (mktemp makes the root 0700; the user's umask leaks into modes)
chmod 755 "$STAGE"
find "$STAGE" -type d -exec chmod 755 {} +
find "$STAGE" -type f -perm -u+x -exec chmod 755 {} +
find "$STAGE" -type f ! -perm -u+x -exec chmod 644 {} +
mkdir -p "$STAGE/DEBIAN" dist
SIZE="$(du -sk --exclude=DEBIAN "$STAGE" | cut -f1)"
sed -e "s/@VERSION@/$VERSION/" -e "s/@SIZE@/$SIZE/" packaging/debian/control.in > "$STAGE/DEBIAN/control"
install -m 755 packaging/debian/postinst packaging/debian/prerm "$STAGE/DEBIAN/"
printf '%s\n' /etc/easyset/easyset.conf /etc/lightdm/lightdm.conf.d/90-easyset.conf > "$STAGE/DEBIAN/conffiles"

dpkg-deb --root-owner-group --build "$STAGE" "dist/easyset_${VERSION}_all.deb" >/dev/null
echo "Built dist/easyset_${VERSION}_all.deb"
