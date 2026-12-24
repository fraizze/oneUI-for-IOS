#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Added for oneUI for iOS (2026-12-23); not part of Kernarium.
"""Build the engine's pre-translated code ("AOT blob") on a PC.

It drives Kernarium's own rewriter (tools/aot/rewrite.py, unchanged) and adds
two things: the units already made are kept, so that a second run only makes
what changed, and a compiled-Java file can be limited to the methods a profile
names, because a unit is about six times the size of the code it stands for.

  blob.py --upstream KERNARIUM --root SYSTEM [--mount /vendor=DIR ...]
          --list libraries.txt [--list extra.txt] --release-id ID
          --manifest-sha256 HEX --system-sha256 HEX --cache DIR --out DIR
          [--generated /aot-test/NAME=FILE ... --tables]

A line of a list is `library PATH`, `boot PATTERN` (Kernarium's own form) or
`methods PATH FILE`: only the methods FILE gives. A line of FILE is
`package NAME` (every class of that package, not of those inside it),
`class NAME` (the class and the ones nested in it) or a method's name as the
file's own symbol table spells it. The compiler's own relays, which have no
package (EntrypointCallThunk_568, art_jni_trampoline), are always taken: every
method calls them, and each one left out would send its callers to the engine.

--generated and --tables make what Kernarium's own test of the translation reads
(tests/unit/arm64/arm64_aot_differential_tests.cpp): its two test libraries among
the others, the tables of functions, sites and steps, and a copy of every file.
Never for an app.
"""
import argparse
import hashlib
import json
import multiprocessing
import os
import pathlib
import pickle
import resource
import shutil
import sys
import time
import types

sys.dont_write_bytecode = True


def load(upstream: pathlib.Path):
    sys.path.insert(0, str(upstream / "tools" / "aot"))
    import rewrite
    return rewrite


def tool_digest(upstream: pathlib.Path) -> str:
    digest = hashlib.sha256()
    for name in ("tools/aot/a64decode.py", "tools/aot/asm.py", "tools/aot/elf64.py", "tools/aot/rewrite.py",
                 "darwin/cpu/arm64/layout/assembly_offsets.h",
                 "tests/unit/arm64/a64_instruction_decode_partitions.tsv"):
        digest.update((upstream / name).read_bytes())
    return digest.hexdigest()


def named_functions(elf) -> dict:
    """The compiled methods of an OAT file: start -> (end, name)."""
    import struct
    debug = elf._debug_elf()
    _, table, size = debug.sections[".symtab"]
    _, strings, _ = debug.sections[".strtab"]
    out = {}
    for at in range(table, table + size - 23, 24):
        name, info, _, _, value, length = struct.unpack_from("<IBBHQQ", debug.data, at)
        if info & 15 == 2 and length:
            end = debug.data.index(b"\0", strings + name)
            out.setdefault(value, (value + length, debug.data[strings + name:end].decode("utf-8", "replace")))
    return out


def chooser(lines):
    """Whether a method's name is one the lines of a methods file give."""
    packages, classes, names = set(), set(), set()
    for line in lines:
        kind, _, value = line.partition(" ")
        {"package": packages, "class": classes}.get(kind, names).add(value if kind in ("package", "class") else line)

    def chosen(name: str) -> bool:
        if name in names or "." not in name:
            return True
        outer = name.rpartition(".")[0].split("$", 1)[0]
        return bool(outer) and (outer in classes or outer.rpartition(".")[0] in packages)

    return chosen


