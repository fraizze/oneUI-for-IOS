#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Builds this version's pre-translated code from the official app, on Linux, as root.
#
#   units.sh OFFICIAL.ipa KERNARIUM WORK_DIR [test]
#
# KERNARIUM      a copy of Kernarium's sources at the tag andarium-1.3: its rewriter does the work, unchanged
# WORK_DIR       receives original/ (the unpacked Android), apex/, cache/ (what is already translated) and out/
# test           out/ also gets Kernarium's two test libraries and the tables its test reads
#
# RELEASE_ID and MANIFEST_SHA256 name the Android release the code is for; without them, the official one.
# Memory: 4.6 GB for the largest file. Time: about ten minutes on four processors.
set -euo pipefail
IPA=$1; K=$(realpath "$2"); W=$3; HERE=$(cd "$(dirname "$0")" && pwd); P=$HERE/../../android
export FSCK=${FSCK:-/opt/erofs/bin/fsck.erofs}
mkdir -p "$W"; W=$(realpath "$W"); O=$W/original/orig
[ -d "$O" ] || bash "$HERE/../unpack-image.sh" "$IPA" "$W/original"

# Every module package the two lists name, by the name inside it: a file's own name can carry a suffix.
python3 -I - "$K/tools/aot/libraries.txt" "$HERE/extra-libraries.txt" "$O" "$W/apex" <<'PY'
import io, os, pathlib, subprocess, sys, zipfile
lists, tree, out = sys.argv[1:3], pathlib.Path(sys.argv[3]), pathlib.Path(sys.argv[4])
wanted = {l.split()[1].split("/")[2] for f in lists for l in open(f) if len(l.split()) > 1 and l.split()[1].startswith("/apex/")}
def package(path):
    z = zipfile.ZipFile(path)
    if "original_apex" in z.namelist():         # a compressed one holds the real one
        z = zipfile.ZipFile(io.BytesIO(z.read("original_apex")))
    m = z.read("apex_manifest.pb")
    return m[2:2 + m[1]].decode(), z            # field 1: the name
found = {}
for d in ("system/system/apex", "vendor/apex", "system_ext/apex", "product/apex"):
    for f in sorted((tree / d).glob("*.*apex")) if (tree / d).is_dir() else []:
        name, z = package(f)
        # Two composers are there; the start options choose this one (androidboot.vendor.apex...=...drm_hwcomposer).
        if name in wanted and (name not in found or "drm_hwcomposer" in f.name):
            found[name] = z
missing = wanted - set(found)
if missing:
    raise SystemExit(f"no module package for {sorted(missing)}")
for name, z in sorted(found.items()):
    root = out / name / "root"
    if root.is_dir():
        continue
    (out / name).mkdir(parents=True, exist_ok=True)
    image = out / name / "image"
    image.write_bytes(z.read("apex_payload.img"))
    subprocess.run([os.environ["FSCK"], f"--extract={root}", str(image)], check=True, stdout=subprocess.DEVNULL)
    image.unlink()
print(len(found), "module packages")
PY

# The two apps this version compiles ahead: only their compiled code matters here.
for a in priv-app/OrbeHome app/LatinIME; do n=${a##*/}; install -D -m 644 "$P/compiled/$n.odex" "$W/product/$a/oat/arm64/$n.odex"; done
M=(); for d in "$W"/apex/*/; do M+=(--mount "/apex/$(basename "$d")=${d}root"); done
T=(); if [ "${4:-}" = test ]; then
  mkdir -p "$W/fixture"; python3 -B "$K/tools/aot/fixture.py" --out "$W/fixture/libaotfixture.so" --oat-out "$W/fixture/boot-fixture.oat"
  T=(--generated "/aot-test/libaotfixture.so=$W/fixture/libaotfixture.so" --generated "/aot-test/boot-fixture.oat=$W/fixture/boot-fixture.oat" --tables)
fi
python3 -I "$HERE/blob.py" --upstream "$K" --root "$O/system" "${M[@]}" --mount "/vendor=$O/vendor" --mount "/system_ext=$O/system_ext" \
  --mount "/product=$W/product" --list "$K/tools/aot/libraries.txt" --list "$HERE/extra-libraries.txt" \
  --release-id "${RELEASE_ID:-20261214-los24-r39}" \
  --manifest-sha256 "${MANIFEST_SHA256:-bb63f735bd0707c3952754f4a7c1578823998b291e99aad1b0580e1f65fe4f00}" \
  --system-sha256 "$(sha256sum "$W/original/parts/system.img" | cut -d' ' -f1)" --cache "$W/cache" --out "$W/out" --jobs "${JOBS:-3}" "${T[@]}"
