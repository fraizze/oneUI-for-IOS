#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prints the identifier of an iPhone 15 in the Simulator, with the newest iOS there is, started.

The iPhone 15 is the phone this version is made for: its screen is the size the pictures should be seen at. It is
made if the Mac has none, and where this Xcode cannot make or start one, the first iPhone it has takes its place.
"""
from __future__ import annotations

import json
import subprocess
import sys

WANTED = "iPhone 15"


def simctl(*arguments: str) -> str:
    return subprocess.run(["xcrun", "simctl", *arguments], check=True, stdout=subprocess.PIPE, text=True).stdout


def listed(what: str) -> dict | list:
    return json.loads(simctl("list", "-j", what, "available"))[what]


def main():
    systems = [r for r in listed("runtimes") if r.get("isAvailable", True) and r["name"].startswith("iOS")]
    newest = max(systems, key=lambda r: [int(n) for n in r["version"].split(".")])
    phones = [d for d in listed("devices").get(newest["identifier"], []) if d["name"].startswith("iPhone")]
    found = next((d for d in phones if d["name"] == WANTED), None)
    kind = next((t["identifier"] for t in newest.get("supportedDeviceTypes", []) if t["name"] == WANTED), None)
    choices = []
    if found or kind:
        choices.append((WANTED, lambda: found["udid"] if found else simctl("create", WANTED, kind, newest["identifier"]).strip()))
    choices += [(d["name"], lambda d=d: d["udid"]) for d in phones if d is not found][:2]
    for name, identifier in choices:
        try:
            device = identifier()
            simctl("bootstatus", device, "-b")
        except subprocess.CalledProcessError as error:
            print(f"{name}: {error}", file=sys.stderr)
            continue
        print(f"{name}, iOS {newest['version']}", file=sys.stderr)
        print(device)
        return
    raise SystemExit(f"no iPhone with iOS {newest['version']} in the Simulator")


if __name__ == "__main__":
    main()
