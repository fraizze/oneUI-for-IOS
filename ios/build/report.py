#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Runs a command, keeps its output in a log, and shows the errors, or how many tests passed, as GitHub annotations.

    report.py LOG COMMAND [ARGUMENT...]
"""
import re
import subprocess
import sys

log, command = sys.argv[1], sys.argv[2:]
lines = []
with open(log, "w", encoding="utf-8") as out:
    process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    for line in process.stdout:
        sys.stdout.write(line)
        out.write(line)
        lines.append(line.rstrip().replace("/Users/runner/work/", ""))
code = process.wait()
if code:
    wanted = re.compile(r"error:|\u2718|failed|BUILD FAILED|Error:", re.I)
    noise = re.compile(r"^[\u25c7\u2714]| started\.$| passed after ")      # a passing test may be named "failed"
    found = list(dict.fromkeys(l for l in lines if wanted.search(l) and not noise.search(l)))
    for title, part in (("errors", found[:120]), ("end of the log", lines[-40:])):
        text = "\n".join(part)
        for i in range(0, min(len(text), 14000), 3500):
            chunk = text[i:i + 3500].replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
            print(f"::error title={title} {i // 3500 + 1}::{chunk}")
else:
    # How many tests that was, as an annotation too: it can be read without an account.
    said = [l for l in lines if re.search(r"Test run with \d+ test|Executed \d+ tests?,", l)]
    if said:
        print("::notice::" + f"{log}: {said[-1].strip()}".replace("%", "%25"))
sys.exit(1 if code else 0)