def tables(rewrite, units: list, out: pathlib.Path):
    """The files rewrite.py's main() writes for the test, with the libraries copied beside them."""
    files = out / "files"
    shutil.rmtree(files, ignore_errors=True)
    files.mkdir(parents=True)
    names = ("libraries", "sites", "steps", "i8mm_sites", "i8mm_excluded", "functions")
    sink = {name: open(out / f"{name}.txt", "w", encoding="utf-8", newline="\n") for name in names}
    for unit in units:
        index = unit["index"]
        copy = files / f"{index:03d}-{pathlib.PurePosixPath(unit['path']).name}"
        shutil.copyfile(unit["host_path"], copy)
        # The test names a file by its whole path: "@FILES@" becomes the folder on the machine that runs it.
        sink["libraries"].write(f"{index}\t{unit['path']}\t@FILES@/{copy.name}\n")
        for kind in sorted(unit["sites"]):
            offsets = unit["sites"][kind]
            count = min(len(offsets), rewrite.SITE_SAMPLES)
            for pick in range(count):
                sink["sites"].write(f"{index} {offsets[pick * len(offsets) // count]:x} {kind}\n")
        for offset, cause in sorted(unit["step_list"]):
            sink["steps"].write(f"{index} {offset:x} {cause}\n")
        for source, code in unit["i8mm"]["native"]:
            sink["i8mm_sites"].write(f"{index} {source:x} {code:x}\n")
        for start, stop in unit["i8mm_excluded"]:
            sink["i8mm_excluded"].write(f"{index} {start:x} {stop:x}\n")
        for start, stop in unit["functions"]:
            sink["functions"].write(f"{index} {start:#x} {stop:#x}\n")
    for file in sink.values():
        file.close()


