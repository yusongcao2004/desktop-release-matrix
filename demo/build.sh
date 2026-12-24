#!/bin/sh
set -eu

if [ "$#" -ne 1 ] || [ -z "$1" ]; then
    echo 'Usage: demo/build.sh OUTPUT_DIRECTORY' >&2
    exit 2
fi

source_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)
case $1 in
    /*) output=$1 ;;
    *) output="./$1" ;;
esac
mkdir -p "$output"
CDPATH= cd -P -- "$output"
output=$PWD

lock="$output/.paper-build-lock"
if ! mkdir "$lock"; then
    echo 'Cannot reserve output directory for this build.' >&2
    exit 1
fi
stage=''
zip_id=''
cleanup() {
    # Roll back a partially published ZIP only while the same file is in place.
    if [ -n "$zip_id" ] && [ -d "$app" ] && [ ! -e "$stage/Paper.zip" ] &&
        [ -f "$output/Paper.zip" ] &&
        [ "$(stat -f '%d:%i' "$output/Paper.zip")" = "$zip_id" ]; then
        mv "$output/Paper.zip" "$stage/"
    fi
    if [ -n "$stage" ]; then find "$stage" -depth -delete; fi
    rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM
for target in "$output/Paper.app" "$output/Paper.zip"; do
    if [ -e "$target" ] || [ -L "$target" ]; then
        echo 'Paper.app or Paper.zip already exists. Choose another directory.' >&2
        exit 1
    fi
done

stage=$(mktemp -d "$lock/build.XXXXXXXX")
export TMPDIR="$stage"
app="$stage/Paper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
/usr/bin/clang -fno-modules -fobjc-arc -Wall -Wextra "$source_dir/main.m" \
    -framework Cocoa -o "$app/Contents/MacOS/Paper"
cp "$source_dir/../theme-assets/theme.json" "$app/Contents/Resources/theme.json"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleExecutable</key><string>Paper</string>
    <key>CFBundleName</key><string>Paper</string>
    <key>CFBundleIdentifier</key><string>PaperDemo</string>
    <key>CFBundleShortVersionString</key><string>2.0</string>
    <key>CFBundleVersion</key><string>2</string>
</dict>
</plist>
PLIST
/usr/bin/plutil -lint "$app/Contents/Info.plist" >/dev/null
(cd "$stage" && ZIP= ZIPOPT= /usr/bin/zip -Xqr Paper.zip Paper.app)
# Keep the inode in use throughout publication, even if another writer replaces the ZIP.
exec 3< "$stage/Paper.zip"
zip_id=$(stat -f '%d:%i' "$stage/Paper.zip")
for target in "$stage/Paper.zip" "$app"; do
    mv -n "$target" "$output/"
    if [ -e "$target" ]; then
        echo 'A release file already exists in the output directory.' >&2
        exit 1
    fi
done
echo 'Built Paper.app and Paper.zip'
