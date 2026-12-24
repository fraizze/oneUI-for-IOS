#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Runs the application's own tests (AndariumTests) in the Simulator, without Android, and judges what fails.

    app-tests.py DEVICE ORIGINAL RESULTS changed|rest|compare

DEVICE     the Simulator's device (simulator.py)
ORIGINAL   Kernarium's sources at the tag andarium-1.3
RESULTS    a folder for the reports
changed    runs the tests of what this version changed; "rest" runs every other one
compare    judges what failed in both; ends with 1 if something fails in this version alone

"prepare.py --tests" comes first: the engine is a stand-in that starts nothing (engine-stand-in.c) and the system disk
an empty file, so a test that needs what the real ones do cannot pass. What fails is therefore run on the original's
sources as well, with the same stand-ins: what fails there too is not this version's doing. A Mac of GitHub is slow and
some tests have deadlines, so what fails here alone is run a second time.

A test may also wait for something this Mac never gives. When nothing is said for four minutes while the application
does nothing, what its threads wait for is kept, and the others go on without that test.
"""
from __future__ import annotations

import gzip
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
    StartHandoverTests StartRequestTests TranslatedLibrariesStartTests UpdateFlowTests WhatsNewSheetTests WhatsNewTests
""".split()
# These need iOS's own voices. This version has not touched what they test.
VOICES = {"SpeechBridgeTests", "SpeechHostComponentsTests"}
# As Andarium's guide has it (docs/testing.md): placeholders, which build the parts that need an address.
SETTINGS = ["FEEDBACK_ADDRESS=feedback@example.com", "FOLLOW_X_HANDLE=example_handle", "UPDATE_SOURCE_HOST=example.com",
            "UPDATE_SOURCE_PATH=/source.json"]
PASSED, FAILED, BLOCKED = "Passed", "Failed", "Blocked"
ENDED, LATE, SILENT = "ended", "out of time", "silent"      # how a command came to its end
SILENCE = 240       # seconds


def declared(tree: pathlib.Path, files=None) -> dict[str, set[str]]:
    """The suites of a source tree, or of a few of its files, with the names of their tests: each type at the left edge
    that has a test in it."""
    opens = re.compile(r"(?:@\w+(?:\(.*?\))?\s+)*(?:(?:private|fileprivate|final|nonisolated|public)\s+)*"
                       r"(?:struct|class|enum|actor|extension)\s+(\w+)")
    found = {}
    for file in sorted((tree / TESTS).glob("*.swift")):
        if files is not None and file.stem not in files:
            continue
        owner, test = None, False
        for line in file.read_text(encoding="utf-8").splitlines():
            if at := opens.match(line):
                owner = at[1]
            elif owner and re.match(r"\s+@Test\b", line):
                test = True
            if test and (at := re.search(r"\bfunc\s+`?(\w+)", line)):
                found.setdefault(owner, set()).add(at[1])
                test = False
    return found


def suite(test: str) -> str:
    return test.split("/")[0]


def name_of(test: str) -> str:
    return test.split("/")[-1].split("(")[0]


# ---- the Mac ----

def application() -> dict[str, float]:
    """The application's processes in the Simulator, with the seconds of processor each has used."""
    said = subprocess.run(["ps", "-axo", "pid=,time=,command="], capture_output=True, text=True).stdout
    found = {}
    for line in said.splitlines():
        number, spent, command = (line.split(None, 2) + ["", ""])[:3]
        if "/Andarium.app/Andarium" in command:
            parts = spent.replace(",", ".").replace("-", ":").split(":")
            found[number] = sum(float(p) * 60 ** i for i, p in enumerate(reversed(parts)))
    return found


