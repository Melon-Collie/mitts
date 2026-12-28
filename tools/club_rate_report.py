#!/usr/bin/env python3
"""Adds up the matches .claude/hooks/rate-clubs.sh played: each club's margin a
minute over the average club, and whether the spread is more than luck.
Usage: club_rate_report.py <log> [<log> ...]"""
import json
import math
import random
import re
import sys

GAME_MIN = 12.0  # regulation in a default match, for the win chances
SHUFFLES = 4000


def load(paths):
    passes = {}
    for path in paths:
        name = re.search(r"pass(\d+)_home\d+_away\d+\.log$", path)
        if name is None:
            continue
        with open(path, encoding="utf-8", errors="replace") as log:
            for line in log:
                if "[club-rate] RESULT " in line:
                    passes.setdefault(int(name[1]), []).append(
                        json.loads(line.split("RESULT ", 1)[1]))
    return passes


def sums(matches, margins):
    """Each club's total margin, which in whole round robins ranks as its strength does."""
    total = {}
    for m, margin in zip(matches, margins):
        total[m["home"]] = total.get(m["home"], 0.0) + margin
        total[m["away"]] = total.get(m["away"], 0.0) - margin
    return total


def chi2_quantile(z, df):
    """Wilson-Hilferty, from the matching normal quantile."""
    return df * (1 - 2 / (9 * df) + z * math.sqrt(2 / (9 * df))) ** 3


def win_chance(edge, goal_var):
    """Of the better club, by a per-minute edge in goals; an even score splits."""
    return 0.5 * (1 + math.erf(edge * GAME_MIN / math.sqrt(2 * goal_var * GAME_MIN)))


def rate(matches, key, clubs, pass_count):
    """Ratings a minute, the odds of so wide a spread by luck, and the spread's range."""
    raw = [(m[key][0] - m[key][1]) / m["live_min"] for m in matches]
    home = sum(raw) / len(raw)
    margins = [x - home for x in raw]
    # In a round robin a club's total is its strength times this, the average club being 0.
    scale = len(clubs) * pass_count
    ratings = {c: s / scale for c, s in sums(matches, margins).items()}
    spread = sum(r * r for r in ratings.values())
    rng = random.Random(1)
    by_luck = []
    for _ in range(SHUFFLES):
        rng.shuffle(margins)
        by_luck.append(sum((s / scale) ** 2 for s in sums(matches, margins).values()))
    p = (1 + sum(x >= spread for x in by_luck)) / (1 + SHUFFLES)
    df = len(clubs) - 1
    fitted = [ratings[m["home"]] - ratings[m["away"]] for m in matches]
    residual = sum((x - home - f) ** 2 for x, f in zip(raw, fitted)) / (len(raw) - df - 1)
    noise = residual / scale
    sd = lambda total: math.sqrt(max(total - noise, 0.0))
    return {"ratings": ratings, "home": home, "p": p, "noise": math.sqrt(noise),
            "sd": sd(spread / df), "low": sd(spread / chi2_quantile(1.96, df)),
            "high": sd(spread / chi2_quantile(-1.96, df)),
            "keep": max(0.0, 1.0 - noise / (spread / df)) if spread > 0 else 0.0}


def main():
    passes = load(sys.argv[1:])
    if not passes:
        sys.exit("[rate-clubs] no finished matches")
    names = {}
    for played in passes.values():
        for m in played:
            names[m["home"]], names[m["away"]] = m["names"]
    clubs = sorted(names)
    whole = len(clubs) * (len(clubs) - 1) // 2
    full = {p: played for p, played in passes.items() if len(played) == whole}
    for p in sorted(set(passes) - set(full)):
        print(f"pass {p}: {len(passes[p])} of {whole} matches in, left out below")
    if not full:
        return
    matches = [m for p in sorted(full) for m in full[p]]
    minutes = sum(m["live_min"] for m in matches)
    each = {k: sum(sum(m[k]) for m in matches) / minutes / 2 for k in ("goals", "shots", "xg")}
    print(f"{len(matches)} matches in {len(full)} passes, {minutes:.0f} live minutes. A side makes "
          f"{each['goals']:.2f} goals, {each['shots']:.2f} shots and {each['xg']:.2f} xG a minute.")
    goals = rate(matches, "goals", clubs, len(full))
    xg = rate(matches, "xg", clubs, len(full))
    goal_var = sum((m["goals"][0] - m["goals"][1]) ** 2 for m in matches) / minutes

    tally = {c: {"w": 0, "l": 0, "t": 0, "gf": 0, "ga": 0, "xf": 0.0, "xa": 0.0} for c in clubs}
    for m in matches:
        for side, club in enumerate((m["home"], m["away"])):
            t = tally[club]
            f, a = m["goals"][side], m["goals"][1 - side]
            t["w" if f > a else "l" if f < a else "t"] += 1
            t["gf"] += f
            t["ga"] += a
            t["xf"] += m["xg"][side]
            t["xa"] += m["xg"][1 - side]
    print("\n| club | W-L-T | goals | xG | xG share | goal margin/min | xG margin/min |")
    print("|---|---|---|---|---|---|---|")
    for c in sorted(clubs, key=lambda c: -xg["ratings"][c]):
        t = tally[c]
        print(f"| {names[c]} | {t['w']}-{t['l']}-{t['t']} | {t['gf']}-{t['ga']} "
              f"| {t['xf']:.1f}-{t['xa']:.1f} | {100 * t['xf'] / (t['xf'] + t['xa']):.0f}% "
              f"| {goals['ratings'][c]:+.3f} | {xg['ratings'][c]:+.3f} |")

    print(f"\nWin chances are over {GAME_MIN:.0f} minutes; margins are over the average club.")
    for label, r in (("goals", goals), ("xG", xg)):
        kept = [x * r["keep"] for x in r["ratings"].values()]
        print(f"{label}: a spread this wide comes up by luck {100 * r['p']:.1f}% of the time. "
              f"One club's margin is good to +/-{r['noise']:.3f}. The clubs' real spread (SD) is "
              f"about {r['sd']:.3f} a minute, 95% between {r['low']:.3f} and {r['high']:.3f}: the "
              f"better of two clubs a typical distance apart wins "
              f"{100 * win_chance(1.128 * r['sd'], goal_var):.0f}% "
              f"({100 * win_chance(1.128 * r['low'], goal_var):.0f}-"
              f"{100 * win_chance(1.128 * r['high'], goal_var):.0f}%), the best against the worst "
              f"{100 * win_chance(max(kept) - min(kept), goal_var):.0f}%. "
              f"The home side's edge is {r['home']:+.3f}.")


if __name__ == "__main__":
    main()
