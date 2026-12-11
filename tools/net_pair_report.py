#!/usr/bin/env python3
"""Joins the two traces of a staged stick touch (tools/net_pair_runner.gd).

    net_pair_report.py host.jsonl client.jsonl

Every row carries the host-timeline instant its side shows: the host its present,
the client the instant it draws its own body for (host present plus its input
lead). So the two are compared at the same stamp, and a difference is what the
player sees against his own stick. The client draws a loose puck for host
present, so a puck at v m/s sits v x lead behind by design; the header gives the
lead and the summary takes it off.

Per trial it prints what each side made of the touch (caught, or the puck's turn
off the blade), how much later the client showed it, how far the client's puck
sat from the host's on the way in and after, and the client's largest
single-frame jump beyond the puck's own travel.
"""
import bisect
import json
import math
import sys

TURN_DEG = 12.0      # a heading change this large is a touch
MIN_SPEED = 0.5      # below it a heading means nothing
AFTER_S = 0.5        # how long after the touch the gap is measured
EXIT_FROM_S = 0.15   # the exit heading is read over this stretch after the turn
EXIT_TO_S = 0.35


def load(path):
    rows, events = [], []
    with open(path) as f:
        for line in f:
            d = json.loads(line)
            (events if "ev" in d else rows).append(d)
    return rows, events


def velocities(rows):
    """(t, vx, vz) between successive distinct samples."""
    out = []
    prev = rows[0]
    for r in rows[1:]:
        dt = r["t"] - prev["t"]
        if dt <= 1e-4 or (r["x"] == prev["x"] and r["z"] == prev["z"] and dt < 0.03):
            continue
        out.append((r["t"], (r["x"] - prev["x"]) / dt, (r["z"] - prev["z"]) / dt, dt))
        prev = r
    return out


def heading_after(rows, t):
    """Where the puck is going once the turn is whole and any easing is spent."""
    a = next((r for r in rows if r["t"] >= t + EXIT_FROM_S), None)
    b = next((r for r in rows if r["t"] >= t + EXIT_TO_S), None)
    if a is None or b is None:
        return None
    return math.degrees(math.atan2(b["z"] - a["z"], b["x"] - a["x"]))


def touch(rows, launch):
    """(kind, t, exit heading in degrees or None) for the first touch after launch."""
    rows = [r for r in rows if r["t"] >= launch["t"] - 0.02]
    vels = velocities(rows)
    turn_t, heading = None, None
    moving = False
    for i, (t, vx, vz, _dt) in enumerate(vels):
        speed = math.hypot(vx, vz)
        if speed < MIN_SPEED:
            if moving:
                turn_t, heading = t, None
                break
            continue
        along = (vx * launch["dx"] + vz * launch["dz"]) / speed
        if not moving:
            moving = along > 0.9
            continue
        if math.degrees(math.acos(max(-1.0, min(1.0, along)))) > TURN_DEG:
            turn_t = t
            heading = heading_after(rows, t)
            break
    caught_t = next((r["t"] for r in rows if r["c"] == 1), None)
    if caught_t is not None and (turn_t is None or caught_t <= turn_t + 0.25):
        return "caught", min(caught_t, turn_t) if turn_t is not None else caught_t, None
    if turn_t is not None:
        return "off the blade", turn_t, heading
    return "missed", None, None


class Track:
    def __init__(self, rows):
        self.t = [r["t"] for r in rows]
        self.rows = rows

    def at(self, t):
        i = bisect.bisect_left(self.t, t)
        if i <= 0 or i >= len(self.t):
            return None
        a, b = self.rows[i - 1], self.rows[i]
        k = (t - a["t"]) / max(b["t"] - a["t"], 1e-6)
        return (a["x"] + (b["x"] - a["x"]) * k, a["z"] + (b["z"] - a["z"]) * k)


def gap(host, client_rows, t0, t1):
    dists = []
    for r in client_rows:
        if t0 <= r["t"] <= t1:
            h = host.at(r["t"])
            if h is not None:
                dists.append(math.hypot(r["x"] - h[0], r["z"] - h[1]))
    if not dists:
        return None, None
    return sum(dists) / len(dists), max(dists)


def worst_jump(client_rows, t0, t1, speed):
    """Largest frame-to-frame move beyond what the puck's pace covers."""
    worst = 0.0
    rows = [r for r in client_rows if t0 <= r["t"] <= t1]
    for a, b in zip(rows, rows[1:]):
        dt = b["t"] - a["t"]
        step = math.hypot(b["x"] - a["x"], b["z"] - a["z"])
        # A frame with no snapshot holds the puck, so the next one covers two.
        worst = max(worst, step - speed * max(dt, 1.0 / 30.0))
    return worst


def cm(v):
    return "-" if v is None else "%.0f" % (v * 100.0)


def main():
    host_rows, host_events = load(sys.argv[1])
    client_rows, client_events = load(sys.argv[2])
    start = next(e for e in host_events if e["ev"] == "start")
    end = next((e for e in client_events if e["ev"] == "end"), {})
    launches = [e for e in host_events if e["ev"] == "launch"]
    host = Track(host_rows)
    print()
    lead_ms = end.get("lead_ms", float("nan"))
    print("### %s, latency preset %d: round trip %.0f ms, lead %.0f ms" % (
        start["scenario"], start["latency"], end.get("rtt_ms", float("nan")), lead_ms))
    print()
    print("| trial | host | client | client late (ms) | gap in, mean/max (cm) "
          "| gap after, mean/max (cm) | exit apart (deg) | worst jump (cm) |")
    print("|---|---|---|---|---|---|---|---|")
    lates, agreed = [], 0
    for i, launch in enumerate(launches):
        t_end = launches[i + 1]["t"] - 0.7 if i + 1 < len(launches) else launch["t"] + 1.9
        hs = [r for r in host_rows if r["t"] <= t_end]
        cs = [r for r in client_rows if r["t"] <= t_end]
        h_kind, h_t, h_head = touch(hs, launch)
        c_kind, c_t, c_head = touch(cs, launch)
        agreed += h_kind == c_kind
        late = None
        if h_t is not None and c_t is not None:
            late = (c_t - h_t) * 1000.0
            lates.append(late)
        contact = h_t if h_t is not None else launch["t"] + 1.0
        in_mean, in_max = gap(host, cs, launch["t"], contact - 0.02)
        after_from = max(contact, c_t or contact) + 0.05
        out_mean, out_max = gap(host, cs, after_from, after_from + AFTER_S)
        apart = "-"
        if h_head is not None and c_head is not None:
            apart = "%.0f" % abs((c_head - h_head + 180.0) % 360.0 - 180.0)
        jump = worst_jump(cs, launch["t"], after_from + AFTER_S, launch["speed"])
        print("| %d | %s | %s | %s | %s / %s | %s / %s | %s | %s |" % (
            i, h_kind, c_kind, "-" if late is None else "%.0f" % late,
            cm(in_mean), cm(in_max), cm(out_mean), cm(out_max), apart, cm(max(jump, 0.0))))
    print()
    if lates:
        lates.sort()
        median = lates[len(lates) // 2]
        print("agreed %d/%d; client late median %.0f ms (%.0f past its lead), worst %.0f ms" % (
            agreed, len(launches), median, median - lead_ms, lates[-1]))
    else:
        print("agreed %d/%d" % (agreed, len(launches)))


if __name__ == "__main__":
    main()
