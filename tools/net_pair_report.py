#!/usr/bin/env python3
"""Joins the two traces of a staged stick touch (tools/net_pair_runner.gd).

    net_pair_report.py host.jsonl client.jsonl

Every row carries the host-timeline instant its side shows: the host its present,
the client the instant it draws its own body and predicts the loose puck for
(host present plus its input lead). So the two are compared at the same stamp,
and a difference is what the player sees against his own stick.

Per trial it prints what each side made of the touch (caught, or the puck's turn
off the blade), how much later the client showed it, how far the client's puck
sat from the host's as it reached the blade and after, and the client's largest
single-frame jump beyond the puck's own travel.

A poke run prints, per grant of the puck to the host's skater, how late the client
showed the carry and then the strip, how many strips it drew and took back, and
how many of the client's poke claims
the host held up or refused: a refused one is a strip a predicting client would
have shown and taken back. A check run prints, per check the host
called, when the client's own body felt it and when it heard the host's call
(both against the instant the host called it, which is when the claim reached
it), and how far apart the two sides had the victim afterwards. A track run
prints, per pattern the host's skater skated, how far the client drew him from
where the host had him.
"""
import bisect
import json
import math
import sys

TURN_DEG = 12.0      # a heading change this large is a touch
MIN_SPEED = 0.5      # below it a heading means nothing
AFTER_S = 0.5        # how long after the touch the gap is measured
ARRIVING_S = 0.1     # and how long before it
STAGE_MARGIN_S = 0.1  # the client hears of a restage a link's delay early on its own stamp
CONTACT_RUN_S = 0.4   # contacts nearer than this are one check's
CLAIM_EARLY_S = 0.03  # a strip this far ahead of a claim's stamp is still that claim's
GRANT_SETTLE_S = 0.2  # the client's puck is still where it lay for this long after a grant
TAKEN_BACK_S = 0.6    # a predicted strip is given up within this
CLAIM_LAND_S = 0.3    # and one this long after it: the lead, the queue and a retransmit
CHECK_MATCH_S = 0.5  # a check felt this near the host's call is the same check
EXIT_FROM_S = 0.15   # the exit heading is read over this stretch after the turn
EXIT_TO_S = 0.35
PAUSE_WINDOW_S = 2.0  # the stretch each side of a staged pause that is compared


# What the client's own session telemetry counted over the whole run.
TELEMETRY = [
    ("pins", "provisional_pins_total", "%.0f"),
    ("confirmed", "provisional_confirmed_total", "%.0f"),
    ("timed out", "provisional_timeouts_total", "%.0f"),
    ("puck hard snaps", "puck_hard_snaps_total", "%.0f"),
    ("puck residual max", "puck_predict_residual_m_max", "%.2f m"),
    ("reconciles/s", "reconcile_per_sec_avg", "%.1f"),
    ("reconcile max", "reconcile_mag_m_max", "%.2f m"),
]


# And what the host counted of his claims.
HOST_TELEMETRY = [
    ("pickup claims", "pickup_claims_total", "%.0f"),
    ("missed", "pickup_claim_misses_total", "%.0f"),
    ("resolved as deflects", "pickup_claim_deflects_total", "%.0f"),
    ("stamp rejects", "claim_stamp_rejects_total", "%.0f"),
    ("poke claims that reached the geometry test", "poke_claims_total", "%.0f"),
    ("missed", "poke_claim_misses_total", "%.0f"),
]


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


def worst_backstep(client_rows, t0, t1):
    """Largest frame-to-frame move against the way the puck was going at t0."""
    rows = [r for r in client_rows if t0 <= r["t"] <= t1]
    if len(rows) < 3:
        return 0.0
    dx, dz = rows[2]["x"] - rows[0]["x"], rows[2]["z"] - rows[0]["z"]
    n = math.hypot(dx, dz) or 1.0
    return max(0.0, *(-((b["x"] - a["x"]) * dx + (b["z"] - a["z"]) * dz) / n
                      for a, b in zip(rows, rows[1:])))


def first_after(rows, t, test):
    return next((r["t"] for r in rows if r["t"] >= t and test(r)), None)


def ms(v):
    return "-" if v is None else "%.0f" % (v * 1000.0)


