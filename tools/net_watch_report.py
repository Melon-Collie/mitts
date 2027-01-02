#!/usr/bin/env python3
"""What a client watching other players sees, against the host: stage-net.sh watch.

    python3 tools/net_watch_report.py host.jsonl client.jsonl

Every client frame is compared with the host at the instant that frame is meant to
show. Late: how long after the host a catch or a release is drawn. Off: how far the
drawn puck sits from the host's, at worst in the 300 ms after. Sticks: how far each
other skater's blade sits from the host's, off his body.
"""

import bisect
import json
import math
import statistics
import sys


def rows(path):
    with open(path, encoding="utf-8") as f:
        return [r for r in map(json.loads, f) if "s" in r]


def pct(values, share):
    if not values:
        return float("nan")
    ranked = sorted(values)
    return ranked[min(len(ranked) - 1, int(share * len(ranked)))]


def spread(values, unit, digits):
    return (f"median {pct(values, 0.5):.{digits}f} {unit}, "
            f"worst tenth {pct(values, 0.9):.{digits}f} {unit}")


class Host:
    def __init__(self, path):
        self.rows = rows(path)
        self.times = [r["t"] for r in self.rows]

    # `read` of the host's rows either side of `t`, blended; None outside the trace.
    def at(self, t, read):
        i = bisect.bisect_right(self.times, t)
        if i == 0 or i == len(self.times):
            return None
        a, b = read(self.rows[i - 1]), read(self.rows[i])
        if a is None or b is None:
            return None
        gap = self.times[i] - self.times[i - 1]
        share = (t - self.times[i - 1]) / gap if gap > 0 else 0.0
        return [x + (y - x) * share for x, y in zip(a, b)]

    def is_dead(self, t):
        i = min(bisect.bisect_right(self.times, t), len(self.rows) - 1)
        return self.rows[i]["dead"]

    # (time, who has it after: 0 for nobody, kind) of every catch and release.
    def touches(self):
        for a, b in zip(self.rows, self.rows[1:]):
            if a["dead"] or b["dead"] or a["c"] == b["c"]:
                continue
            yield b["t"], b["c"], "catch" if b["c"] else "release"


def blade_off_body(peer):
    def read(row):
        s = row["s"].get(peer)
        return [s[2] - s[0], s[3] - s[1]] if s else None
    return read


def main():
    host = Host(sys.argv[1])
    # The pair shares a machine, so its wall clock tells the frames drawn before the
    # client's clock settled from the rest.
    to_host = statistics.median(r["u"] - r["t"] for r in host.rows)
    seen = [r for r in rows(sys.argv[2])
            if abs(r["t"] - r["lead"] / 1000.0 - (r["u"] - to_host)) < 0.05]
    if not seen:
        sys.exit("no client frames on the host's clock")
    times = [r["t"] for r in seen]
    print("link: rtt %.0f ms, lead %.0f ms, interpolation %.0f ms" % tuple(
        statistics.median(r[k] for r in seen) for k in ("rtt", "lead", "interp")))

    def puck(row):
        return [row["p"][0], row["p"][2]]

    off = []
    sticks = []
    for r in seen:
        truth = None if host.is_dead(r["t"]) else host.at(r["t"], puck)
        off.append(None if truth is None else math.dist(truth, puck(r)))
        if truth is None:
            continue
        for peer in r["s"]:
            if int(peer) < 10000:
                continue  # the two seats; bots are numbered from 10000
            blade = host.at(r["t"], blade_off_body(peer))
            if blade is not None:
                sticks.append(math.dist(blade, blade_off_body(peer)(r)))

    late = {"catch": [], "release": []}
    worst = {"catch": [], "release": []}
    for t, who, kind in host.touches():
        near = range(bisect.bisect_left(times, t - 0.1), bisect.bisect_right(times, t + 0.5))
        drawn = [i for i in near if i > 0 and seen[i]["c"] == who != seen[i - 1]["c"]]
        if drawn:
            late[kind].append((times[drawn[0]] - t) * 1000.0)
        after = [off[i] for i in near if t <= times[i] <= t + 0.3 and off[i] is not None]
        if after:
            worst[kind].append(max(after))
    for kind, label in (("catch", "catches"), ("release", "releases")):
        print(f"{label} ({len(worst[kind])}): drawn late by {spread(late[kind], 'ms', 0)}; "
              f"puck off by {spread(worst[kind], 'm', 2)}")
    print(f"puck, all live play: off by {spread([o for o in off if o is not None], 'm', 2)}")
    print(f"others' sticks: off by {spread(sticks, 'm', 2)}")


if __name__ == "__main__":
    main()