def make(job):
    upstream, index, guest, host, methods, target, dispatched = job
    started = time.time()
    rewrite = load(pathlib.Path(upstream))
    if methods is not None:
        plain = rewrite.elf64
        chosen = chooser(methods)

        class Limited(plain.Elf):
            def functions(self):
                names = named_functions(self)
                keep = {start for start, (_, name) in names.items() if chosen(name)}
                return [f for f in super().functions() if f.start in keep]

        rewrite.elf64 = types.SimpleNamespace(**{**vars(plain), "Elf": Limited})
    unit = rewrite.build_unit((index, guest, host, False, False, False, dispatched))
    unit["host_path"] = host
    temporary = target + ".tmp%d" % os.getpid()
    with open(temporary, "wb") as sink:
        pickle.dump(unit, sink, protocol=5)
    os.replace(temporary, target)
    peak = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss >> 10
    return guest, round(time.time() - started, 1), peak, len(unit.get("unit", b""))


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--upstream", type=pathlib.Path, required=True)
    parser.add_argument("--root", type=pathlib.Path, required=True)
    parser.add_argument("--mount", action="append", default=[])
    parser.add_argument("--list", action="append", type=pathlib.Path, required=True)
    parser.add_argument("--release-id", required=True)
    parser.add_argument("--manifest-sha256", required=True)
    parser.add_argument("--system-sha256", required=True)
    parser.add_argument("--cache", type=pathlib.Path, required=True)
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument("--jobs", type=int, default=6)
    parser.add_argument("--units-only", action="store_true", help="make the units and stop")
    parser.add_argument("--generated", action="append", default=[], metavar="NAME=FILE", help="a test library")
    parser.add_argument("--tables", action="store_true", help="also write what the test reads")
    arguments = parser.parse_args()
    rewrite = load(arguments.upstream)
    digest = tool_digest(arguments.upstream)
    mounts = {}
    for item in arguments.mount:
        guest, _, directory = item.partition("=")
        mounts[guest.rstrip("/")] = pathlib.Path(directory)
    plain, patterns, limited = [], [], {}
    order = []
    for listing in arguments.list:
        for line in listing.read_text().splitlines():
            words = line.split("#")[0].split()
            if not words:
                continue
            if words[0] == "library":
                plain.append(words[1])
            elif words[0] == "boot":
                patterns.append(words[1])
            elif words[0] == "methods":
                limited[words[1]] = [m for m in (listing.parent / words[2]).read_text().splitlines()
                                     if m and not m.startswith("#")]
            else:
                raise SystemExit(f"{listing}: {line}")
    # Kernarium's order: the libraries, then the files the pattern names; what is added comes after them.
    first = arguments.list[0].read_text()
    official = [p for p in plain if f"library {p}" in first]
    added = [p for p in plain if p not in official] + list(limited)
    names, skipped = rewrite.expand_libraries(arguments.root, mounts, official + patterns + added)
    arguments.cache.mkdir(parents=True, exist_ok=True)
    jobs, files = [], []
    for index, guest in enumerate(names):
        host = rewrite.resolve_library(arguments.root, mounts, guest)
        methods = next((m for p, m in limited.items() if rewrite.follow_in_image(arguments.root, mounts, p) == guest), None)
        key = hashlib.sha256("\n".join([digest, guest, hashlib.sha256(host.read_bytes()).hexdigest(),
                                        "*" if methods is None else "\n".join(["relays"] + sorted(methods))]).encode()).hexdigest()
        target = arguments.cache / (key + ".unit")
        files.append((index, guest, target, str(host)))
        if not target.exists():
            jobs.append((host.stat().st_size, (str(arguments.upstream), index, guest, str(host), methods, str(target), False)))
    for item in arguments.generated:
        guest, _, host = item.partition("=")
        # The first of Kernarium's test libraries is the one that also tests its I8MM paths.
        dispatched = guest.endswith("/libaotfixture.so")
        key = hashlib.sha256("\n".join([digest, guest, hashlib.sha256(pathlib.Path(host).read_bytes()).hexdigest(),
                                        "test"]).encode()).hexdigest()
        target = arguments.cache / (key + ".unit")
        files.append((len(files), guest, target, host))
        if not target.exists():
            jobs.append((0, (str(arguments.upstream), len(files) - 1, guest, host, None, str(target), dispatched)))
    jobs.sort(key=lambda job: -job[0])
    print(f"{len(names)} files, {len(jobs)} to translate, {len(skipped)} without code", flush=True)
    if jobs:
        with multiprocessing.get_context("spawn").Pool(arguments.jobs, maxtasksperchild=1) as pool:
            for guest, seconds, peak, size in pool.imap_unordered(make, [job for _, job in jobs], chunksize=1):
                print(f"  {seconds:7.1f} s {peak:6d} MB  {size / 1e6:7.2f} MB  {guest}", flush=True)
    if arguments.units_only:
        return 0
    units = []
    for index, guest, target, host in files:
        with open(target, "rb") as source:
            unit = pickle.load(source)
        unit["index"], unit["path"], unit["host_path"] = index, guest, host
        units.append(unit)
    units, refused = rewrite.split_refused(units)
    for unit in refused:
        print("left to the engine:", unit["path"], unit["refused"])
    # A library's record holds 95 bytes of its name. The name is for people: the engine knows a library by the content
    # of its pages. The manifest keeps the whole one.
    whole = {}
    for unit in units:
        path = unit["path"]
        if len(path.encode()) > 95:
            name = path.rpartition("/")[2]
            unit["path"] = path[:95 - len(name) - 4] + ".../" + name
            whole[unit["path"]] = path
    layout = rewrite.read_layout(rewrite.LAYOUT_HEADER)
    blob, manifest = rewrite.build_blob(
        units, layout, arguments.release_id, False,
        [{"path": unit["path"], "reason": unit["refused"]} for unit in refused],
        manifest_sha256=arguments.manifest_sha256, system_sha256=arguments.system_sha256)
    manifest["skipped"] = skipped
    for library in manifest["libraries"]:
        library["path"] = whole.get(library["path"], library["path"])
    arguments.out.mkdir(parents=True, exist_ok=True)
    (arguments.out / "blob.bin").write_bytes(blob)
    (arguments.out / "manifest.json").write_text(json.dumps(manifest, indent=1, sort_keys=True) + "\n")
    if arguments.tables:
        for unit in units:
            unit["path"] = whole.get(unit["path"], unit["path"])
        tables(rewrite, units, arguments.out)
    print("blob", len(blob), hashlib.sha256(blob).hexdigest(), "units", len(units))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
