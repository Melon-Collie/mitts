#!/usr/bin/env python3
"""What a lineup slot's bot does in a match, averaged over the all-bot matches
rate-clubs.sh has played: the rates SimulatedBox shares a simulated game out by.

  python3 tools/box_rate_report.py .preview/club_rate/5v5/*.log
"""
import json
import sys

SLOTS = ["C", "LW", "RW", "LD", "RD"]
STATS = ["goals", "assists", "saved_shots", "hits", "shots_blocked", "takeaways"]


def main(paths):
    totals = {}  # team size -> slot -> stat -> count
    side_minutes = {}
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as log:
            for line in log:
                if "RESULT " not in line:
                    continue
                match = json.loads(line.split("RESULT ", 1)[1])
                size = int(match["team_size"])
                side_minutes[size] = side_minutes.get(size, 0.0) + 2 * match["live_min"]
                for side in match.get("box", []):
                    for slot, stats in side.items():
                        stats["saved_shots"] = stats["shots_on_goal"] - stats["goals"]
                        into = totals.setdefault(size, {}).setdefault(int(slot), {})
                        for stat in STATS:
                            into[stat] = into.get(stat, 0) + stats[stat]
    for size, slots in sorted(totals.items()):
        minutes = side_minutes[size]
        print(f"{size}v{size}: {minutes:.0f} minutes a side added up")
        print("  slot " + "".join(f"{stat:>15}" for stat in STATS) + "   (count, a minute)")
        for slot in sorted(slots):
            cells = "".join(f"{slots[slot][s]:>7.0f}{slots[slot][s] / minutes:>8.3f}" for s in STATS)
            print(f"  {SLOTS[slot]:<5}{cells}")
        whole = {s: sum(man[s] for man in slots.values()) for s in STATS}
        for stat in ("goals", "assists"):
            shares = " ".join(f"{slots[s][stat] / max(whole[stat], 1):.2f}" for s in sorted(slots))
            print(f"  {stat} share: {shares}")
        print(f"  assists a goal: {whole['assists'] / max(whole['goals'], 1):.2f}")


if __name__ == "__main__":
    main(sys.argv[1:])