def pokes(host_rows, host_events, client_rows):
    """A carrier stripped: when the client showed the puck leave his stick."""
    host = Track(host_rows)
    grants = [e for e in host_events if e["ev"] == "grant"]
    strips = [e["t"] for e in host_events if e["ev"] == "poke" and e.get("client", True)]
    claims = judge_claims(host_events, strips)
    left = [b["t"] for a, b in zip(client_rows, client_rows[1:]) if a["c"] == 2 and b["c"] != 2]
    taken_back = sum(1 for t in left if drawn_and_taken_back(host_rows, client_rows, t))
    print("| trial | host | claims, held up / refused | client saw the carry (ms late) "
          "| client saw the strip (ms late) | gap after, mean/max (cm) |")
    print("|---|---|---|---|---|---|")
    lates = []
    for i, grant in enumerate(grants):
        until = grants[i + 1]["t"] if i + 1 < len(grants) else grant["t"] + 6.0
        strip = next((t for t in strips if grant["t"] <= t < until), None)
        saw_carry = first_after(client_rows, grant["t"] - 0.1, lambda r: r["c"] == 2)
        saw_strip = None
        if strip is not None:
            # The time it left his stick nearest the host's strip: a client that
            # predicts may have drawn an earlier one and taken it back.
            saw_strip = min((t for t in left if grant["t"] <= t < until),
                            key=lambda t: abs(t - strip), default=None)
            if saw_strip is not None:
                lates.append(saw_strip - strip)
        after = max(strip or grant["t"], saw_strip or 0.0) + 0.05
        out_mean, out_max = gap(host, [r for r in client_rows if r["t"] < until],
                                after, after + AFTER_S)
        mine = [v for t, v in claims if grant["t"] <= t < until]
        print("| %d | %s | %d / %d | %s | %s | %s / %s |" % (
            i, "poked" if strip is not None else passed_at(host_events, grant["t"], until),
            mine.count("held"), mine.count("refused"),
            ms(None if saw_carry is None else saw_carry - grant["t"]),
            ms(None if saw_strip is None else saw_strip - strip), cm(out_mean), cm(out_max)))
    print()
    if lates:
        lates.sort()
        print("strips seen %d/%d; client late median %.0f ms, worst %.0f ms" % (
            len(lates), sum(1 for g in grants if any(g["t"] <= t for t in strips)),
            lates[len(lates) // 2] * 1000.0, lates[-1] * 1000.0))
    unclaimed = sum(1 for strip in strips if not any(
        strip - CLAIM_LAND_S <= t <= strip + CLAIM_EARLY_S for t, _ in claims))
    if unclaimed:
        print("%d strips the host made with no claim for them" % unclaimed)
    if taken_back:
        print("%d strips the client drew and took back" % taken_back)
    verdicts = [v for _, v in claims]
    held, refused = verdicts.count("held"), verdicts.count("refused")
    if held + refused:
        print("claims that reached the host: %d held up, %d refused (%.0f%% a predicted strip "
              "would have taken back), %d more sent after the strip had landed" % (
                  held, refused, 100.0 * refused / (held + refused), verdicts.count("after")))


def drawn_and_taken_back(host_rows, client_rows, t):
    """Whether the puck the client drew leaving the carrier's stick at `t` was back
    on it soon after, the host having had him carry it throughout."""
    back = first_after(client_rows, t, lambda r: r["c"] == 2)
    if back is None or back - t > TAKEN_BACK_S:
        return False
    return all(r["c"] == 2 for r in host_rows if t - TAKEN_BACK_S / 2 <= r["t"] <= back)


def passed_at(host_events, t0, t1):
    at = next((e["at"] for e in host_events if e["ev"] == "pass" and t0 <= e["t"] < t1), None)
    return "kept it" if at is None else "passed it off at %.2f m" % at


def judge_claims(host_events, strips):
    """Each claim by its stamp: `held` if the host stripped the puck for it,
    `after` if it was stamped once a strip it had not heard of had landed (a
    client predicting its strip would not have sent it), `refused` otherwise.
    A claim stamped as the puck was handed over is the staging's, not a poke:
    the client hears of the carry before its puck has left where it lay."""
    grants = [e["t"] for e in host_events if e["ev"] == "grant"]
    stamps = sorted(e["stamp"] for e in host_events if e["ev"] == "claim"
                    and not any(0.0 <= e["stamp"] - g < GRANT_SETTLE_S for g in grants[1:]))
    held = set()
    for strip in strips:
        owners = [s for s in stamps if strip - CLAIM_LAND_S <= s <= strip + CLAIM_EARLY_S]
        if owners:
            held.add(owners[-1])
    out = []
    for stamp in stamps:
        granted = max((g for g in grants if g <= stamp), default=0.0)
        landed = any(granted <= strip < stamp - CLAIM_EARLY_S for strip in strips)
        out.append((stamp, "held" if stamp in held else ("after" if landed else "refused")))
    return out


def nearest(times, t, within):
    best = min(times, key=lambda x: abs(x["t"] - t), default=None)
    return best if best is not None and abs(best["t"] - t) <= within else None


def checks(host_rows, host_events, client_rows, client_events):
    """A body check: the client's own prediction of it against the host's call."""
    landed = [e for e in host_events if e["ev"] == "check"]
    # The local body reports a contact on every tick the two touch: one check is
    # the run of them, timed at its first and as hard as its hardest.
    felt = []
    last_t = -1e9
    for e in client_events:
        if e["ev"] != "check_felt":
            continue
        if e["t"] - last_t > CONTACT_RUN_S:
            felt.append(dict(e))
        else:
            felt[-1]["force"] = max(felt[-1]["force"], e["force"])
        last_t = e["t"]
    heard = [e for e in client_events if e["ev"] == "check_heard"]
    cued = [e for e in client_events if e["ev"] == "check_cued"]
    track = {"t": [r["t"] for r in host_rows], "rows": host_rows}
    print("| check | host force | client felt it (ms late) | felt force | host's call heard (ms late) "
          "| sound and burst (ms late) | victim apart after, mean/max (cm) |")
    print("|---|---|---|---|---|---|---|")
    matched = set()
    offsets = []
    cue_offsets = []
    cue_ids = set()
    for i, hit in enumerate(landed):
        mine = nearest(felt, hit["t"], CHECK_MATCH_S)
        call = nearest(heard, hit["t"], CHECK_MATCH_S)
        if mine is not None:
            matched.add(id(mine))
            offsets.append(mine["t"] - hit["t"])
        dists = []
        for r in client_rows:
            if hit["t"] + 0.05 <= r["t"] <= hit["t"] + 0.05 + AFTER_S:
                j = bisect.bisect_left(track["t"], r["t"])
                if 0 < j < len(host_rows):
                    h = host_rows[j]
                    dists.append(math.hypot(r["ox"] - h["ox"], r["oz"] - h["oz"]))
        cue = nearest(cued, hit["t"], CHECK_MATCH_S)
        if cue is not None:
            cue_offsets.append(cue["t"] - hit["t"])
            cue_ids.add(id(cue))
        print("| %d | %.1f | %s | %s | %s | %s | %s / %s |" % (
            i, hit["force"], ms(None if mine is None else mine["t"] - hit["t"]),
            "-" if mine is None else "%.1f" % mine["force"],
            ms(None if call is None else call["t"] - hit["t"]),
            ms(None if cue is None else cue["t"] - hit["t"]),
            cm(sum(dists) / len(dists) if dists else None), cm(max(dists) if dists else None)))
    print()
    others = [e["force"] for e in felt if id(e) not in matched]
    line = "host called %d; the client felt %d of them" % (len(landed), len(matched))
    if others:
        line += ", and %d contacts the host called nothing for (hardest %.1f)" % (
            len(others), max(others))
    if offsets:
        offsets.sort()
        line += "; felt median %.0f ms late" % (offsets[len(offsets) // 2] * 1000.0)
    print(line)
    if cue_offsets:
        cue_offsets.sort()
        print("sound and burst: %d cued, median %.0f ms late, worst %.0f ms; %d the host called nothing for"
              % (len(cued), cue_offsets[len(cue_offsets) // 2] * 1000.0,
                 max(cue_offsets, key=abs) * 1000.0, len(cued) - len(cue_ids)))


def track(host_rows, steps, client_rows, who):
    """A skater on the client against where the host had him at the same stamp,
    by the pattern he skated: how far off, and how much of it lies along his
    travel (negative: behind) and across it. `who`: "o" the host's skater as
    the client draws him, "p" the client's own as it predicts him."""
    ts = [r["t"] for r in host_rows]
    kx, kz = who + "x", who + "z"
    print("| pattern | off, mean (cm) | p95 | worst | along, mean | across, mean abs |")
    print("|---|---|---|---|---|---|")
    everything = []
    for step, after in zip(steps, steps[1:]):
        offs, alongs, acrosses = [], [], []
        for row in client_rows:
            if not step["t"] + 0.5 <= row["t"] < after["t"]:
                continue
            i = bisect.bisect_left(ts, row["t"])
            if i < 3 or i >= len(ts):
                continue
            a, b = host_rows[i - 1], host_rows[i]
            f = (row["t"] - a["t"]) / max(b["t"] - a["t"], 1e-6)
            hx, hz = a[kx] + (b[kx] - a[kx]) * f, a[kz] + (b[kz] - a[kz]) * f
            dx, dz = row[kx] - hx, row[kz] - hz
            offs.append(math.hypot(dx, dz))
            back = host_rows[i - 3]
            vx, vz = b[kx] - back[kx], b[kz] - back[kz]
            pace = math.hypot(vx, vz) / max(b["t"] - back["t"], 1e-6)
            if pace > 1.0:
                ux, uz = vx / math.hypot(vx, vz), vz / math.hypot(vx, vz)
                alongs.append(dx * ux + dz * uz)
                acrosses.append(abs(-dx * uz + dz * ux))
        if not offs:
            continue
        everything += offs
        offs.sort()
        print("| %s | %.1f | %.1f | %.1f | %s | %s |" % (
            step["name"], 100 * sum(offs) / len(offs), 100 * offs[int(len(offs) * 0.95)],
            100 * offs[-1],
            "%+.1f" % (100 * sum(alongs) / len(alongs)) if alongs else "-",
            "%.1f" % (100 * sum(acrosses) / len(acrosses)) if acrosses else "-"))
    if everything:
        everything.sort()
        print()
        print("track: mean %.1f cm, p95 %.1f cm, worst %.1f cm" % (
            100 * sum(everything) / len(everything),
            100 * everything[int(len(everything) * 0.95)], 100 * everything[-1]))


def release(rows, t0, t1):
    """When the client's skater let the puck go between t0 and t1, and the
    puck's velocity just after, on this side."""
    held = False
    for i, r in enumerate(rows):
        if r["t"] < t0:
            continue
        if r["t"] > t1:
            break
        if r["c"] == 1:
            held = True
        elif held:
            a = next((q for q in rows[i:] if q["t"] >= r["t"] + 0.05), None)
            b = next((q for q in rows[i:] if q["t"] >= r["t"] + 0.20), None)
            if a is None or b is None:
                return r["t"], None
            dt = b["t"] - a["t"]
            return r["t"], ((b["x"] - a["x"]) / dt, (b["z"] - a["z"]) / dt)
    return None, None


def fired_shot(events, t0, t1):
    """The shot this side's sim let go between t0 and t1: (heading in degrees, power)."""
    e = next((e for e in events if e["ev"] == "release" and t0 <= e["t"] <= t1), None)
    return None if e is None else (math.degrees(math.atan2(e["z"], e["x"])), e["power"])


def shots(host_rows, host_events, client_rows, client_events):
    """Per grant: the release on each side, how much later the client drew it,
    how far apart the two shots fired were and the two exits as drawn, the gap between the two pucks in flight
    and the client's worst single-frame jump."""
    grants = [e for e in host_events if e["ev"] == "grant"]
    host = Track(host_rows)
    print("| trial | host let go after (s) | client late (ms) | shot apart (deg, m/s) | drawn exit apart (deg) | pace, host / client (m/s) "
          "| gap in flight, mean/max (cm) | worst jump (cm) |")
    print("|---|---|---|---|---|---|---|---|")
    lates, fired = [], 0
    for i, g in enumerate(grants):
        t1 = grants[i + 1]["t"] - STAGE_MARGIN_S if i + 1 < len(grants) else g["t"] + 4.0
        h_t, h_v = release(host_rows, g["t"], t1)
        c_t, c_v = release(client_rows, g["t"], t1)
        if h_t is None:
            print("| %d | never | %s | - | - | - | - | - |" % (i, "-" if c_t is None else "drew one"))
            continue
        fired += 1
        late = None if c_t is None else (c_t - h_t) * 1000.0
        if late is not None:
            lates.append(late)
        h_shot, c_shot = fired_shot(host_events, g["t"], t1), fired_shot(client_events, g["t"], t1)
        shot = "-"
        if h_shot is not None and c_shot is not None:
            shot = "%.1f, %.1f" % (abs((c_shot[0] - h_shot[0] + 180.0) % 360.0 - 180.0),
                                   abs(c_shot[1] - h_shot[1]))
        apart, paces = "-", "-"
        if h_v is not None and c_v is not None:
            hd = math.degrees(math.atan2(h_v[1], h_v[0]))
            cd = math.degrees(math.atan2(c_v[1], c_v[0]))
            apart = "%.1f" % abs((cd - hd + 180.0) % 360.0 - 180.0)
            paces = "%.1f / %.1f" % (math.hypot(*h_v), math.hypot(*c_v))
        after = max(h_t, c_t or h_t) + 0.03
        mean, worst = gap(host, client_rows, after, min(after + 1.0, t1))
        pace = math.hypot(*h_v) if h_v is not None else 20.0
        jump = worst_jump(client_rows, g["t"] + GRANT_SETTLE_S, min(after + 1.0, t1), pace)
        print("| %d | %.2f | %s | %s | %s | %s | %s / %s | %s |" % (
            i, h_t - g["t"], "-" if late is None else "%.0f" % late, shot, apart, paces,
            cm(mean), cm(worst), cm(max(jump, 0.0))))
    print()
    if lates:
        lates.sort()
        print("agreed %d/%d; client late median %.0f ms, worst %.0f ms" % (
            len(lates), fired, lates[len(lates) // 2], max(lates, key=abs)))
    else:
        print("agreed 0/%d" % fired)


def one_timers(host_events, client_rows, client_events):
    """Per feed: the swing on each side, the furthest the client's drawn puck went
    back the way it came by the frame it was shot, and its worst jump after."""
    feeds = [e for e in host_events if e["ev"] == "feed"]
    print("| trial | host shot after (s) | client late (ms) | pace, host / client (m/s) "
          "| furthest back up the feed at the shot (cm) | worst jump after it (cm) |")
    print("|---|---|---|---|---|---|")
    agreed = 0
    for i, f in enumerate(feeds):
        t1 = feeds[i + 1]["t"] - STAGE_MARGIN_S if i + 1 < len(feeds) else f["t"] + 4.0
        h, c = (next((e for e in evs if e["ev"] == "swing" and f["t"] < e["t"] < t1), None)
                for evs in (host_events, client_events))
        if h is None or c is None:
            print("| %d | %s | %s | - | - | - |" % (
                i, "never" if h is None else "%.2f" % (h["t"] - f["t"]),
                "never" if c is None else "drew one"))
            continue
        agreed += 1
        into = worst_backstep(client_rows, f["t"] + 0.2, c["t"] + 0.02)
        after = worst_jump(client_rows, c["t"], c["t"] + 0.4, c["power"])
        print("| %d | %.2f | %.0f | %.1f / %.1f | %s | %s |" % (
            i, h["t"] - f["t"], (c["t"] - h["t"]) * 1000.0, h["power"], c["power"],
            cm(max(into, 0.0)), cm(max(after, 0.0))))
    print()
    print("agreed %d/%d" % (agreed, len(feeds)))


def goalie(host_rows, client_rows):
    """The far goalie as the client draws him against the host's, over the run."""
    if not host_rows or "gx" not in host_rows[0] or not client_rows or "gx" not in client_rows[0]:
        return
    ts = [r["t"] for r in host_rows]
    offs, moved = [], 0.0
    for a, b in zip(host_rows, host_rows[1:]):
        moved += math.hypot(b["gx"] - a["gx"], b["gz"] - a["gz"])
    for row in client_rows:
        i = bisect.bisect_left(ts, row["t"])
        if i < 1 or i >= len(ts):
            continue
        a, b = host_rows[i - 1], host_rows[i]
        f = (row["t"] - a["t"]) / max(b["t"] - a["t"], 1e-6)
        offs.append(math.hypot(row["gx"] - (a["gx"] + (b["gx"] - a["gx"]) * f),
                               row["gz"] - (a["gz"] + (b["gz"] - a["gz"]) * f)))
    if offs:
        offs.sort()
        print("goalie: drawn off the host's by mean %.1f cm, p95 %.1f cm, worst %.1f cm "
              "(he moved %.1f m in all)" % (
                  100 * sum(offs) / len(offs), 100 * offs[int(len(offs) * 0.95)],
                  100 * offs[-1], moved))


def clock_errors(start, host_events, client_events):
    """(unix, ms) for each of the client's clock samples: its estimate of the
    host's clock against the true one. Both processes read one machine's wall
    clock, so the host's is known, less whatever the host has spent paused."""
    samples = [e for e in client_events if e["ev"] == "clock" and e["host"] > 0.0]
    if "epoch" not in start:
        return [], []
    pauses = [e["unix"] for e in host_events if e["ev"] == "pause"]
    resumes = [e["unix"] for e in host_events if e["ev"] == "resume"]

    def held(unix):
        return sum(min(unix, r) - p for p, r in zip(pauses, resumes) if unix > p)

    return samples, [(e["host"] - (e["unix"] - start["epoch"] - held(e["unix"]))) * 1000.0
                     for e in samples]


def pause(start, host_rows, host_events, client_rows, client_events):
    """A staged pause: the client's clock and its own skater against the host's,
    in the stretch before the pause and the one after the resume."""
    stops = [e for e in host_events if e["ev"] == "pause"]
    goes = [e for e in host_events if e["ev"] == "resume"]
    froze = [e for e in client_events if e["ev"] == "paused"]
    thawed = [e for e in client_events if e["ev"] == "resumed"]
    if not stops or not goes or not froze or not thawed:
        print("pause: the two sides did not both pause and resume")
        return
    print("pause: the host held %.2f s, the client %.2f s (the client froze %.0f ms "
          "after the host and resumed %.0f ms after)" % (
              goes[0]["unix"] - stops[0]["unix"], thawed[0]["unix"] - froze[0]["unix"],
              (froze[0]["unix"] - stops[0]["unix"]) * 1000.0,
              (thawed[0]["unix"] - goes[0]["unix"]) * 1000.0))
    samples, errs = clock_errors(start, host_events, client_events)
    before = [x for e, x in zip(samples, errs) if stops[0]["unix"] - PAUSE_WINDOW_S <= e["unix"] < stops[0]["unix"]]
    after = [x for e, x in zip(samples, errs) if goes[0]["unix"] < e["unix"] <= goes[0]["unix"] + PAUSE_WINDOW_S]
    if before and after:
        print("pause: the client's host time off by mean %.1f ms before, %.1f ms after "
              "(first after: %.1f ms, worst %.1f ms)" % (
                  sum(before) / len(before), sum(after) / len(after), after[0],
                  max(after, key=abs)))
    ts = [r["t"] for r in host_rows]
    at = stops[0]["t"]
    for label, t0, t1 in (("before", at - PAUSE_WINDOW_S, at - 0.2),
                          ("after", at + 0.2, at + PAUSE_WINDOW_S)):
        offs = []
        for row in client_rows:
            i = bisect.bisect_left(ts, row["t"])
            if not t0 <= row["t"] < t1 or i <= 0 or i >= len(ts):
                continue
            a, b = host_rows[i - 1], host_rows[i]
            k = (row["t"] - a["t"]) / max(b["t"] - a["t"], 1e-6)
            offs.append(math.hypot(row["px"] - (a["px"] + (b["px"] - a["px"]) * k),
                                   row["pz"] - (a["pz"] + (b["pz"] - a["pz"]) * k)))
        if offs:
            print("pause: his own skater off the host's by mean %.1f cm, worst %.1f cm %s" % (
                100 * sum(offs) / len(offs), 100 * max(offs), label))


def clock(start, host_events, client_events):
    samples, errs = clock_errors(start, host_events, client_events)
    if not samples:
        return
    half = [e["rtt_ms"] for e in samples]
    leads = [e["lead_ms"] for e in samples]
    print("clock: the client's host time off by mean %.1f ms, from %.1f to %.1f; "
          "round trips %.0f to %.0f ms, lead %.0f to %.0f ms" % (
              sum(errs) / len(errs), min(errs), max(errs), min(half), max(half),
              min(leads), max(leads)))


def cm(v):
    return "-" if v is None else "%.0f" % (v * 100.0)


def main():
    host_rows, host_events = load(sys.argv[1])
    client_rows, client_events = load(sys.argv[2])
    start = next(e for e in host_events if e["ev"] == "start")
    end = next((e for e in client_events if e["ev"] == "end"), {})
    launches = [e for e in host_events if e["ev"] == "launch"]
    stages = [e for e in host_events if e["ev"] == "stage"]
    host = Track(host_rows)
    print()
    lead_ms = end.get("lead_ms", float("nan"))
    print("### %s, latency preset %d: round trip %.0f ms, lead %.0f ms" % (
        start["scenario"], start["latency"], end.get("rtt_ms", float("nan")), lead_ms))
    print()
    kind = "touch"
    if start["scenario"] in ("shot", "slap"):
        kind = "shot"
        shots(host_rows, host_events, client_rows, client_events)
        goalie(host_rows, client_rows)
    elif start["scenario"].startswith("onetimer"):
        kind = "onetimer"
        one_timers(host_events, client_rows, client_events)
    elif any(e["ev"] == "grant" for e in host_events):
        kind = "poke"
        pokes(host_rows, host_events, client_rows)
    elif start["scenario"] == "check":
        kind = "check"
        checks(host_rows, host_events, client_rows, client_events)
    elif start["scenario"] == "track":
        kind = "track"
        print("drawn %.0f ms past the newest snapshot's base (interpolation delay %.0f ms + lead)" % (
            end.get("interp_ms", float("nan")) + end.get("lead_ms", float("nan")),
            end.get("interp_ms", float("nan"))))
        print()
        track(host_rows, [e for e in host_events if e["ev"] == "pattern"], client_rows, "o")
    elif start["scenario"] in ("self", "pause"):
        kind = "self"
        steps = [e for e in client_events if e["ev"] == "pattern"]
        track(host_rows, steps + [{"t": client_rows[-1]["t"], "name": ""}], client_rows, "p")
        if start["scenario"] == "pause":
            pause(start, host_rows, host_events, client_rows, client_events)
    if kind == "touch":
        print("| trial | host | client | client late (ms) | gap at the blade, mean/max (cm) "
              "| gap after, mean/max (cm) | exit apart (deg) | worst jump (cm) |")
        print("|---|---|---|---|---|---|---|---|")
        lates, agreed = [], 0
        for i, launch in enumerate(launches):
            # The trial is over when the host next restages the puck.
            t_end = min([s["t"] for s in stages if s["t"] > launch["t"]],
                        default=launch["t"] + 2.0) - STAGE_MARGIN_S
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
            in_mean, in_max = gap(host, cs, max(launch["t"], contact - ARRIVING_S), contact - 0.01)
            after_from = max(contact, c_t or contact) + 0.05
            out_mean, out_max = gap(host, cs, after_from, min(after_from + AFTER_S, t_end))
            apart = "-"
            if h_head is not None and c_head is not None:
                apart = "%.0f" % abs((c_head - h_head + 180.0) % 360.0 - 180.0)
            jump = worst_jump(cs, launch["t"], min(after_from + AFTER_S, t_end), launch["speed"])
            print("| %d | %s | %s | %s | %s / %s | %s / %s | %s | %s |" % (
                i, h_kind, c_kind, "-" if late is None else "%.0f" % late,
                cm(in_mean), cm(in_max), cm(out_mean), cm(out_max), apart, cm(max(jump, 0.0))))
        print()
        if lates:
            lates.sort()
            median = lates[len(lates) // 2]
            print("agreed %d/%d; client late median %.0f ms, worst %.0f ms" % (
                agreed, len(launches), median, lates[-1]))
        else:
            print("agreed %d/%d" % (agreed, len(launches)))
    clock(start, host_events, client_events)
    host_end = next((e for e in host_events if e["ev"] == "end"), {})
    for side, counted, keys in (("client", end.get("telemetry", {}), TELEMETRY),
                                ("host", host_end.get("telemetry", {}), HOST_TELEMETRY)):
        if counted:
            print("%s: " % side + ", ".join("%s %s" % (label, fmt % counted.get(key, 0.0))
                                            for label, key, fmt in keys))


if __name__ == "__main__":
    main()
