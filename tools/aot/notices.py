#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
#
# Added for oneUI for iOS (2026-12-24); not part of Kernarium.
"""The licence texts of the files this version translates in addition, for the app's Acknowledgements.

  notices.py OFFICIAL.ipa ORIGINAL_TREE extra-libraries.txt OUT.json

A translated file keeps the licence of the file it was made from. Android lists, for every file, the texts that apply
(etc/NOTICE.xml.gz of each partition, assets/NOTICE.* of each module package). OUT.json receives the ones the official
app does not show already, and make-ipa.py adds them to the entry "Translated system libraries".
"""
import gzip
import html
import io
import json
import pathlib
import re
import sys
import zipfile


def xml(data: str) -> dict:
    texts = {m[1]: html.unescape(m[2]) for m in re.finditer(r'<file-content contentId="(\w+)"><!\[CDATA\[(.*?)\]\]></file-content>', data, re.S)}
    files = {}
    for m in re.finditer(r'<file-name contentId="(\w+)"[^>]*>([^<]*)</file-name>', data):
        files.setdefault(m[2], []).append(texts.get(m[1], ""))
    return files


def page(data: str) -> dict:
    texts = {m[1]: html.unescape(m[2]) for m in re.finditer(r'<a id="(\w+)"/><pre class="license-text">(.*?)</pre>', data, re.S)}
    files = {}
    for m in re.finditer(r'<li id="id\d+"><strong>([^<]+)</strong>\s*<ul>(.*?)</ul>', data, re.S):
        for link in re.finditer(r'<a href="#(\w+)">', m[2]):
            files.setdefault(m[1], []).append(texts.get(link[1], ""))
    return files


def package(path: pathlib.Path):
    z = zipfile.ZipFile(path)
    if "original_apex" in z.namelist():
        z = zipfile.ZipFile(io.BytesIO(z.read("original_apex")))
    m = z.read("apex_manifest.pb")
    return m[2:2 + m[1]].decode(), z


def main(official: str, tree: str, listing: str, out: str) -> int:
    tree = pathlib.Path(tree)
    wanted = [l.split()[1] for l in open(listing, encoding="utf-8") if l.startswith(("library", "methods"))]
    partitions = {"/system/": tree / "system/system", "/vendor/": tree / "vendor", "/system_ext/": tree / "system_ext", "/product/": tree / "product"}
    known = {}
    for mount, folder in partitions.items():
        f = folder / "etc/NOTICE.xml.gz"
        if f.exists():
            known.update(xml(gzip.open(f, "rt", encoding="utf-8", errors="replace").read()))
    names = {w.split("/")[2] for w in wanted if w.startswith("/apex/")}
    for d in ("system/system/apex", "vendor/apex", "system_ext/apex"):
        for f in sorted((tree / d).glob("*.*apex")) if (tree / d).is_dir() else []:
            name, z = package(f)
            if name not in names:
                continue
            for n in z.namelist():
                if n.startswith("assets/NOTICE"):
                    text = gzip.decompress(z.read(n)).decode("utf-8", "replace") if n.endswith(".gz") else z.read(n).decode("utf-8", "replace")
                    for path, texts in (xml(text) if "xml" in n else page(text)).items():
                        path = path if path.startswith("/apex/") else "/apex/" + path.lstrip("/")
                        # A package's own list may name the folder it was built in.
                        known.setdefault(re.sub(r"^/apex/[^/]+", f"/apex/{name}", path), []).extend(texts)
    shown = {p["id"]: p for p in json.loads(zipfile.ZipFile(official).read("Payload/Andarium.app/Acknowledgements.json"))["projects"]}
    squeeze = lambda t: re.sub(r"\s+", " ", t).strip()
    have = {squeeze(t["text"]) for t in shown["aot-libraries"]["texts"]}
    new, missing = {}, []
    for w in wanted:
        # The two apps this version compiles are listed as apps.
        candidates = [w, re.sub(r"/oat/arm64/([^/]+)\.odex$", r"/\1.apk", w)]
        texts = next((known[c] for c in candidates if known.get(c)), None)
        if "OrbeHome" in w:
            continue                            # this project's own, stated by itself
        if not texts:
            missing.append(w)
            continue
        for t in texts:
            if squeeze(t) and squeeze(t) not in have:
                new.setdefault(squeeze(t), t.strip("\n"))
    apache = [k for k in new if k.startswith("Apache License Version 2.0, January 2004") or "Apache License Version 2.0, January 2004 http://www.apache.org/licenses/ TERMS AND CONDITIONS" in k[:200]]
    result = []
    for key, text in new.items():
        lines = [l.strip(" *#/-") for l in text.splitlines() if l.strip(" *#/-")]
        title = next((l for l in lines if re.match(r"(Portions )?Copyright\b.*\d", l, re.I)), lines[0])
        result.append({"title": title[:120], "text": text})
    pathlib.Path(out).write_text(json.dumps(result, ensure_ascii=False, indent=1) + "\n", encoding="utf-8", newline="\n")
    print(len(wanted), "files;", len(result), "texts the official page does not have", f"({len(apache)} with the whole Apache licence);", "without a notice:", missing)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 5:
        raise SystemExit(__doc__)
    raise SystemExit(main(*sys.argv[1:]))
