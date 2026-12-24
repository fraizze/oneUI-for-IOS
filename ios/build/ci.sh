#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Everything that needs Xcode 27, on one Mac of GitHub and in one go: these Macs are few, and a job that waits
# fifteen minutes for one is given up. The program comes first and is left in its branch before anything is tested.
#
#   ci.sh        from the top of the repository; TOKEN and GITHUB_* as the workflow gives them
set -u
report() { python3 ios/build/report.py "$@"; }

# Leaves a folder as the only content of a branch.
deposit() {     # branch, folder, message
	(cd "$2" && git init -q -b "$1" && git config user.name "github-actions[bot]" &&
		git config user.email "41898282+github-actions[bot]@users.noreply.github.com" && git add -A && git commit -q -m "$3" &&
		git -c "http.extraheader=AUTHORIZATION: basic $(printf 'x-access-token:%s' "$TOKEN" | base64)" \
			push -q --force "https://github.com/$GITHUB_REPOSITORY.git" "$1")
}

# What went wrong, or how many tests passed, in a branch of its own.
results() {
	mkdir -p results
	[ -f out/build.log ] && grep -E 'error:|warning: .*(Orbe|oneUI)|BUILD' out/build.log | sort -u | head -300 >results/build.txt
	for log in *.log; do
		[ -f "$log" ] && { grep -E "error:|failed|Test run with|Executed [0-9]+ test|Suite .* failed|Test .* recorded an issue" "$log" | head -200; echo ...; tail -40 "$log"; } >"results/$log.txt"
	done
	printf '%s\n' "Logs of ios/build/ci.sh for commit $GITHUB_SHA: $1" >results/README.md
	rm -rf results/.git
	deposit iphone-results results "Results of $GITHUB_SHA"
}

python3 ios/build/prepare.py || exit 1
report build-steps.log sh ios/build/build.sh out || { results "the program was not built"; exit 1; }
mkdir -p deposit && cp out/orbe-program.zip deposit/
(cd deposit && shasum -a 256 orbe-program.zip >orbe-program.zip.sha256 && printf '%s\n' \
	"Compiled from commit $GITHUB_SHA of this repository, whose sources and licence (GPL-2.0-or-later) go with it." \
	"It is one part of an app and cannot be installed by itself. Not Samsung software; no warranty." >README.md)
deposit program deposit "Program of $GITHUB_SHA" || exit 1
echo "::notice::The program is in the branch \"program\"."

code=0
core=ios/source/Andarium/AndariumCore
echo "::group::texts"; report texts.log python3 ios/source/Andarium/scripts/localization.py check || code=1; echo "::endgroup::"
echo "::group::rules of this version"
report rules.log swift test --package-path $core \
	--filter 'RefreshRate|StartPreset|StartFolder|DisplayChoices|OwnPreset|StartCaution|PerformanceMeasurement|PreparedCode|UpdateKeepsake' || code=1
echo "::endgroup::"
echo "::group::screens"
# The Display sheet and Home in the Simulator, in the preview app that has no engine.
device=$(xcrun simctl list devices available | grep -oE 'iPhone [0-9]+[^(]*' | head -1 | sed 's/ *$//')
report screens.log xcodebuild -project ios/source/Andarium/Andarium.xcodeproj -scheme AndariumPreview \
	-destination "platform=iOS Simulator,name=$device" -derivedDataPath out/derived -resultBundlePath screens.xcresult \
	-only-testing:AndariumPreviewUITests/DisplayUITests test || code=1
echo "::endgroup::"
echo "::group::the rest of the core"
report core.log swift test --package-path $core --skip SendFeedbackFilesTests || code=1
# It measures the memory in use, so nothing runs beside it.
report files.log swift test --package-path $core --filter SendFeedbackFilesTests || code=1
echo "::endgroup::"
results "ended with $code"
exit $code
