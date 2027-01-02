#!/usr/bin/env python3
"""soak.py <soak.sh output>...: how much Cra grew per round of use, after the caches warmed up, and what it costs idle.
Every round closes the windows it opened: it exits 1 when more of them are left at the last reading than at the first."""
import json
import sys


def slope(points):
    n = len(points)
    if n < 2:
        return None
    mx = sum(x for x, _ in points) / n
    my = sum(y for _, y in points) / n
    spread = sum((x - mx) ** 2 for x, _ in points)
    return sum((x - mx) * (y - my) for x, y in points) / spread if spread else None


def main(folders):
    left = False
    for folder in folders:
        rows = [json.loads(line) for line in open(f"{folder}/soak.jsonl")]
        rounds = [r for r in rows if r["at"] == "round"]
        warm = [r for r in rounds if r["round"] >= 10] or rounds
        print(folder)
        print("  round  main MB  all MB  processes  windows")
        for r in rounds:
            print(f"  {r['round']:5}  {r['self']['fpMB']:7.0f}  {r['all']['fpMB']:6.0f}  {r['all']['procs']:9}  {r['self'].get('windows', '?'):>7}")
        counts = [r["self"]["windows"] for r in rounds if "windows" in r["self"]]
        if len(counts) > 1 and counts[-1] > counts[0]:
            left = True
            print(f"  closed windows stay in memory: {counts[0]} at the first reading, {counts[-1]} at the last")
        for key, name in (("self", "main process"), ("all", "all processes")):
            s = slope([(r["round"], r[key]["fpMB"]) for r in warm])
            if s is not None:
                print(f"  {name}: {s:+.2f} MB a round")
        if len(warm) > 1:
            per = (warm[-1]["self"]["wroteMB"] - warm[0]["self"]["wroteMB"]) / (warm[-1]["round"] - warm[0]["round"])
            print(f"  main process wrote {per:.1f} MB to disk a round")
        idle = {r["at"]: r for r in rows if r["at"].startswith("idle")}
        if len(idle) == 2:
            a, b = idle["idle-start"], idle["idle-end"]
            seconds = max(b["t"] - a["t"], 1)
            for key, name in (("self", "main process"), ("all", "all processes")):
                cpu = (b[key]["cpuNs"] - a[key]["cpuNs"]) / 1e9 / seconds * 100
                wakeups = (b[key]["wakeups"] - a[key]["wakeups"]) / seconds
                print(f"  idle, {name}: {cpu:.2f} % CPU, {wakeups:.1f} wakeups/s")
    return 1 if left else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
