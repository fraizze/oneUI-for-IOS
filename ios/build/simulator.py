#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prints the identifier of an iPhone 15 in the Simulator, with the newest iOS there is, started.

The iPhone 15 is the phone this version is made for: its screen is the size the pictures should be seen at. It is
made if the Mac has none. Where that fails, a phone with a screen of the same size takes its place, and only then any
other; what was tried, and why it was given up, goes to the error output.
"""
from __future__ import annotations

import json
import subprocess
import sys
import time

# All of 393 by 852 points, at a scale of 3.
WANTED = ("iPhone 15", "iPhone 16", "iPhone 15 Pro", "iPhone 14 Pro")


def say(text: str):
    print(text, file=sys.stderr, flush=True)


def simctl(*arguments: str, limit: float = 120) -> str:
    try:
        done = subprocess.run(["xcrun", "simctl", *arguments], capture_output=True, text=True, timeout=limit)
    except subprocess.TimeoutExpired:
        raise RuntimeError(f"simctl {arguments[0]}: no answer in {limit:.0f} s") from None
    if done.returncode:
        raise RuntimeError(f"simctl {arguments[0]}: {done.returncode}, {' '.join(done.stderr.split())[-400:]}")
    return done.stdout


def listed(what: str) -> dict | list:
    return json.loads(simctl("list", "-j", what, "available"))[what]


def started(device: str):
    """A phone that was just made may still refuse to start for a moment."""
    for turn in range(1, 6):
        try:
            simctl("bootstatus", device, "-b", limit=600)
            return
        except RuntimeError as error:
            say(f"  start {turn}: {error}")
            time.sleep(10)
    raise RuntimeError("it does not start")


def main():
    systems = [r for r in listed("runtimes") if r.get("isAvailable", True) and r["name"].startswith("iOS")]
    newest = max(systems, key=lambda r: [int(n) for n in r["version"].split(".")])
    phones = {d["name"]: d["udid"] for d in reversed(listed("devices").get(newest["identifier"], []))
              if d["name"].startswith("iPhone")}
    kinds = {t["name"]: t["identifier"] for t in newest.get("supportedDeviceTypes", []) if t["name"].startswith("iPhone")}
    say(f"iOS {newest['version']}. There are: {', '.join(phones) or 'none'}. Can be made: {', '.join(kinds) or 'none'}.")
    others = sorted(phones, key=lambda name: not name.removeprefix("iPhone ")[:1].isdigit())
    for name in dict.fromkeys((*WANTED, *others)):
        if name not in phones and name not in kinds:
            continue
        try:
            device = phones.get(name) or simctl("create", name, kinds[name], newest["identifier"]).strip()
            started(device)
        except RuntimeError as error:
            say(f"{name}: {error}")
            continue
        say(f"{name}, iOS {newest['version']}: {device}")
        print(device)
        return
    raise SystemExit(f"no iPhone with iOS {newest['version']} starts in the Simulator")


if __name__ == "__main__":
    main()
