#!/usr/bin/env python3
"""Lays .claude/hooks/sweep-fade.sh's rows out as one table a pattern: the mean
and the 95th-percentile distance (cm) between a remote skater as the client drew
him and as the host had him, a row a fade length, a column a latency preset."""
import collections
import re
import sys

mean = collections.defaultdict(dict)
p95 = collections.defaultdict(dict)
along = collections.defaultdict(dict)
values, presets, patterns = [], [], []
for line in open(sys.argv[1]):
    parts = line.split()
    value, preset, pattern = int(parts[0]), int(parts[1]), parts[2]
    if pattern == "all":
        found = re.search(r"mean ([\d.]+) cm, p95 ([\d.]+)", line)
        numbers = [float(found.group(1)), float(found.group(2)), None]
    else:
        numbers = [float(parts[3]), float(parts[4]), parts[6]]
    for seen, item in ((values, value), (presets, preset), (patterns, pattern)):
        if item not in seen:
            seen.append(item)
    mean[pattern][value, preset] = numbers[0]
    p95[pattern][value, preset] = numbers[1]
    along[pattern][value, preset] = numbers[2]

for pattern in patterns:
    print("### %s: mean / p95 off (cm)%s" % (
        pattern, "" if pattern == "all" else ", along his travel in brackets"))
    print()
    print("| fade (ticks) | " + " | ".join("preset %d" % p for p in presets) + " |")
    print("|---|" + "---|" * len(presets))
    for value in values:
        cells = []
        for preset in presets:
            if (value, preset) not in mean[pattern]:
                cells.append("-")
                continue
            cell = "%.1f / %.1f" % (mean[pattern][value, preset], p95[pattern][value, preset])
            if along[pattern][value, preset] not in (None, "-"):
                cell += " (%s)" % along[pattern][value, preset]
            cells.append(cell)
        print("| %d | %s |" % (value, " | ".join(cells)))
    print()
