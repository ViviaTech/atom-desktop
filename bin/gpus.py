#!/usr/bin/env python3
"""Atom: the machine's GPUs, for the bar's system rings (atom/gpus.py does the work; its docstring has the rules).

    gpus.py [find]            the GPUs and how to read them, as JSON (the system rings widget runs this once)
    gpus.py read [--json]     one reading of each, read-only: a sleeping GPU is reported asleep, never woken
    gpus.py top [--json]      the processes using the GPUs most right now (the popup's "Most GPU"): "<%> <name>"

    --root DIR                a fake /sys and /proc tree instead of the machine's (the tests)
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent.parent))   # (bin/..: the atom package)
from atom import gpus  # noqa: E402


def _gb(b):
    return f"{b / (1 << 30):.1f}"


def _mem(used, total):
    """"2.0 / 8.0 GB", or "51 MB / 7.9 GB" below a gigabyte (an idle GPU's few MB would read 0.0)."""
    u = f"{round(used / (1 << 20))} MB" if used < 1 << 30 else _gb(used)
    if total:
        return f"{u} / {_gb(total)} GB"
    return u if used < 1 << 30 else f"{u} GB"


def _line(r):
    if r["asleep"]:
        return f"{r['name']} ({r['id']}): asleep, left alone"
    parts = [f"{r['name']} ({r['id']}, {'integrated' if r['integrated'] else 'discrete'})"]
    if r["load"] is not None:
        parts.append(f"load {r['load']:.0f}%" + (" (from its clock)" if r["estimate"] else ""))
    if r["mem"] is not None:
        parts.append(f"{'memory' if r['integrated'] else 'VRAM'} {_mem(r['mem'], r['memTotal'])}")
    if r["temp"] is not None:
        parts.append(f"{r['temp']:.0f} C")
    if r["power"] is not None:
        parts.append(f"{r['power']:.1f} W")
    if r["missing"]:
        parts.append("not readable: " + ", ".join(r["missing"]))
    return " · ".join(parts)


def main(argv=None):
    ap = argparse.ArgumentParser(description="The machine's GPUs, for Atom's system rings.")
    ap.add_argument("cmd", nargs="?", default="find", choices=["find", "read", "top"])
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--root", default="/")
    a = ap.parse_args(argv)
    found = gpus.find(a.root, cache="" if a.root != "/" else None)
    if a.cmd == "find":
        print(json.dumps(found, separators=(",", ":")))
    elif a.cmd == "read":
        rows = gpus.sample(found)
        if a.json:
            print(json.dumps(rows))
        else:
            print("\n".join(_line(r) for r in rows) or "no GPU")
            b = gpus.busiest(rows)
            print(f"bar ring: {b['short']} {b['load']:.0f}%" if b else "bar ring: none")
    else:
        rows = gpus.top(found, a.root)
        if a.json:
            print(json.dumps(rows))
        else:
            several = len(found["gpus"]) > 1
            for r in rows:
                print(f"{r['value']:.0f} {r['name']}" + (f" · {r['gpu']}" if several and r["gpu"] else ""))


if __name__ == "__main__":
    main()
