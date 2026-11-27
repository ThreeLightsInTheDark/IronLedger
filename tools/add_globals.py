#!/usr/bin/env python3
"""Adds names to tools/known-globals.txt, keeping it sorted and unique. Usage: tools/add_globals.py NAME..."""
import sys
from pathlib import Path

path = Path(__file__).resolve().parent / "known-globals.txt"
lines = path.read_text(encoding="utf-8").splitlines()
header = [l for l in lines if l.startswith("#")]
names = {l.strip() for l in lines if l.strip() and not l.startswith("#")} | set(sys.argv[1:])
path.write_text("\n".join(header + sorted(names)) + "\n", encoding="utf-8")
