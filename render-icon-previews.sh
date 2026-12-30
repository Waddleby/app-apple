#!/bin/sh
# Render the previews in Settings from the Icon Composer files. An app cannot load its own icons as images on iOS.
# Run this after changing an icon and commit the result.
set -eu
cd "$(dirname "$0")"
tool="$(xcode-select -p)/../Applications/Icon Composer.app/Contents/Executables/ictool"
catalog=Sources/Previews.xcassets
info='"info":{"author":"xcode","version":1}'
mkdir -p "$catalog"
echo "{$info}" > "$catalog/Contents.json"
for icon in AppIcon Sunrise Ice; do
    set="$catalog/${icon}Preview.imageset"
    mkdir -p "$set"
    for look in Default Dark; do
        "$tool" "Sources/$icon.icon" --export-image --output-file "$set/$look.png" --platform iOS --rendition "$look" \
            --width 72 --height 72 --scale 3 --design-generation 27 > /dev/null
    done
    cat > "$set/Contents.json" <<JSON
{"images":[{"idiom":"universal","filename":"Default.png"},{"idiom":"universal","filename":"Dark.png","appearances":[{"appearance":"luminosity","value":"dark"}]}],$info}
JSON
done
