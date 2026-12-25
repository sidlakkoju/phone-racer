#!/usr/bin/env python3
"""Prints one trial as a readable transcript: show.py RUN_ID/variant/case/trial [max characters per output]"""
import json
import sys

from run import ROOT, Run, load_case

folder = ROOT / "runs" / sys.argv[1]
width = int(sys.argv[2]) if len(sys.argv) > 2 else 600
run = Run(folder, load_case(folder.parent.name), 0)
for call in run.calls:
    print(f"\n> {call.name} {call.command or json.dumps(call.input)[:width]}")
    print(("! " if call.error else "  ") + call.output[:width])
print("\n=== " + run.final)
if (folder / "grade.json").exists():
    grade = json.loads((folder / "grade.json").read_text())
    print("\n=== " + json.dumps({k: grade[k] for k in ("checks", "signatures", "turns", "seconds")}, indent=1))
