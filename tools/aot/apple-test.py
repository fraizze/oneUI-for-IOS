#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Added for oneUI for iOS (2026-12-24); not part of Kernarium.
"""Runs the pre-translated code on a real Apple chip against the engine, with Kernarium's own test. On a Mac.

  apple-test.py KERNARIUM UNITS RESULTS [--minutes N] [--only-new]

KERNARIUM      its sources at the tag andarium-1.3 (this changes a few build files in that copy)
UNITS          the out/ folder of `units.sh ... test`
RESULTS        receives results.tsv (a line for each file), build.log and what a failed run said

The test (tests/unit/arm64/arm64_aot_differential_tests.cpp) starts functions of each file from random registers and
memory, once in the translated code and once in the engine that interprets every instruction, and wants the same
registers, memory and faults. It is the check Kernarium's authors run on their own list. What it cannot show is
Android running for hours: only an iPhone does.
"""
import argparse
import concurrent.futures
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time


def edit(path: pathlib.Path, *changes):
    text = path.read_text(encoding="utf-8")
    for old, new in changes:
        if new in text and old not in text:
            continue                                # already changed
        if text.count(old) != 1:
            raise SystemExit(f"{path}: {text.count(old)} times {old[:70]!r}")
        text = text.replace(old, new)
    path.write_text(text, encoding="utf-8")


def reduce_build(k: pathlib.Path, units: pathlib.Path):
    """The arm64 engine and this one test, without the parts that need other libraries built first."""
    # An x86 guest is built with every macOS unit test, and wants FEX and SoftFloat.
    edit(k / "CMakeLists.txt", (
        'if(UML_MAINLINE_KERNEL_SLICE STREQUAL "x86_64" OR (UML_TARGET_MACOS AND UML_BUILD_UNIT_TESTS))',
        'if(UML_MAINLINE_KERNEL_SLICE STREQUAL "x86_64")'))
    # The report's tables: 128 files, and this list has more.
    edit(k / "darwin/cpu/arm64/aot/aot_diagnostics.hpp", (
        "inline constexpr std::size_t library_slots = 128;", "inline constexpr std::size_t library_slots = 512;"))
    # Each file is run by itself here, several at a time. What the test does once for the whole set, it does with the
    # file it takes for its scenarios (libz.so).
    one = "(cfg.library < 0 || static_cast<std::size_t>(cfg.library) == scenario_index)"
    edit(k / "tests/unit/arm64/arm64_aot_differential_tests.cpp",
         ("\t\tif (!scenarios_done) {\n", f"\t\tif (!scenarios_done && {one}) {{\n"),
         ("\t\t    (cfg.library < 0 && !cfg.fixture_only && !cfg.words_only &&\n",
          f"\t\t    ({one} && !cfg.fixture_only && !cfg.words_only &&\n"),
         ("\tif (libraries.size() > 1 && cfg.library < 0 && !cfg.fixture_only) {\n",
          f"\tif (libraries.size() > 1 && {one} && !cfg.fixture_only) {{\n"),
         # A table of 16 KiB, which wants the largest file to fill half of it at most. Android's interface has 12546
         # pages; the app's own table has 1 MiB. Rounded up, as another scenario of the same test does it.
         ("\tconst std::size_t ring = aot_runtime::host_page_bytes;\n",
          "\tconst std::size_t ring = (2 * big_pages + aot_runtime::host_page_bytes - 1) & ~(aot_runtime::host_page_bytes - 1);\n"))
    tests = k / "tests/unit/CMakeLists.txt"
    text = tests.read_text(encoding="utf-8")
    head = text[:text.index("add_subdirectory(arm64)")]
    tests.write_text(head + "add_subdirectory(arm64)\n", encoding="utf-8")
    outer = k / "tests/CMakeLists.txt"
    text = outer.read_text(encoding="utf-8")
    for line in ("add_subdirectory(perf EXCLUDE_FROM_ALL)\n", "    add_subdirectory(support/vhost_user)\n", "    add_subdirectory(support/video)\n"):
        text = text.replace(line, "")
    outer.write_text(text, encoding="utf-8")
    # The build translates its libraries itself. They are translated already: this hands them over in its place.
    (k / "tools/aot/rewrite.py").write_text(f'''import pathlib, shutil, sys
source, out = pathlib.Path({str(units)!r}), pathlib.Path(sys.argv[sys.argv.index("--out") + 1])
out.mkdir(parents=True, exist_ok=True)
(out / "blob.bin").unlink(missing_ok=True)
(out / "blob.bin").hardlink_to(source / "blob.bin")
for name in ("manifest.json", "functions.txt", "steps.txt", "sites.txt", "i8mm_sites.txt", "i8mm_excluded.txt"):
    shutil.copyfile(source / name, out / name)
(out / "libraries.txt").write_text((source / "libraries.txt").read_text().replace("@FILES@", str(source / "files")))
(out / "licences.json").write_text("{{}}")
''', encoding="utf-8")
    system = subprocess.run(["sw_vers", "-productVersion"], capture_output=True, text=True, check=True).stdout.strip()
    major = int(system.split(".")[0])
    if major < 27:
        edit(k / "cmake/toolchains/Apple.cmake", ("set(_uml_apple_deployment_target 27.0)", f"set(_uml_apple_deployment_target {major}.0)"))
    print("macOS", system, flush=True)


