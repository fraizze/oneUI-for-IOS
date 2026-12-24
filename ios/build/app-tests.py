#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Runs the application's own tests (AndariumTests) in the Simulator, without Android, and judges what fails.

    app-tests.py DEVICE ORIGINAL RESULTS changed|rest

DEVICE     the Simulator's device (simulator.py)
ORIGINAL   Kernarium's sources at the tag andarium-1.3
RESULTS    a folder for the report
changed    the tests of what this version changed; "rest" is every other one

"prepare.py --tests" comes first: the engine is an empty stand-in and the system disk an empty file, so a test that
needs the engine cannot pass. The suites in which something fails are therefore run on the original's sources as
well, with the same stand-ins: what fails there too is not this version's doing. A Mac of GitHub is slow and some
tests have deadlines, so what fails here alone is run a second time. Ends with 1 if something fails here alone twice.
"""
from __future__ import annotations

import json
import os
import pathlib
import re
import shutil
import signal
import subprocess
import sys
import time

OURS = pathlib.Path("ios/source")
OUT = pathlib.Path("out")
TESTS = "Andarium/AndariumTests"
# This version changed the application's model, its start and its screens. These files test them.
CHANGED = """
    AcknowledgementsTests BackupRowTests DisplaySheetTests FoldSessionHostingTests HighRefreshTests HomeMenuTests
    HomePerformanceTests HomePlainInfoTests LaunchEnvironmentTests LiveTests LocalizationTests PerformanceReportsTests
    PreferenceKeeperTests PresetSectionTests ResolutionModelTests SettingsOrderTests SnapshotRuntimeTests
    StartHandoverTests TranslatedLibrariesStartTests UpdateFlowTests WhatsNewSheetTests WhatsNewTests
