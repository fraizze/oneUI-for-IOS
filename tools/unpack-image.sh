#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Takes the Android system disk out of the official IPA and unpacks its partitions. Linux, as root.
#
#   unpack-image.sh OFFICIAL.ipa ORIGINAL_DIR
#
# ORIGINAL_DIR receives guest/ (the disk and its layout), parts/<partition>.img, each checked against the SHA-256
# the layout gives it, and orig/<partition>/, the files with their owners, modes and labels. The IPA is only read.
set -euo pipefail
I=$1; O=$2; FSCK=${FSCK:-/opt/erofs/bin/fsck.erofs}
[ -e "$O/orig" ] && { echo "$O/orig is already there: give a new folder" >&2; exit 1; }
mkdir -p "$O/guest" "$O/parts" "$O/orig"
python3 -I - "$I" "$O" <<'PY'
import hashlib, json, shutil, sys, zipfile
ipa, out = sys.argv[1:]
base = "Payload/Andarium.app/andarium-system/guest/"
with zipfile.ZipFile(ipa) as z:
    for name in ("partition-layout.json", "system.img"):
        with z.open(base + name) as f, open(f"{out}/guest/{name}", "wb") as o:
            shutil.copyfileobj(f, o, 8 << 20)
layout = json.load(open(f"{out}/guest/partition-layout.json", encoding="utf-8"))
with open(f"{out}/guest/system.img", "rb") as disk:
    for p in layout["system_disk"]["partitions"]:
        disk.seek(p["start_bytes"])
        left, digest = p["image_bytes"], hashlib.sha256()
        with open(f"{out}/parts/{p['name']}.img", "wb") as o:
            while left:
                block = disk.read(min(left, 8 << 20))
                if not block:
                    raise SystemExit(f"{p['name']} ends early")
                left -= len(block)
                digest.update(block)
                o.write(block)
        if digest.hexdigest() != p["sha256"]:
            raise SystemExit(f"{p['name']} is not what the layout says")
        print(f"{p['name']:11} {p['image_bytes']:>11} bytes ok")
PY
for p in system system_ext product vendor odm; do
  "$FSCK" --extract="$O/orig/$p" --preserve --xattrs -d0 "$O/parts/$p.img" > "$O/$p.log" 2>&1 || { tail -5 "$O/$p.log" >&2; exit 1; }
  echo "$p: $(find "$O/orig/$p" | wc -l) files and folders"; rm "$O/$p.log"
done
