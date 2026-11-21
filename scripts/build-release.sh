#!/bin/bash
set -euo pipefail

project_dir=$(cd "$(dirname "$0")/.." && pwd)
release_dir="$project_dir/dist"
derived_data="$project_dir/.build/xcode-release"

# Respect custom Xcode installations and also work when xcode-select points to CLT.
if [[ -z ${DEVELOPER_DIR:-} && ! -x $(/usr/bin/xcode-select -p)/usr/bin/xcodebuild ]]; then
    export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

/usr/bin/xcrun xcodebuild \
    -project "$project_dir/Switcher.xcodeproj" \
    -scheme Switcher \
    -configuration Release \
    -destination 'generic/platform=macOS' \
    -derivedDataPath "$derived_data" \
    'ARCHS=arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM= \
    build

app="$derived_data/Build/Products/Release/Switcher.app"
for arch in arm64 x86_64; do
    /usr/bin/lipo "$app/Contents/MacOS/Switcher" -verify_arch "$arch"
done
mkdir -p "$release_dir"
staging_dir=$(mktemp -d "$release_dir/package.XXXXXX")
trap 'rm -rf "$staging_dir"' EXIT
/usr/bin/ditto -c -k --keepParent "$app" "$staging_dir/Switcher.zip"
/usr/bin/ditto -x -k "$staging_dir/Switcher.zip" "$staging_dir"
/usr/bin/codesign --verify --all-architectures --strict "$staging_dir/Switcher.app"

if [[ -e "$release_dir/Switcher.app" ]]; then
    mv "$release_dir/Switcher.app" "$staging_dir/previous.app"
fi
if ! mv "$staging_dir/Switcher.app" "$release_dir/" || ! mv -f "$staging_dir/Switcher.zip" "$release_dir/Switcher.zip"; then
    if [[ ! -e "$staging_dir/Switcher.app" ]]; then
        mv "$release_dir/Switcher.app" "$staging_dir/Switcher.app"
    fi
    if [[ -e "$staging_dir/previous.app" ]]; then
        mv "$staging_dir/previous.app" "$release_dir/Switcher.app"
    fi
    exit 1
fi
printf '%s\n' "$release_dir/Switcher.app" "$release_dir/Switcher.zip"
