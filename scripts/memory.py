#!/usr/bin/env python3
"""Read memory accounting for this flake's Phoenix processes, not their data."""

import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import re
import time


FIELDS = (
    "Rss", "Pss", "Pss_Anon", "Pss_File", "Pss_Shmem", "Private_Clean",
    "Private_Dirty", "Private_Hugetlb", "FilePmdMapped", "AnonHugePages", "Swap",
)
HEADER = re.compile(r"^[0-9a-f]+-[0-9a-f]+\s+([rwxps-]{4})\s+[0-9a-f]+\s+\S+\s+\d+\s*(.*)")
COUNTER = re.compile(r"^(\w+):\s+(\d+) kB$")
CPU_HZ = os.sysconf("SC_CLK_TCK")


def counters(lines):
    return {m[1]: int(m[2]) for line in lines if (m := COUNTER.match(line)) and m[1] in FIELDS}


def group(path):
    name = Path(path.removesuffix(" (deleted)")).name or "[anonymous]"
    if path.startswith("/dev/nvidia") or name.startswith((
        "libnvidia-", "libcuda.so", "libnvcuvid.so", "libGLX_nvidia.", "libEGL_nvidia.",
        "libGLESv1_CM_nvidia.", "libGLESv2_nvidia.", "libnvoptix.so",
    )):
        return "NVIDIA"
    if name in {"discord-phoenix", "DiscordDevelopment"}:
        return "Phoenix"
    if name == "libphoenix.so" or re.fullmatch(r"legacy-[a-f0-9]+\.so", name):
        return "Sunbird"
    return "Other"


def mapping_rows(lines):
    rows = defaultdict(lambda: defaultdict(int))
    key = None
    for line in lines:
        if m := HEADER.match(line):
            name = m[2] or "[anonymous]"
            # Never include parent directories of application data (they may identify the account).
            file = Path(name.removesuffix(" (deleted)")).name or "[anonymous]"
            key = (re.sub(r"[\x00-\x1f\x7f]", "?", file), m[1], group(name))
        elif key and (m := COUNTER.match(line)) and m[1] in FIELDS:
            rows[key][m[1]] += int(m[2])
    return [dict(name=name, perms=perms, group=category, **fields)
            for (name, perms, category), fields in rows.items()]


def process_tree(proc, state, home):
    roots = set()
    parent = defaultdict(list)
    legacy = home / ".local/opt/discord-phoenix/bin"
    for path in proc.iterdir():
        if not path.name.isdecimal():
            continue
        try:
            if path.stat().st_uid != os.getuid():
                continue
            info = status(path / "status")
            exe = Path(os.readlink(path / "exe").removesuffix(" (deleted)"))
            pid = int(path.name)
            parent[int(info["PPid"])].append(pid)
            if exe.name not in {"discord-phoenix", "DiscordDevelopment"}:
                continue
            if exe.parent == legacy or (
                exe.parent.name == "bin" and exe.parent.parent.name == "discord"
                and re.fullmatch(r"pair\.[A-Za-z0-9]+", exe.parents[2].name)
                and exe.parents[3] == state
            ):
                roots.add(pid)
        except (OSError, KeyError, ValueError):
            continue
    result = set()
    todo = list(roots)
    while todo:
        pid = todo.pop()
        if pid not in result:
            result.add(pid)
            todo.extend(parent[pid])
    return sorted(result)


def status(path):
    return {k: v.strip() for line in path.read_text().splitlines() if ":" in line
            for k, v in (line.split(":", 1),) if k in {"Name", "PPid", "Threads", "THP_enabled"}}


def uss(fields):
    return sum(fields.get(k, 0) for k in ("Private_Clean", "Private_Dirty", "Private_Hugetlb"))


