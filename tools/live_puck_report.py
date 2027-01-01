#!/usr/bin/env python3
"""Adds up tools/live_puck_hunt.gd's matches: one row a kind of touch."""
import json
import sys

ORDER = ["caught", "bobbled", "struck", "tipped", "feet"]
HOPS = ["flat", "low", "high"]

minutes = goals = loose = live = hangs = 0
rows = {}
for path in sys.argv[1:]:
    for line in open(path, errors="replace"):
        if "[live-puck] SUMMARY " not in line:
            continue
        match = json.loads(line.split("SUMMARY ", 1)[1])
        minutes += match["minutes"]
        goals += match["goals"]
        loose += match["loose_ticks"]
        live += match["live_loose_ticks"]
        hangs += match.get("hangs", 0)
        for key, row in match["touches"].items():
            total = rows.setdefault(key, [0] * 7)
            for i, value in enumerate(row):
                total[i] += value
if not minutes:
    sys.exit("(no summary: see the logs)")
print(f"{minutes:.1f} live minutes, {goals} goals, "
      f"puck loose and hopping {100.0 * live / max(loose, 1):.0f}% of the time it is loose, "
      f"{hangs} hung in place")
print(f"{'touch':<24}{'n':>6}{'/min':>7}{'self':>7}{'mate':>7}{'them':>7}{'nobody':>8}{'touched':>9}{'next s':>8}")
for key in sorted(rows, key=lambda k: (ORDER.index(k.split()[0]), HOPS.index(k.split()[1]), k)):
    n, own, mate, them, nobody, seconds, again = rows[key]
    had = max(own + mate + them, 1)
    print(f"{key:<24}{n:>6}{n / minutes:>7.1f}{own / n:>7.0%}{mate / n:>7.0%}"
          f"{them / n:>7.0%}{nobody / n:>8.0%}{again / n:>9.0%}{seconds / had:>8.2f}")
