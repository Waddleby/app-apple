#!/bin/sh
# Build self-contained local apps without an Apple development team. Name a platform to build only that one.
# These are optimized builds to use. python3 ci.py has the checks.
set -eu
cd "$(dirname "$0")"
for platform in ${1:-macosx iphonesimulator}; do
    case "$platform" in
        macosx) destination='platform=macOS,arch=arm64'; folder=Mac ;;
        iphonesimulator) destination='generic/platform=iOS Simulator'; folder=Simulator ;;
        *) echo "Unknown platform $platform" >&2; exit 1 ;;
    esac
    output="$PWD/build/$folder"
    xcodebuild -quiet -project Waddleby.xcodeproj -scheme Waddleby \
        -configuration Release -sdk "$platform" -destination "$destination" \
        -derivedDataPath "$PWD/.cache/LocalBuild" -clonedSourcePackagesDirPath "$PWD/.cache/Packages" \
        CONFIGURATION_BUILD_DIR="$output" ARCHS=arm64 CODE_SIGN_IDENTITY=- \
        CODE_SIGN_STYLE=Manual CODE_SIGN_ENTITLEMENTS="" DEVELOPMENT_TEAM="" build
    codesign --verify --strict "$output/Waddleby.app"
    info="$output/Waddleby.app/Info.plist"
    if [ "$platform" = macosx ]; then info="$output/Waddleby.app/Contents/Info.plist"; fi
    [ "$(plutil -extract CFBundleDisplayName raw "$info")" = Waddleby ]
    echo "Verified $output/Waddleby.app"
done