def snapshot():
    proc = Path("/proc")
    home = Path.home()
    state = (Path(os.environ.get("XDG_STATE_HOME", home / ".local/state")) / "sunbird-flake").resolve()
    processes, rows, skipped = [], [], []
    for pid in process_tree(proc, state, home):
        path = proc / str(pid)
        try:
            with (path / "smaps_rollup").open() as rollup:
                memory = counters(rollup)
            with (path / "smaps").open(errors="replace") as maps:
                per_file = mapping_rows(maps)
            info = status(path / "status")
            stat = (path / "stat").read_text().rsplit(")", 1)[1].split()
            processes.append(dict(pid=pid, name=info["Name"], threads=int(info["Threads"]),
                                  thp=info.get("THP_enabled"), cpu_s=(int(stat[11]) + int(stat[12])) / CPU_HZ,
                                  USS=uss(memory), **memory))
            rows.extend(dict(pid=pid, **row) for row in per_file)
        except (OSError, KeyError, ValueError, IndexError):
            skipped.append(pid)
    totals = {k: sum(p.get(k, 0) for p in processes) for k in (*FIELDS, "USS")}
    groups = {name: sum(row.get("Pss", 0) for row in rows if row["group"] == name)
              for name in ("Phoenix", "Sunbird", "NVIDIA")}
    rows.sort(key=lambda row: row.get("Pss", 0), reverse=True)
    return dict(unit="KiB", processes=processes, total=totals, groups_pss=groups, mappings=rows, skipped=skipped)


def print_summary(sample, limit):
    def mib(kib):
        return f"{kib / 1024:.1f}"

    fields = sample["total"]
    for p in sample["processes"]:
        print(f"{p['pid']:>7} {p['name']:24} RSS {mib(p.get('Rss', 0)):>7}  "
              f"PSS {mib(p.get('Pss', 0)):>7}  USS {mib(p['USS']):>7}  "
              f"CPU {p['cpu_s']:.2f} s  threads {p['threads']}  THP {p['thp'] or '?'}")
    print(f"\nTotal (MiB): RSS {mib(fields['Rss'])}, PSS {mib(fields['Pss'])}, USS {mib(fields['USS'])}")
    print("PSS: " + ", ".join(f"{label} {mib(fields[k])}"
                            for label, k in (("anonymous", "Pss_Anon"), ("file", "Pss_File"), ("shmem", "Pss_Shmem"))))
    print(f"Private clean {mib(fields['Private_Clean'])}, dirty {mib(fields['Private_Dirty'])}, "
          f"swap {mib(fields['Swap'])}")
    print(f"Huge pages: FilePmdMapped {mib(fields['FilePmdMapped'])}, AnonHugePages {mib(fields['AnonHugePages'])}")
    print("PSS by mapping: " + ", ".join(f"{name} {mib(value)}" for name, value in sample["groups_pss"].items()))
    if sample["skipped"]:
        print(f"Incomplete snapshot: PIDs not readable: {sample['skipped']}")
    print("\n             PID    PSS MiB    File PMD MiB  Mapping")
    for m in sample["mappings"][:limit]:
        print(f"{m['perms']} {m['pid']:>10} {mib(m.get('Pss', 0)):>10} "
              f"{mib(m.get('FilePmdMapped', 0)):>15}  {m['name']}")


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--json", action="store_true", help="machine-readable JSON, one record per sample")
    ap.add_argument("--top", type=int, default=14, help="number of mapping rows shown in text mode")
    ap.add_argument("--after", type=int, nargs="+", metavar="SECONDS",
                    help="sample at given delays; does not launch or stop Phoenix")
    args = ap.parse_args()
    if args.top < 0 or any(delay < 0 for delay in args.after or ()):
        ap.error("delays and --top must be non-negative")
    start = time.monotonic()
    for delay in sorted(set(args.after or [0])):
        time.sleep(max(0, start + delay - time.monotonic()))
        sample = snapshot()
        if not sample["processes"]:
            ap.exit(1, "No readable Phoenix process. Launch it first.\n")
        sample["after_s"] = delay
        if args.json:
            print(json.dumps(sample), flush=True)
        else:
            if args.after:
                print(f"\nAfter {delay} s")
            print_summary(sample, args.top)


if __name__ == "__main__":
    main()
