#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
export DOTNET_CLI_TELEMETRY_OPTOUT=1
export DOTNET_NOLOGO=1
export DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1
RELEASE=false
case "${1:-}" in
    "") ;;
    --release) RELEASE=true ;;
    *) echo "Usage: bash scripts/build.sh [--release]" >&2; exit 1 ;;
esac

if [ ! -f Upstream/PKHeX.Core/PKHeX.Core.csproj ]; then
    echo "Missing PKHeX source. Run git submodule update --init --recursive (see README.md)." >&2
    exit 1
fi

if [ -x "$ROOT/.dotnet/dotnet" ]; then
    DOTNET="$ROOT/.dotnet/dotnet"
elif command -v dotnet >/dev/null 2>&1; then
    DOTNET="$(command -v dotnet)"
else
    mkdir -p .build
    curl -fsSL https://dot.net/v1/dotnet-install.sh -o .build/dotnet-install.sh
    bash .build/dotnet-install.sh --channel 10.0 --install-dir "$ROOT/.dotnet" --no-path
    DOTNET="$ROOT/.dotnet/dotnet"
fi

ARCH="$(uname -m)"
case "$ARCH" in
    arm64) RID=osx-arm64 ;;
    x86_64) RID=osx-x64 ;;
    *) echo "Unsupported architecture: $ARCH" >&2; exit 1 ;;
esac

swift build -c release
mkdir -p "$ROOT/.build" "$ROOT/dist"
STAGING="$(mktemp -d "$ROOT/.build/app-build.XXXXXX")"
APP="$STAGING/PKHeX for Mac.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources/Sprites" "$APP/Contents/Resources/Licenses"
"$DOTNET" publish Bridge/PKHeXMac.Bridge.csproj -c Release -r "$RID" --self-contained true \
    -o "$APP/Contents/Helpers" --nologo
cp .build/release/PKHeXMac "$APP/Contents/MacOS/PKHeXMac"
cp Packaging/Info.plist "$APP/Contents/Info.plist"
cp Upstream/LICENSE "$APP/Contents/Resources/Licenses/PKHeX-GPL-3.0.txt"
cp THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/Licenses/THIRD_PARTY_NOTICES.md"
SDK_ROOT="$("$DOTNET" --list-sdks | tail -n 1 | sed -E 's/.*\[(.*)\/sdk\]/\1/')"
cp "$SDK_ROOT/LICENSE.txt" "$APP/Contents/Helpers/LICENSE.txt"
cp "$SDK_ROOT/ThirdPartyNotices.txt" "$APP/Contents/Helpers/ThirdPartyNotices.txt"
if [ "$RELEASE" = false ] && [ -d "Upstream/PKHeX.Drawing.PokeSprite/Resources/img/Artwork Pokemon Sprites" ]; then
    cp "Upstream/PKHeX.Drawing.PokeSprite/Resources/img/Artwork Pokemon Sprites/"*.png "$APP/Contents/Resources/Sprites/"
fi
swift scripts/make-icon.swift "$ROOT/.build/AppIcon.iconset"
iconutil -c icns .build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
# Ad-hoc signing is for local previews only, not distribution or notarization.
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
DEST="$ROOT/dist/PKHeX for Mac.app"
# Keep the old bundle intact for running instances rather than truncating their executable or DLLs.
if [ -e "$DEST" ]; then mv "$DEST" "$STAGING/previous.app"; fi
if ! mv "$APP" "$DEST"; then
    if [ -e "$STAGING/previous.app" ]; then mv "$STAGING/previous.app" "$DEST"; fi
    exit 1
fi
echo "Built: $DEST"