def stacks(log: str):
    """Keeps what each thread of the application is doing, which names what a blocked test waits for."""
    for number in application():
        file = OUT / f"{pathlib.Path(log).stem}-{number}.txt"
        for sudo in ([], ["sudo", "-n"]):
            try:
                subprocess.run([*sudo, "sample", number, "2", "-mayDie", "-file", str(file)],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
                text = file.read_text(encoding="utf-8", errors="replace").split("Binary Images:")[0]
            except (OSError, subprocess.TimeoutExpired):
                continue
            RESULTS.mkdir(parents=True, exist_ok=True)
            (RESULTS / f"{pathlib.Path(log).stem}-blocked.txt").write_text(text[:400_000], encoding="utf-8")
            main = text[text.find("main-thread"):].splitlines()
            print("\n".join(line[:200] for line in main[:70]), flush=True)
            break


def limited(command: list[str], log: str, minutes: float, watched=False) -> tuple[str, int | None]:
    """Runs a command for so many minutes at most and keeps what it says. Returns how it ended, and its code."""
    began = quiet = time.monotonic()
    how, length, used = ENDED, 0, 0.0
    with open(log, "w", encoding="utf-8") as out:
        process = subprocess.Popen(
            command, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT, start_new_session=True)
        while process.poll() is None:
            now = time.monotonic()
            if now - began > minutes * 60:
                how = LATE
            elif watched and os.path.getsize(log) != length:
                length, quiet, used = os.path.getsize(log), now, sum(application().values())
            elif watched and now - quiet > SILENCE:
                # A slow test uses the processor; and before the first of them Xcode may take its time.
                running = application()
                if now - quiet > 4 * SILENCE or running and sum(running.values()) - used < SILENCE / 10:
                    how = SILENT
                    stacks(log)
            if how != ENDED:
                break
            time.sleep(min(2, SILENCE / 10))
        # Told to stop the first way, xcodebuild still writes the results it has.
        for sign, patience in ((signal.SIGINT, 180), (signal.SIGTERM, 30), (signal.SIGKILL, 30)):
            if process.poll() is not None:
                break
            try:
                os.killpg(process.pid, sign)
                process.wait(timeout=patience)
            except (ProcessLookupError, subprocess.TimeoutExpired):
                continue
    print(f"{log}: {how}, {process.returncode}, after {(time.monotonic() - began) / 60:.1f} min", flush=True)
    return how, process.returncode


def ready():
    """The Simulator is on. The suites read a screen as VoiceOver does, which it allows only once it is asked to."""
    subprocess.run(["xcrun", "simctl", "bootstatus", DEVICE, "-b"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["xcrun", "simctl", "spawn", DEVICE, "defaults", "write", "com.apple.Accessibility",
                    "ApplicationAccessibilityEnabled", "-bool", "true"], check=True)


def voices() -> bool:
    """Whether iOS gives its voices in this Simulator (voices.swift)."""
    answer = OUT / "voices.txt"
    if not answer.exists():
        ready()
        built = subprocess.run(["xcrun", "--sdk", "iphonesimulator", "swiftc", "-target", "arm64-apple-ios26.0-simulator",
                                "-o", str(OUT / "voices"), "ios/build/voices.swift"])
        how = built.returncode == 0 and limited(
            ["xcrun", "simctl", "spawn", DEVICE, str((OUT / "voices").resolve())], "voices.log", 2)
        answer.write_text("yes" if how == (ENDED, 0) else "no")
        print(f"iOS gives its voices: {answer.read_text()}")
        if pathlib.Path("voices.log").exists():
            print(pathlib.Path("voices.log").read_text(encoding="utf-8", errors="replace"), flush=True)
    return answer.read_text() == "yes"


# ---- Xcode ----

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
    while limited(xcodebuild("build-for-testing", tree, "-only-testing:AndariumTests", *SETTINGS), log, 60) != (ENDED, 0):
        lines = pathlib.Path(log).read_text(encoding="utf-8", errors="replace").splitlines()
        errors = list(dict.fromkeys(l for l in lines if "error:" in l))
        for line in errors[:40]:
            print("::error::" + line.replace("%", "%25"))
        # A test this version adds is left out where it does not compile: it is not to take the others with it.
        wrong = {name for l in errors for name in re.findall(r"/AndariumTests/(\w+\.swift):\d+", l)}
        added = {name for name in wrong if not (ORIGINAL / TESTS / name).exists() and (tree / TESTS / name).exists()}
        if not added:
            print("\n".join(lines[-30:]))
            raise SystemExit(f"the tests were not built: {log}")
        for name in added:
            (tree / TESTS / name).unlink()
        print(f"left out, because it does not compile: {', '.join(sorted(added))}", flush=True)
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


def run(tree: pathlib.Path, title: str, wanted: set[str], minutes: float) -> dict[str, dict]:
    """Runs suites, or tests by their names, and returns what became of each test. One that blocks the application or
    takes it down takes the tests after it too, so what nothing is known of yet is asked for again without it."""
    if not wanted:
        return {}
    build(tree)
    names = declared(tree)
    found, left, end = {}, set(wanted), time.monotonic() + minutes * 60
    for turn in range(1, 30):
        if not left or end - time.monotonic() < SILENCE / 4:
            break
        ready()
        this = f"{title}-{turn}"
        bundle = OUT / f"{this}.xcresult"
        shutil.rmtree(bundle, ignore_errors=True)
        how, _ = limited(
            xcodebuild("test-without-building", tree, "-parallel-testing-enabled", "NO", "-resultBundlePath", str(bundle),
                       *(f"-only-testing:AndariumTests/{each}" for each in sorted(left)),
                       *(f"-skip-testing:AndariumTests/{t}" for t in sorted(found) if suite(t) in left)),
            f"app-{this}.log", (end - time.monotonic()) / 60, watched=True)
        RESULTS.mkdir(parents=True, exist_ok=True)
        with open(f"app-{this}.log", "rb") as log, gzip.open(RESULTS / f"app-{this}.log.gz", "wb") as packed:
            shutil.copyfileobj(log, packed)
        all_of_it = read(bundle) if bundle.exists() else {}
        fell = any(re.search(r"crash|unexpected|terminated|lost connection", text, re.I)
                   for r in all_of_it.values() if r["result"] == FAILED for text in r["said"])
        new = {t: r for t, r in all_of_it.items() if t not in found}
        for test in [t for t, r in new.items() if any("Testing was cancel" in text for text in r["said"])]:
            if how == SILENT:
                new[test]["result"] = BLOCKED
            else:
                del new[test]           # the time was up in the middle of it
        found |= new
        for each in list(left):
            seen = {name_of(t) for t in found if suite(t) == each}
            if each in found or "/" not in each and (
                    names.get(each, set()) <= seen or seen and how == ENDED and not fell):
                left.discard(each)
        if new or not left:
            continue
        if how == SILENT or fell:           # one that is not left out as it was asked to be: its suite goes
            left -= {suite(t) for t, r in found.items() if r["result"] == BLOCKED} & left or {min(left)}
        elif any("/" in each for each in left):         # not found by its name: the whole suite
            left = {suite(each) for each in left}
        else:
            break
    if left:
        print(f"{title}: nothing more is known of {', '.join(sorted(left))}")
    return found


# ---- the reports ----

def counted(results: dict[str, dict]) -> str:
    count = {}
    for r in results.values():
        count[r["result"].lower()] = count.get(r["result"].lower(), 0) + 1
    return ", ".join(f"{n} {result}" for result, n in sorted(count.items(), key=lambda c: -c[1]))


def write(title: str, lines: list[str], data: dict):
    RESULTS.mkdir(parents=True, exist_ok=True)
    (RESULTS / f"app-{title}.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    (RESULTS / f"app-{title}.json").write_text(json.dumps(data, indent=1, sort_keys=True), encoding="utf-8")


def said(result: dict) -> str:
    return " / ".join(result["said"])[:700].replace("|", "\\|").replace("\n", " ")


def stage(title: str) -> int:
    every, changed = declared(OURS), set(declared(OURS, CHANGED))
    wanted, minutes = (changed, 45) if title == "changed" else (set(every) - changed, 90)
    out = set() if voices() else VOICES & wanted
    here = run(OURS, title, wanted - out, minutes)
    if not here:
        raise SystemExit("no test ran")
    known = {(suite(t), name_of(t)) for t in here}
    missing = sorted(f"{s}/{n}" for s in wanted - out for n in every[s] if (s, n) not in known)
    summary = f"{title}: {len(here)} tests of {sum(len(every[s]) for s in wanted)}: {counted(here)}."
    print("::notice::" + summary)
    lines = [f"# The application's own tests in the Simulator: {title}", "", summary, ""]
    if out:
        lines += [f"Left out, because iOS does not give its voices on this Mac: {', '.join(sorted(out))} "
                  f"({sum(len(every[s]) for s in out)} tests).", ""]
    if missing:
        lines += [f"No result for {len(missing)}: {', '.join(missing[:200])}.", ""]
    for test in sorted(t for t, r in here.items() if r["result"] in (FAILED, BLOCKED)):
        lines.append(f"- {test}: {here[test]['result'].lower()}. {said(here[test])}")
    write(title, lines, {"here": here, "missing": missing, "left out": sorted(out)})
    return 0


def compare() -> int:
    here, bad = {}, (FAILED, BLOCKED)
    for title in ("changed", "rest"):
        if (file := RESULTS / f"app-{title}.json").exists():
            here |= json.loads(file.read_text(encoding="utf-8"))["here"]
    if not here:
        raise SystemExit("nothing to compare")
    there = declared(ORIGINAL)

    def both_ways(tree: pathlib.Path, title: str, tests: set[str], minutes: float) -> dict[str, dict]:
        """Those that were blocked come last: each may take its four minutes."""
        waits = {t for t in tests if here[t]["result"] == BLOCKED}
        return run(tree, title, tests - waits, minutes) | run(tree, f"{title}-blocked", waits, minutes)

    failed = {t for t, r in here.items() if r["result"] in bad}
    original = both_ways(ORIGINAL, "original", {t for t in failed if name_of(t) in there.get(suite(t), ())}, 30)
    too = {t for t in failed if original.get(t, {}).get("result") in bad}
    again = both_ways(OURS, "again", failed - too, 25)
    alone = {t for t in failed - too if again.get(t, {}).get("result") != PASSED}
    summary = (f"{len(here)} tests: {counted(here)}. Of what failed, {len(too)} fail in the original too, "
               f"{len(failed - too - alone)} passed when run again and {len(alone)} fail here alone.")
    print("::notice::" + summary)
    lines = ["# The application's own tests in the Simulator, against the original's", "", summary, ""]
    if failed:
        lines += ["| Test | Here | In the original | Again | What it says |", "|---|---|---|---|---|"]
    for test in sorted(failed, key=lambda t: (t not in alone, t in too, t)):
        known = original.get(test, {}).get("result") or (
            "no result" if name_of(test) in there.get(suite(test), ()) else "not there")
        lines.append(f"| {test} | {here[test]['result']} | {known} | "
                     f"{again.get(test, {}).get('result', '')} | {said(here[test])} |")
        if test in alone:
            print("::error::" + f"{test}: {said(here[test])}".replace("%", "%25"))
    write("compared", lines, {"original": original, "again": again, "alone": sorted(alone)})
    return 1 if alone else 0


if __name__ == "__main__":
    if len(sys.argv) != 5 or sys.argv[4] not in ("changed", "rest", "compare"):
        raise SystemExit(__doc__)
    DEVICE, ORIGINAL, RESULTS = sys.argv[1], pathlib.Path(sys.argv[2]), pathlib.Path(sys.argv[3])
    sys.exit(compare() if sys.argv[4] == "compare" else stage(sys.argv[4]))