def build(k: pathlib.Path, log) -> pathlib.Path:
    # Another test reads a compressed table with zlib; this one links nothing of it, so an empty library will do.
    prefix = k / ".build/stand-in"
    (prefix / "lib").mkdir(parents=True, exist_ok=True)
    (prefix / "include").mkdir(exist_ok=True)
    sdk = subprocess.run(["xcrun", "--sdk", "macosx", "--show-sdk-path"], capture_output=True, text=True, check=True).stdout.strip()
    for name in ("zlib.h", "zconf.h"):
        shutil.copyfile(pathlib.Path(sdk) / "usr/include" / name, prefix / "include" / name)
    subprocess.run("echo 'void orbe_empty(void){}' > e.c && xcrun clang -arch arm64 -c e.c -o e.o && ar r lib/libz.a e.o", shell=True, cwd=prefix, check=True,
                   stdout=log, stderr=log)
    if not shutil.which("ninja"):
        subprocess.run(["brew", "install", "ninja"], check=True, stdout=log, stderr=log)
    tree = k / ".build/presets/macos-unit"
    subprocess.run(["cmake", "--preset", "macos-unit", "-DUML_AOT_TEST_FIXTURES=ON", "-DUML_AOT_DIAGNOSTICS=ON", "-DUML_BUILD_TOOLING_TESTS=OFF",
                    f"-DUML_DEPENDENCY_PREFIX={prefix}"], cwd=k, check=True, stdout=log, stderr=log)
    subprocess.run(["cmake", "--build", str(tree), "--target", "uml_arm64_aot_differential_tests"], cwd=k, check=True, stdout=log, stderr=log)
    found = [p for p in tree.rglob("uml_arm64_aot_differential_tests") if p.is_file() and os.access(p, os.X_OK)]
    return found[0]


def run(program, index, name, functions, sample, seed, limit, results):
    began = time.time()
    # The test also wants each kind of refused start to come up, which takes some hundred starts: more of them in a small file.
    more = ["--starts", "120", "--interior", "120", "--site-cases", "12"] if functions < 60 else []
    try:
        done = subprocess.run([str(program), "--library", str(index), "--sample", str(sample), "--master", str(seed)] + more,
                              capture_output=True, text=True, errors="replace", timeout=limit)
        code, said = done.returncode, done.stderr + done.stdout
    except subprocess.TimeoutExpired as late:
        code, said = "too long", ((late.stderr or b"") + (late.stdout or b"")).decode(errors="replace")
    compared = sum(int(n) for n in re.findall(r"differential: \d+ cases, (\d+) compared", said))
    traced = sum(int(n) for n in re.findall(r"stepped trace: (\d+) of", said))
    if code != 0:
        (results / f"failed-{index:03d}-{seed}.txt").write_text(f"{name}\nexit {code}\n{said[-20000:]}")
    return index, name, code, compared, traced, round(time.time() - began, 1), said


