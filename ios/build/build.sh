#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Builds the program of ios/source on a Mac with Xcode 27 and packs it for make-ipa.py.
#
#   build.sh OUT_DIR
#
# Leaves OUT_DIR/orbe-program.zip (the app without the engine and the Android release) and OUT_DIR/build.log.
# It needs no Apple account: the result is signed by the tool that installs it. Run prepare.py first.
set -eu
[ "$#" -eq 1 ] || { sed -n '4,9p' "$0" >&2; exit 2; }
HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE=$HERE/../source
mkdir -p "$1"
OUT=$(CDPATH= cd -- "$1" && pwd)
DERIVED=$SOURCE/.build/derived

echo "building with $(xcodebuild -version | tr '\n' ' ')"
if ! xcodebuild -project "$SOURCE/Andarium/Andarium.xcodeproj" -scheme Andarium -configuration Release \
	-destination 'generic/platform=iOS' -derivedDataPath "$DERIVED" \
	CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build >"$OUT/build.log" 2>&1; then
	grep -E 'error:|warning: .*Orbe|BUILD FAILED' "$OUT/build.log" | sort -u | head -80 >&2
	exit 1
fi

APP=$DERIVED/Build/Products/Release-iphoneos/Andarium.app
[ -x "$APP/Andarium" ] || { echo "no program in $APP" >&2; exit 1; }
STAGE=$SOURCE/.build/program
rm -rf "$STAGE"
mkdir -p "$STAGE"
rsync -a --exclude /Frameworks --exclude /andarium-system --exclude /_CodeSignature "$APP/" "$STAGE/Andarium.app/"

# The installing tool reads what the program asks iOS for out of its signature, so it gets an anonymous one with
# the original's entitlements. The last lets a debugger attach, which JIT needs, and Apple's development signing
# adds it by itself.
ENTITLEMENTS=$SOURCE/.build/entitlements.plist
cp "$SOURCE/Andarium/Config/Andarium.entitlements" "$ENTITLEMENTS"
/usr/libexec/PlistBuddy -c 'Add :get-task-allow bool true' "$ENTITLEMENTS"
cp "$STAGE/Andarium.app/Andarium" "$SOURCE/.build/Andarium.signing"
codesign --force --sign - --identifier local.orbe.android --entitlements "$ENTITLEMENTS" "$SOURCE/.build/Andarium.signing"
codesign -d --entitlements - --xml "$SOURCE/.build/Andarium.signing" 2>/dev/null | grep -q increased-memory-limit
mv "$SOURCE/.build/Andarium.signing" "$STAGE/Andarium.app/Andarium"
chmod 755 "$STAGE/Andarium.app/Andarium"

rm -f "$OUT/orbe-program.zip"
(cd "$STAGE" && zip -qry "$OUT/orbe-program.zip" Andarium.app)
echo "built $(/usr/bin/stat -f %z "$OUT/orbe-program.zip") bytes: $OUT/orbe-program.zip"
