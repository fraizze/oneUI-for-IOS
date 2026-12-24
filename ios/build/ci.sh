#!/bin/sh
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Everything that needs Xcode 27, on one Mac of GitHub and in one go: these Macs are few, and a job that waits
# fifteen minutes for one is given up. The program comes first and is left in its branch before anything is tested.
#
#   ci.sh        from the top of the repository; TOKEN and GITHUB_* as the workflow gives them
set -u
. ios/build/common.sh

python3 ios/build/prepare.py || exit 1
code=0
core=ios/source/Andarium/AndariumCore

program() {
	report build-steps.log sh ios/build/build.sh out || { results iphone-results "the program was not built"; exit 1; }
	mkdir -p deposit && cp out/orbe-program.zip deposit/
	(cd deposit && shasum -a 256 orbe-program.zip >orbe-program.zip.sha256 && printf '%s\n' \
		"Compiled from commit $GITHUB_SHA of this repository, whose sources and licence (GPL-2.0-or-later) go with it." \
		"It is one part of an app and cannot be installed by itself. Not Samsung software; no warranty." >README.md)
	deposit program deposit "Program of $GITHUB_SHA" || exit 1
	echo "::notice::The program is in the branch \"program\"."
}

rules() {
	echo "::group::texts"; report texts.log python3 ios/source/Andarium/scripts/localization.py check || code=1; echo "::endgroup::"
	echo "::group::rules of this version"
	report rules.log swift test --package-path $core \
		--filter 'RefreshRate|StartPreset|StartFolder|DisplayChoices|OwnPreset|StartCaution|PerformanceMeasurement|PreparedCode|UpdateKeepsake' || code=1
	echo "::endgroup::"
}

# In the Simulator, in the preview app, which has no engine: Home, the Display sheet and the report, by touch.
screens() {
	device=$(python3 ios/build/simulator.py 2>simulator.log) || { cat simulator.log; code=1; return; }
	cat simulator.log; echo "::notice::Simulator: $(tail -1 simulator.log)"
	echo "::group::screens"
	[ $# -gt 0 ] || set -- OwnScreensUITests DisplayUITests
	for class in "$@"; do
		report "$class.log" xcodebuild -project ios/source/Andarium/Andarium.xcodeproj -scheme AndariumPreview \
			-destination "platform=iOS Simulator,id=$device" -derivedDataPath out/derived -resultBundlePath "$class.xcresult" \
			-only-testing:"AndariumPreviewUITests/$class" test || code=1
	done
	# The pictures the first of them took, in a branch of their own.
	xcrun xcresulttool export attachments --path OwnScreensUITests.xcresult --output-path shots &&
		python3 - <<'PY'
import json, pathlib, re, subprocess
shots = pathlib.Path("shots")
for test in json.loads((shots / "manifest.json").read_text()):
    for a in test["attachments"]:
        name = re.match(r"\d+-[a-z-]+", a.get("suggestedHumanReadableName", ""))
        file = shots / a["exportedFileName"]
        if name and file.exists():
            subprocess.run(["sips", "--resampleWidth", "590", str(file), "--out", str(shots / f"{name[0].rstrip('-')}.png")], check=True, capture_output=True)
        file.unlink(missing_ok=True)
PY
	echo "Screens of the preview app in the Simulator, for commit $GITHUB_SHA. The figures of the report are made up." >shots/README.md
	deposit iphone-screens shots "Screens of $GITHUB_SHA"
	echo "::endgroup::"
}

# The application's own tests in the Simulator, without Android: first those of what this version changed, then the
# others, then what failed on the original's sources as well (app-tests.py). Each part leaves its results at once.
app() {
	echo "::group::the application's own tests"
	git clone -q --depth 1 --branch andarium-1.3 "$KERNARIUM" out/original &&
		curl -fsSL --retry 3 -o out/official.ipa "$KERNARIUM/releases/download/andarium-1.3/Andarium-1.3-20.ipa" &&
		python3 ios/build/prepare.py --tests out/official.ipa && rm out/official.ipa || { code=1; return; }
	for stage in changed rest compare; do
		python3 ios/build/app-tests.py "$device" out/original results $stage || code=1
		results app-results "the application's own tests, $stage: ended with $code"
	done
	echo "::endgroup::"
}

rest() {
	echo "::group::the rest of the core"
	report core.log swift test --package-path $core --skip SendFeedbackFilesTests || code=1
	# It measures the memory in use, so nothing runs beside it.
	report files.log swift test --package-path $core --filter SendFeedbackFilesTests || code=1
	echo "::endgroup::"
}

# "[screens only]" or "[tests only]" in the message of a push: the program and its rules have not changed.
case "$(git log -1 --format=%B)" in
*"[screens only]"*) screens OwnScreensUITests ;;
*"[tests only]"*) screens OwnScreensUITests && app ;;
*) program && rules && screens && rest && app ;;
esac
results iphone-results "ended with $code"
exit $code
