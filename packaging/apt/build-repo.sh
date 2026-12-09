#!/usr/bin/env bash
# Build a simple apt repo layout from dist/*.deb into apt-repo/ (for GitHub Pages).
# Unsigned by default; set SIGNING_KEY (armored private key contents) to sign.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
REPO_DIR="${1:-apt-repo}"
COMPONENT="main"
# Package is Architecture: all, but apt clients look up their own arch.
ARCHES="all amd64 arm64"
DIST="stable"

rm -rf "$REPO_DIR"
mkdir -p "$REPO_DIR/pool/$COMPONENT"
for a in $ARCHES; do mkdir -p "$REPO_DIR/dists/$DIST/$COMPONENT/binary-$a"; done

cp dist/*.deb "$REPO_DIR/pool/$COMPONENT/"

(
  cd "$REPO_DIR"
  dpkg-scanpackages --multiversion "pool/$COMPONENT" /dev/null > "dists/$DIST/$COMPONENT/binary-all/Packages"
  gzip -9fk "dists/$DIST/$COMPONENT/binary-all/Packages"
  for a in $ARCHES; do
    [ "$a" = "all" ] && continue
    cp "dists/$DIST/$COMPONENT/binary-all/Packages" "dists/$DIST/$COMPONENT/binary-$a/Packages"
    cp "dists/$DIST/$COMPONENT/binary-all/Packages.gz" "dists/$DIST/$COMPONENT/binary-$a/Packages.gz"
  done
)

# Release file
cat > "$REPO_DIR/dists/$DIST/Release" <<EOF
Origin: easyset
Label: easyset
Suite: $DIST
Codename: $DIST
Architectures: all amd64 arm64
Components: $COMPONENT
Description: easyset linux apt repository
Date: $(date -Ru)
EOF
{
  echo "MD5Sum:"
  (cd "$REPO_DIR/dists/$DIST" && find "$COMPONENT" -type f | sort | while read -r f; do
      printf ' %s %8s %s\n' "$(md5sum "$f" | awk '{print $1}')" "$(wc -c < "$f")" "$f"
    done)
  echo "SHA256:"
  (cd "$REPO_DIR/dists/$DIST" && find "$COMPONENT" -type f | sort | while read -r f; do
      printf ' %s %8s %s\n' "$(sha256sum "$f" | awk '{print $1}')" "$(wc -c < "$f")" "$f"
    done)
} >> "$REPO_DIR/dists/$DIST/Release"

# Optional signing (SIGNING_KEY env = armored private key contents)
if [ -n "${SIGNING_KEY:-}" ] && command -v gpg >/dev/null 2>&1; then
  GNUPGHOME="$(mktemp -d)"
  export GNUPGHOME
  chmod 700 "$GNUPGHOME"
  trap 'rm -rf "$GNUPGHOME"' EXIT
  printf '%s' "$SIGNING_KEY" | gpg --batch --import >/dev/null 2>&1
  KEYID="${SIGNING_KEY_ID:-$(gpg --list-secret-keys --with-colons | awk -F: '/^sec/{print $5; exit}')}"
  gpg --batch --yes --default-key "$KEYID" -abs -o "$REPO_DIR/dists/$DIST/Release.gpg" "$REPO_DIR/dists/$DIST/Release"
  gpg --batch --yes --default-key "$KEYID" --clearsign -o "$REPO_DIR/dists/$DIST/InRelease" "$REPO_DIR/dists/$DIST/Release"
  gpg --batch --yes --armor --export "$KEYID" > "$REPO_DIR/public.key"
fi

# Simple index page
cat > "$REPO_DIR/index.html" <<'HTML'
<!doctype html><html><head><meta charset="utf-8"><title>easyset apt repo</title></head>
<body><h1>easyset linux apt repository</h1>
<h2>Install (signed)</h2>
<pre>
curl -fsSL https://hyydra.github.io/easyset-linux/public.key | sudo gpg --dearmor -o /usr/share/keyrings/easyset.gpg
echo "deb [signed-by=/usr/share/keyrings/easyset.gpg] https://hyydra.github.io/easyset-linux stable main" | sudo tee /etc/apt/sources.list.d/easyset.list
sudo apt update && sudo apt install easyset
</pre>
<h2>Install (unsigned / no key yet)</h2>
<pre>
echo "deb [trusted=yes] https://hyydra.github.io/easyset-linux stable main" | sudo tee /etc/apt/sources.list.d/easyset.list
sudo apt update && sudo apt install easyset
</pre>
</body></html>
HTML

echo "Built apt repo in $REPO_DIR"