def say(kind: str, text: str):
    """In a GitHub run, an annotation too: it can be read without an account."""
    print(text, flush=True)
    if os.environ.get("GITHUB_ACTIONS"):
        print(f"::{kind}::" + text.replace("%", "%25").replace("\r", "").replace("\n", "%0A"), flush=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("kernarium", type=pathlib.Path)
    parser.add_argument("units", type=pathlib.Path)
    parser.add_argument("results", type=pathlib.Path)
    parser.add_argument("--minutes", type=float, default=60, help="how long the runs may take in all")
    parser.add_argument("--only-new", action="store_true", help="leave out Kernarium's own files but the test's two")
    arguments = parser.parse_args()
    k, units, results = (p.resolve() for p in (arguments.kernarium, arguments.units, arguments.results))
    results.mkdir(parents=True, exist_ok=True)
    official = {line.split()[1] for line in (k / "tools/aot/libraries.txt").read_text().splitlines() if line.startswith("library")}
    files = [line.split("\t")[:2] for line in (units / "libraries.txt").read_text().splitlines()]
    new = [(int(i), n) for i, n in files if n not in official and "/framework/arm64/boot" not in n]
    old = [(int(i), n) for i, n in files if (int(i), n) not in new]
    functions = {}
    with open(units / "functions.txt") as table:
        for line in table:
            index = int(line.split(" ", 1)[0])
            functions[index] = functions.get(index, 0) + 1
    reduce_build(k, units)
    began = time.time()
    with open(results / "build.log", "w") as log:
        try:
            program = build(k, log)
        except subprocess.CalledProcessError as error:
            log.flush()
            lines = (results / "build.log").read_text(errors="replace").splitlines()
            wrong = [line for line in lines if re.search(r"error|Error|FAILED", line)] or lines[-25:]
            say("error", f"the test was not built: {error}\n" + "\n".join(wrong[:25])[:3500])
            return 1
    say("notice", f"built in {time.time() - began:.0f} s; {len(new)} new files, {len(old)} of Kernarium's")

    end = time.time() + arguments.minutes * 60
    lines, bad = [], []
    # First every new file as the test is meant to run; then, while there is time, Kernarium's and denser rounds.
    rounds = [(new, 400, 0x5EED)] + ([] if arguments.only_new else [(old, 100, 0x5EED)]) + [(new, 1200, 0xA16), (new, 4000, 0x15)]
    for number, (which, sample, seed) in enumerate(rounds):
        # The largest files first: the last ones to end are then short.
        order = sorted(which, key=lambda f: -next(units.glob(f"files/{f[0]:03d}-*")).stat().st_size)
        with concurrent.futures.ThreadPoolExecutor(os.cpu_count() or 3) as pool:
            jobs = []
            for index, name in order:
                jobs.append(pool.submit(lambda i=index, n=name: run(program, i, n, functions.get(i, 0), sample, seed, max(60, min(1800, end - time.time())), results)
                                        if time.time() < end else None))
            done = [j.result() for j in jobs]
        ended = [d for d in done if d]
        cut = [d for d in ended if d[2] == "too long" and time.time() >= end]
        ended = [d for d in ended if d not in cut]
        failed = [d for d in ended if d[2] != 0]
        for index, name, code, compared, traced, seconds, _ in ended:
            lines.append(f"{number}\t{sample}\t{index}\t{name}\t{code}\t{compared}\t{traced}\t{seconds}")
        (results / "results.tsv").write_text("round\tsample\tindex\tfile\texit\tcompared\ttraced\tseconds\n" + "\n".join(lines) + "\n")
        bad += failed
        say("notice", f"round {number} (sample {sample}): {len(ended)} of {len(which)} files run, {len(failed)} failed, "
                      f"{sum(d[3] for d in ended)} cases compared, {sum(d[4] for d in ended)} starts traced")
        for index, name, code, compared, _, _, said in failed[:12]:
            say("error", f"{name}: exit {code}, {compared} compared\n" + "\n".join(said.strip().splitlines()[-14:])[-1500:])
        if time.time() >= end:
            break
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
