#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
if [ -n "$(git status --porcelain)" ]; then
    echo "Commit source changes before packaging a release." >&2
    exit 1
fi
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Packaging/Info.plist)"
ARCH="$(uname -m)"
BASE="PKHeXMac-$VERSION-$ARCH"
bash scripts/build.sh --release
bash scripts/test.sh
STAGE="$(mktemp -d "$ROOT/.build/release.XXXXXX")"
mkdir -p "$STAGE/image" "$STAGE/PKHeXMac-$VERSION-source/Upstream"
ditto "dist/PKHeX for Mac.app" "$STAGE/image/PKHeX for Mac.app"
ln -s /Applications "$STAGE/image/Applications"
hdiutil create -volname "PKHeX for Mac $VERSION" -srcfolder "$STAGE/image" -format UDZO -ov "dist/$BASE.dmg"
ditto -c -k --sequesterRsrc --keepParent "dist/PKHeX for Mac.app" "dist/$BASE.app.zip"
git archive HEAD | tar -x -C "$STAGE/PKHeXMac-$VERSION-source"
git -C Upstream archive HEAD PKHeX.Core Directory.Build.props LICENSE README.md \
    "Tests/PKHeX.Core.Tests/Legality/Legal/Generation 6/263 - Zigzagoon - 2746E8288E7E.pk6" \
    | tar -x -C "$STAGE/PKHeXMac-$VERSION-source/Upstream"
git -C Upstream rev-parse HEAD > "$STAGE/PKHeXMac-$VERSION-source/Upstream/UPSTREAM_REVISION"
ditto -c -k --keepParent "$STAGE/PKHeXMac-$VERSION-source" "dist/PKHeXMac-$VERSION-source.zip"
(cd dist && shasum -a 256 "$BASE.dmg" "$BASE.app.zip" "PKHeXMac-$VERSION-source.zip" > SHA256SUMS)
python3 scripts/verify-release.py "$VERSION" "$ARCH"
echo "Release files prepared in $ROOT/dist (ad-hoc signed, NOT notarized)."