""".split()
# As Andarium's guide has it (docs/testing.md): placeholders, which build the parts that need an address.
SETTINGS = ["FEEDBACK_ADDRESS=feedback@example.com", "FOLLOW_X_HANDLE=example_handle", "UPDATE_SOURCE_HOST=example.com",
            "UPDATE_SOURCE_PATH=/source.json"]
PASSED, FAILED = "Passed", "Failed"


def suites(tree: pathlib.Path, files=None) -> set[str]:
    """The suites of a source tree, or of a few of its files: each type at the left edge that has a test in it."""
    opens = re.compile(r"(?:@\w+(?:\(.*?\))?\s+)*(?:(?:private|fileprivate|final|nonisolated|public)\s+)*"
                       r"(?:struct|class|enum|actor|extension)\s+(\w+)")
    found = set()
    for file in sorted((tree / TESTS).glob("*.swift")):
        if files is not None and file.stem not in files:
            continue
        owner = None
        for line in file.read_text(encoding="utf-8").splitlines():
            if at := opens.match(line):
                owner = at[1]
            elif owner and re.match(r"\s+@Test\b", line):
                found.add(owner)
    return found


def limited(command: list[str], log: str, minutes: float) -> int | None:
    """Runs a command for so many minutes at most and keeps what it says. None: it was stopped."""
    began, code = time.monotonic(), None
    with open(log, "w", encoding="utf-8") as out:
        process = subprocess.Popen(
            command, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            code = process.wait(timeout=minutes * 60)
        except subprocess.TimeoutExpired:
            # Told to stop the first way, xcodebuild still writes the results it has.
            for sign, patience in ((signal.SIGINT, 180), (signal.SIGTERM, 30), (signal.SIGKILL, 30)):
                try:
                    os.killpg(process.pid, sign)
                    process.wait(timeout=patience)
                    break
                except subprocess.TimeoutExpired:
                    continue
                except ProcessLookupError:
                    break
    print(f"{log}: {'stopped' if code is None else f'ended with {code}'} after {(time.monotonic() - began) / 60:.1f} min",
          flush=True)
    return code


def xcodebuild(action: str, tree: pathlib.Path, *more: str) -> list[str]:
    return ["xcodebuild", action, "-project", str(tree / "Andarium/Andarium.xcodeproj"), "-scheme", "Andarium",
            "-destination", f"platform=iOS Simulator,id={DEVICE}", "-derivedDataPath", str(OUT / f"derived-{label(tree)}"),
            *more]


def label(tree: pathlib.Path) -> str:
    return "ours" if tree == OURS else "original"


def build(tree: pathlib.Path):
    done = OUT / f"tests-built-{label(tree)}"
    if done.exists():
        return
    if tree != OURS and not (tree / ".build").exists():
        (tree / ".build").mkdir()
        for part in ("kernarium-xcframeworks", "andarium-system"):      # -c: the empty disk stays empty
            subprocess.run(["cp", "-Rc", str(OURS / ".build" / part), str(tree / ".build" / part)], check=True)
    log = f"app-build-{label(tree)}.log"
    if limited(xcodebuild("build-for-testing", tree, "-only-testing:AndariumTests", *SETTINGS), log, 60) != 0:
        lines = pathlib.Path(log).read_text(encoding="utf-8", errors="replace").splitlines()
        for line in list(dict.fromkeys(l for l in lines if "error:" in l))[:40]:
            print("::error::" + line.replace("%", "%25"))
        print("\n".join(lines[-30:]))
        raise SystemExit(f"the tests were not built: {log}")
    done.touch()


def read(bundle: pathlib.Path) -> dict[str, dict]:
    """Every test of a result bundle, "Suite/test()", with its result and what it says of a failure."""
    asked = subprocess.run(
        ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", str(bundle), "--compact"],
        capture_output=True, text=True)
    if asked.returncode:
        print(f"{bundle}: {asked.stderr.strip()[-600:]}")
        return {}
    found = {}

    def said(node: dict) -> list[str]:
        return [text for child in node.get("children", []) for text in
                ([child.get("name", "")] if child.get("nodeType") == "Failure Message" else said(child))]

    def walk(node: dict, path: tuple[str, ...]):
        if node.get("nodeType") == "Test Case":
            found[node.get("nodeIdentifier") or "/".join((*path, node["name"]))] = {
                "result": node.get("result", "unknown"), "said": said(node), "duration": node.get("duration", "")}
            return
        inside = (*path, node["name"]) if node.get("nodeType") == "Test Suite" else path
        for child in node.get("children", []):
            walk(child, inside)

    for node in json.loads(asked.stdout).get("testNodes", []):
        walk(node, ())
    return found


def suite(test: str) -> str:
    return test.split("/")[0]


def run(tree: pathlib.Path, name: str, wanted: set[str], minutes: float) -> dict[str, dict]:
    """Runs suites and returns what became of each test. A test that takes the application down takes the ones after
    it too, so the suites nothing is known of are asked for again."""
    build(tree)
    found, left, end = {}, wanted, time.monotonic() + minutes * 60
    for turn in range(1, 5):
        subprocess.run(["xcrun", "simctl", "bootstatus", DEVICE, "-b"], check=True, stdout=subprocess.DEVNULL)
        # The suites read a screen as VoiceOver does, which the Simulator allows only once it is asked to.
        subprocess.run(["xcrun", "simctl", "spawn", DEVICE, "defaults", "write", "com.apple.Accessibility",
                        "ApplicationAccessibilityEnabled", "-bool", "true"], check=True)
        this = f"{name}-{turn}"
        bundle = OUT / f"{this}.xcresult"
        shutil.rmtree(bundle, ignore_errors=True)
        code = limited(
            xcodebuild("test-without-building", tree, "-parallel-testing-enabled", "NO", "-resultBundlePath", str(bundle),
                       *(f"-only-testing:AndariumTests/{s}" for s in sorted(left))),
            f"app-{this}.log", max(5.0, (end - time.monotonic()) / 60))
        new = {t: r for t, r in read(bundle).items() if t not in found} if bundle.exists() else {}
        found |= new
        left = left - {suite(t) for t in found}
        if not left or not new or code is None or time.monotonic() > end:
            break
    if left:
        print(f"{name}: nothing is known of {', '.join(sorted(left))}")
    return found


def main() -> int:
    every, changed = suites(OURS), suites(OURS, CHANGED)
    here = run(OURS, STAGE, changed if STAGE == "changed" else every - changed, 45 if STAGE == "changed" else 60)
    if not here:
        raise SystemExit("no test ran")
    failed = {t for t, r in here.items() if r["result"] == FAILED}
    original, again, alone = {}, {}, set()
    if failed:
        original = run(ORIGINAL, f"{STAGE}-original", {suite(t) for t in failed} & suites(ORIGINAL), 30)
        alone = {t for t in failed if original.get(t, {}).get("result") != FAILED}
    if alone:
        again = run(OURS, f"{STAGE}-again", {suite(t) for t in alone}, 25)
        alone = {t for t in alone if again.get(t, {}).get("result") != PASSED}

    count = {}
    for r in here.values():
        count[r["result"]] = count.get(r["result"], 0) + 1
    too = {t for t in failed if original.get(t, {}).get("result") == FAILED}
    summary = (f"{STAGE}: {len(here)} tests, " + ", ".join(f"{n} {r.lower()}" for r, n in sorted(count.items()))
               + f". Of the failures, {len(too)} fail in the original too, {len(failed - too - alone)} passed when run "
               f"again and {len(alone)} fail here alone.")
    print("::notice::" + summary)
    lines = [f"# The application's own tests in the Simulator: {STAGE}", "", summary, ""]
    if failed:
        lines += ["| Test | In the original | Again | What it says |", "|---|---|---|---|"]
    for test in sorted(failed, key=lambda t: (t not in alone, t in too, t)):
        what = " / ".join(here[test]["said"])[:700].replace("|", "\\|").replace("\n", " ")
        lines.append(f"| {test} | {original.get(test, {}).get('result', 'not there')} | "
                     f"{again.get(test, {}).get('result', '')} | {what} |")
        if test in alone:
            print("::error::" + f"{test}: {what}".replace("%", "%25"))
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"app-{STAGE}.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    (RESULTS / f"app-{STAGE}.json").write_text(
        json.dumps({"here": here, "original": original, "again": again}, indent=1, sort_keys=True), encoding="utf-8")
    return 1 if alone else 0


if __name__ == "__main__":
    if len(sys.argv) != 5 or sys.argv[4] not in ("changed", "rest"):
        raise SystemExit(__doc__)
    DEVICE, ORIGINAL, RESULTS, STAGE = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3]), sys.argv[4]
    sys.exit(main())
