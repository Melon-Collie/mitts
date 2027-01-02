#!/usr/bin/env python3
"""Adds up the shots tools/goalie_hunt.gd printed: his save percentage, over
every shot and split by the play, the range, what he was doing and why he was
beaten. Usage: goalie_hunt_report.py [--goals] LOG..."""
import json
import math
import sys


def shots_in(paths):
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as log:
            for line in log:
                if line.startswith("[goalie-hunt] SHOT "):
                    yield json.loads(line[len("[goalie-hunt] SHOT "):])


def play_of(s):
    """What made the chance, the most telling first."""
    if s.get("type_key") == "tip":
        return "tip"
    if s.get("hidden_s", 0.0) > 0.02:
        return "screened"
    if 0.0 <= s.get("since_save", -1.0) < 2.0:
        return "rebound"
    if s.get("type_key") == "one_timer":
        return "one-timer"
    if s.get("history") == "FED_ACROSS":
        return "off a pass across"
    if s.get("history") in ("FED_SAME", "FED"):
        return "off a pass"
    return "carried"


def range_of(s):
    p = s.get("puck")
    if not p:
        return "?"
    r = math.hypot(p[0], p[2])
    for top in (3, 5, 7, 10, 15):
        if r < top:
            return "under %2d m" % top
    return "15 m and out"


def beaten_by(s):
    """Why a goal beat him, from the save he chose against its flight."""
    if s["outcome"] != "goal":
        return None
    if "chosen_at" not in s:
        return "in before he answered"
    if s.get("touched", 0) > 0:
        return "in off him"
    if not s.get("lows_open", True):
        return "could not go down (sliding or on a post)"
    if not s.get("covers"):
        return "no save of his reaches it"
    if s["ready_s"] > s["impact_s"]:
        return "right save, too late"
    return "right save, in time, missed"


def table(title, shots, key):
    print("\n" + title)
    groups = {}
    for s in shots:
        groups.setdefault(key(s), []).append(s)
    for k in sorted(groups, key=lambda k: -len(groups[k])):
        g = groups[k]
        goals = sum(s["outcome"] == "goal" for s in g)
        print("  %-42s %4d shots %4d goals  save %.3f  xG %.2f" % (
            k, len(g), goals, 1.0 - goals / len(g), sum(s.get("xg", 0.0) for s in g) / len(g)))


def main():
    args = sys.argv[1:]
    shots = list(shots_in([a for a in args if a != "--goals"]))
    if not shots:
        print("no shots")
        return
    goals = [s for s in shots if s["outcome"] == "goal"]
    sv = 1.0 - len(goals) / len(shots)
    print("%d shots, %d goals: save %.3f (+-%.3f)" % (len(shots), len(goals), sv,
                                                    math.sqrt(sv * (1.0 - sv) / len(shots))))
    table("By play", shots, play_of)
    table("By range", shots, range_of)
    table("By what he was doing", shots, lambda s: "%s, %s" % (s.get("rest"), s.get("mover")))
    table("Read cold or primed", shots, lambda s: "primed" if s.get("primed") else "cold")
    print("\nWhy the goals beat him")
    why = {}
    for s in goals:
        why[beaten_by(s)] = why.get(beaten_by(s), 0) + 1
    for k, n in sorted(why.items(), key=lambda kv: -kv[1]):
        print("  %-42s %4d" % (k, n))
    if "--goals" in args:
        for s in goals:
            print("%s | %s | %s" % (play_of(s), beaten_by(s), json.dumps(s)))


if __name__ == "__main__":
    main()
