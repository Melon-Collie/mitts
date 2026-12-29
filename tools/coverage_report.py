#!/usr/bin/env python3
"""Adds up the matches tools/coverage_hunt.gd played and prints what the
defence left open. Usage: coverage_report.py <log> [<log> ...]"""
import json
import re
import statistics
import sys


def load(paths):
    runs = []
    for path in paths:
        with open(path, errors="ignore") as log:
            for line in log:
                found = re.search(r"\[coverage\] SUMMARY (\{.*\})", line)
                if found:
                    runs.append(json.loads(found.group(1)))
    return runs


def main(paths):
    runs = load(paths)
    if not runs:
        sys.exit("no summaries in " + " ".join(paths))
    total = {}
    for run in runs:
        for key, value in run.items():
            total[key] = total.get(key, 0.0) + value

    def n(key):
        return total.get(key, 0.0)

    def share(key, of):
        each = [100 * r.get(key, 0) / r[of] for r in runs if r.get(of)]
        spread = "  (%.0f-%.0f by match)" % (min(each), max(each)) if len(each) > 1 else ""
        return "%5.1f%%%s" % (100 * n(key) / max(n(of), 1), spread)

    minutes = n("live_s") / 60
    zone = (n("rush_samples") + n("set_samples")) / 10
    print("%d matches, %.0f live minutes, %.0f s with the puck in a defended zone, %d possessions there"
          % (len(runs), minutes, zone, n("zone_possessions")))
    for phase, label in (("rush", "first 4 s in the zone"), ("set", "after that")):
        of = phase + "_samples"
        print("\n%s (%.0f s)" % (label, n(of) / 10))
        print("  a man open in the slot        %s, %.2f spells a live minute"
              % (share(phase + "_open_in_slot", of), n(phase + "_open_spells") / minutes))
        print("  one in the slot behind us all %s" % share(phase + "_behind", of))
        print("  a man two of ours have        %s" % share(phase + "_doubled", of))
        if any(phase + "_net" in r for r in runs):
            print("  a D at the net front          %s" % share(phase + "_net", of))
            print("  men switched                  %5.1f a minute of it" % (600 * n(phase + "_switches") / max(n(of), 1)))
        idle = sorted(((v, k) for k, v in total.items() if k.startswith(phase + "_idle_")), reverse=True)
        print("  idle while a man is nobody's  "
              + ", ".join("%s %.0f%%" % (k.rsplit("_", 1)[1], 100 * v / max(n(of), 1)) for v, k in idle))
    puck = sorted(((v, k[7:]) for k, v in total.items() if k.startswith("onpuck_Z")), reverse=True)
    if puck:
        print("\nnearest the puck: " + ", ".join(
            "%s %.0f%%" % (role, 100 * v / sum(p[0] for p in puck)) for v, role in puck))
    print("\nrole   s on a man   goal-side   holds him   across his line to the net   outside his ice (puck role's ice)")
    for key in sorted(total):
        found = re.fullmatch(r"man_([A-Z]\w*)", key)
        if found and n(key) >= 100:
            role, on = found.group(1), n(key)
            print("%-8s %8.0f %10.0f%% %10.0f%% %12.1f m %18.0f%% (%.0f%%)" % (
                role, on / 10, 100 * n("man_goal_side_" + role) / on,
                100 * n("man_held_" + role) / on, n("man_wide_m_" + role) / on,
                100 * n("man_out_" + role) / on, 100 * n("man_out_by_puck_" + role) / on))
    print("\n                    count  a minute   shots      xG   goals")
    for kind, label in (("free", "cuts, no stick on him"), ("met", "cuts, met")):
        print("%-22s %4d %8.2f %7d %7.2f %7d" % (
            label, n("cuts_" + kind), n("cuts_" + kind) / minutes, n("cut_shots_" + kind),
            n("cut_xg_" + kind), n("cut_goals_" + kind)))
    for kind in ("open", "held"):
        print("%-22s %4d %8.2f %7s %7.2f %7d" % (
            "shots, shooter " + kind, n("shots_" + kind), n("shots_" + kind) / minutes, "",
            n("xg_" + kind), n("goals_" + kind)))
    xg = [(r.get("xg_open", 0) + r.get("xg_held", 0)) * 60 / r["live_s"] for r in runs]
    print("xG a live minute, both sides: %.2f (%.2f-%.2f by match)" % (statistics.mean(xg), min(xg), max(xg)))


if __name__ == "__main__":
    main(sys.argv[1:])
