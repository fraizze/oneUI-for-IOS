#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# What Xcode 26 can check, on the Macs that GitHub has plenty of. The sources want the iOS 27.2 SDK, so the app is
# not built here and a few of the original's files do not compile: their errors are counted and left aside. An error
# in a file of this version (its second line says so) is one the real build would stop at. The rules of the core
# are tested for good.
#
#   check.sh        from the top of the repository; TOKEN and GITHUB_* as the workflow gives them
set -u
. ios/build/common.sh
source=$PWD/ios/source
app=$source/Andarium
core=$app/AndariumCore
python3 ios/build/prepare.py || exit 1
# The packages are for macOS 27, where this Mac has 26.
sed -i '' 's/\.macOS("27\.0")/.macOS("26.0")/' "$core/Package.swift" "$source/GuestHost/Core/Package.swift"
code=0

echo "::group::the core for the iPhone"
products=$PWD/out/core/Build/Products/Debug-iphoneos
(cd "$core" && xcodebuild -scheme AndariumCore -destination 'generic/platform=iOS' -derivedDataPath "$OLDPWD/out/core" \
	CODE_SIGNING_ALLOWED=NO build) >core-ios.log 2>&1 || { tail -40 core-ios.log; code=1; }
echo "::endgroup::"

typecheck() {   # name, Swift's version, options, folders
	name=$1 version=$2 options=$3; shift 3
	echo "::group::$name"
	find "$@" -name '*.swift' >"$name.list"
	xcrun --sdk iphoneos swiftc -typecheck -wmo -parse-as-library -module-name "$name" -target arm64-apple-ios26.0 \
		-sdk "$(xcrun --sdk iphoneos --show-sdk-path)" -swift-version "$version" -default-isolation MainActor $options \
		-enable-upcoming-feature DisableOutwardActorInference -enable-upcoming-feature GlobalActorIsolatedTypesUsability \
		-enable-upcoming-feature InferIsolatedConformances -enable-upcoming-feature InferSendableFromCaptures \
		-enable-upcoming-feature NonisolatedNonsendingByDefault -I "$products" @"$name.list" >"$name.log" 2>&1
	grep -E '^/.*: error:' "$name.log" | sort -u >"$name.errors"
	: >"$name.ours"
	while IFS= read -r line; do
		head -5 "${line%%:*}" | grep -qE 'Added for|Modified for' && printf '%s\n' "${line#"$source"/}" >>"$name.ours"
	done <"$name.errors"
	echo "$name: $(wc -l <"$name.list") files, $(wc -l <"$name.errors") errors, $(wc -l <"$name.ours") in files of this version"
	cut -d: -f1 "$name.errors" | sort | uniq -c | sed "s#$source/##"
	mkdir -p results && { cat "$name.ours"; echo ...; sed "s#$source/##" "$name.errors" | head -80; } >"results/$name.txt"
	[ -s "$name.ours" ] && { head -9 "$name.ours" | sed 's/^/::error::/'; code=1; }
	grep -qE 'no such module|error: (unable|emit|fatal)' "$name.log" && { tail -5 "$name.log"; code=1; }
	echo "::endgroup::"
}
typecheck Andarium 5 "-enable-upcoming-feature MemberImportVisibility -import-objc-header $app/Config/Andarium-Bridging-Header.h" \
	"$app/Andarium/Live" "$app/Andarium/Shared" "$source/GuestHost/Sources" "$source/GuestHost/UI"
typecheck AndariumPreview 6 "-D ANDARIUM_PREVIEW" "$app/Andarium/Preview" "$app/Andarium/Shared" "$source/GuestHost/UI"

# One of the original's tests wants the testing library of Xcode 27.
rm -f "$core/Tests/AndariumCoreTests/SendFeedbackArchiveTests.swift"
echo "::group::rules of this version"
report rules.log swift test --package-path "$core" \
	--filter 'RefreshRate|StartPreset|StartFolder|DisplayChoices|OwnPreset|StartCaution|PerformanceMeasurement|PreparedCode|UpdateKeepsake|TranslatedLibraries' || code=1
echo "::endgroup::"
echo "::group::the rest of the core"
report core.log swift test --package-path "$core" --skip SendFeedbackFilesTests || code=1
echo "::endgroup::"
results check-results "ended with $code"
exit $code
