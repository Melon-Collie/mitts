#!/usr/bin/env python3
"""Play a Mitts match against bots, one command at a time.

Two ways in, over the same tools:

  python3 tools/claude_play_mcp.py                    an MCP server on stdio
  python3 tools/claude_play_mcp.py call <tool> [json] one tool call, printed
  python3 tools/claude_play_mcp.py tools              the tools and their arguments

Both drive tools/claude_play.gd: a headless Godot playing an offline match in
which one skater takes its input from a loopback socket and the sim stands
still between commands. The MCP server owns that process and stops it on exit;
`call` leaves it running between calls (`call end_match` stops it). The game's
log and each match's .mreplay recording land in .preview/claude_play/.

Standard library only. GODOT_BIN names the Godot executable (the environment,
else .claude/settings.local.json, else `godot` on PATH); MITTS_PLAY_PORT the
loopback port (default 24590).
"""

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import time

PROJECT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PORT = int(os.environ.get("MITTS_PLAY_PORT", "24590"))
LOG_DIR = os.path.join(PROJECT, ".preview", "claude_play")
TICK_HZ = 90
LAUNCH_TIMEOUT_S = 240.0
REPLY_TIMEOUT_S = 180.0

DIFFICULTY = {"easy": 0, "normal": 1, "hard": 2}
RULES = {"off": 0, "arcade": 1, "nhl": 2}
SLOT_NAMES_5 = {0: "C", 1: "LW", 2: "RW", 3: "LD", 4: "RD"}

GUIDE = """\
You play one skater in a Mitts hockey match; bots play the rest and both goalies.
The sim only advances inside a tool call and stands still while you think.

Coordinates are metres on the ice: x across (-13..13), z along (-30.5..30.5).
Team 0 defends +z and attacks -z; team 1 the reverse. Every observation says
which way you attack (attack_z) and where everything is.

Controls, as a human has them:
- move: a direction you push in (world x,z). Skating is momentum: speed builds
  over ~2 s, turning carves an arc, releasing glides. brake is the hockey stop.
  stance trades stride for much harder cuts.
- cursor: a point on the ice. The blade reaches for it and the body turns to it,
  always. It is also the aim of every pass and shot (from the puck to the cursor).
  The puck sticks to your blade when the blade meets it; there is no pickup button.
- pass: instant, fixed pace, puck -> cursor.
- wrister: hold shoot to wind up (the puck freezes on the blade), release to fire
  toward the cursor at `power`. loft 0..3 lifts it.
- slapshot: hold slap to set up and wind up (needs ~0.5 s or more), release to fire.
- ping: one call-out your bot teammates obey; on yourself it calls for a pass.
- Skating is momentum: at full speed you need about 5 m to stop. Arrive slowly
  where you mean to defend, and stay off the boards (a crash staggers you).
- Without the puck: check (stick check: lifts an opponent's stick), lift, hit
  (a body check: press as you arrive), block (kneel into a shot).

A cursor stays where the last call put it (cursor_off rides with your body).
Move it the way a hand would: a cursor thrown across your body whips the blade
through and can throw the puck off it. `stage` sets up a situation (a 2-on-1, a puck in
a corner, a bot with the puck in the slot) so you need not wait for a match to
produce it. `new_match` with practice=true is free
play, alone with a puck and the goalies, for learning a mechanic.
Calls stop early when you gain or lose the puck or the phase changes (a goal, a
whistle), so you can react; pass your own `until` to change that.
"""

INPUT_PROPS = {
    "move": {"type": "array", "items": {"type": "number"},
             "description": "Push direction [x, z] in world axes; length up to 1."},
    "move_to": {"type": "array", "items": {"type": "number"},
                "description": "Push toward this point [x, z] instead; no push inside `arrive`."},
    "arrive": {"type": "number", "description": "Radius for move_to, metres (default 0.6)."},
    "stop": {"type": "boolean",
             "description": "With move_to: brake in time to be standing at the point. Without "
                            "it you arrive at whatever speed you built and glide on past."},
    "cursor": {"type": "array", "items": {"type": "number"},
               "description": "Cursor at a fixed point on the ice [x, z]."},
    "cursor_off": {"type": "array", "items": {"type": "number"},
                   "description": "Cursor at an offset [dx, dz] from your body, riding with it."},
    "cursor_on": {"description": "Cursor tracking \"puck\", \"net\" (the one you attack), "
                                 "\"own_net\", \"me\", or a skater id.",
                  "type": ["string", "integer"]},
    "brake": {"type": "boolean"},
    "stance": {"type": "boolean"},
    "shoot": {"type": "boolean", "description": "Hold the wrister. Releasing fires it."},
    "slap": {"type": "boolean", "description": "Hold the slapshot. Releasing fires it."},
    "pass": {"type": "boolean", "description": "Quick pass on the first tick."},
    "power": {"type": "number", "description": "Wrister power 0..1 (default 1)."},
    "loft": {"type": "integer", "description": "0 flat, 1 low, 2 mid, 3 high."},
    "check": {"type": "boolean",
              "description": "Stick check. The attempt is the press: one held from an earlier "
                             "call is not pressed again, so let go for a call to try again."},
    "lift": {"type": "boolean", "description": "Stick lift, held."},
    "hit": {"type": "boolean", "description": "Body check, held."},
    "block": {"type": "boolean", "description": "Kneel to block a shot."},
    "fight": {"type": "boolean", "description": "Drop-the-gloves press on the first tick."},
    "ping": {"type": "boolean",
             "description": "Smart ping on the first tick, at whatever the cursor is on."},
}
INPUT_KEYS = tuple(INPUT_PROPS)

UNTIL_PROP = {
    "type": "array", "items": {"type": "string"},
    "description": "Stop early on any of: \"possession\" (you gain or lose the puck), "
                   "\"phase\" (goal, whistle, faceoff), \"carrier\" (anyone's possession "
                   "changes), \"arrive\" (move_to reached), \"live\" (movement unlocked), \"playing\" (the puck in play), "
                   "\"puck_within:<metres>\". Default [\"phase\", \"possession\"]; [] never stops early.",
}
VIEW_PROPS = {
    "map": {"type": "boolean", "description": "Also draw the rink as text."},
    "json": {"type": "boolean", "description": "Return the raw observation as JSON."},
}

TOOLS = [
    {
        "name": "new_match",
        "description": "Start a match against bots (ends any match in progress) and return "
                       "the opening observation with the rink's dimensions. The match begins "
                       "in its intro; call `wait` to reach the opening faceoff.",
        "inputSchema": {"type": "object", "properties": {
            "practice": {"type": "boolean",
                         "description": "Free play instead of a match: you, a puck and the "
                                        "goalies, no bots, no whistles, no clock. For learning "
                                        "a mechanic; the match settings below do not apply."},
            "team_size": {"type": "integer", "enum": [3, 5], "description": "3v3 (default) or 5v5."},
            "team": {"type": "integer", "enum": [0, 1], "description": "Your team (default 0)."},
            "slot": {"type": "integer", "description": "Your seat: 0..2 in 3v3; in 5v5 0 C, 1 LW, 2 RW, 3 LD, 4 RD."},
            "bot_difficulty": {"type": "string", "enum": list(DIFFICULTY)},
            "goalie_difficulty": {"type": "string", "enum": list(DIFFICULTY)},
            "rules": {"type": "string", "enum": list(RULES),
                      "description": "off: no whistles; arcade (default); nhl: offside, icing, penalties."},
            "periods": {"type": "integer"},
            "period_seconds": {"type": "number", "description": "Default 180."},
            "overtime": {"type": "boolean"},
            "fighting": {"type": "boolean"},
        }},
    },
    {
        "name": "observe",
        "description": "The current state without advancing the sim.",
        "inputSchema": {"type": "object", "properties": dict(VIEW_PROPS)},
    },
    {
        "name": "step",
        "description": "Hold one input for a stretch of game time and return what happened. "
                       "The raw control: everything else is built on it. Buttons not named are "
                       "released; the cursor stays where the last call left it.",
        "inputSchema": {"type": "object", "properties": {
            **INPUT_PROPS,
            "seconds": {"type": "number", "description": "How long to hold it (default 0.1, max 10)."},
            "ticks": {"type": "integer", "description": "Or in ticks (90 a second)."},
            "until": UNTIL_PROP, **VIEW_PROPS,
        }},
    },
    {
        "name": "skate_to",
        "description": "Skate toward a point until you arrive (or the usual early stops). "
                       "You arrive carrying speed unless stop is set.",
        "inputSchema": {"type": "object", "required": ["to"], "properties": {
            "to": {"type": "array", "items": {"type": "number"}, "description": "[x, z]"},
            "arrive": INPUT_PROPS["arrive"], "stop": INPUT_PROPS["stop"],
            "max_seconds": {"type": "number", "description": "Default 4."},
            "cursor": INPUT_PROPS["cursor"], "cursor_off": INPUT_PROPS["cursor_off"],
            "cursor_on": INPUT_PROPS["cursor_on"], "stance": INPUT_PROPS["stance"],
            "check": INPUT_PROPS["check"], "hit": INPUT_PROPS["hit"],
            "until": UNTIL_PROP, **VIEW_PROPS,
        }},
    },
    {
        "name": "pass_to",
        "description": "Quick pass toward a point or a skater, then follow through briefly.",
        "inputSchema": {"type": "object", "required": ["target"], "properties": {
            "target": {"description": "[x, z], or a skater id.", "type": ["array", "integer"]},
            "loft": INPUT_PROPS["loft"], **VIEW_PROPS,
        }},
    },
    {
        "name": "shoot",
        "description": "Wind up and release a wrister or a slapshot at a point, then follow "
                       "through. Returns once the puck is away (or the shot was interrupted).",
        "inputSchema": {"type": "object", "properties": {
            "target": {"type": "array", "items": {"type": "number"},
                       "description": "[x, z] to aim at (default: the middle of the net you attack)."},
            "kind": {"type": "string", "enum": ["wrister", "slap"]},
            "windup_seconds": {"type": "number",
                               "description": "Wrister default 0.25; slapshot default 0.9."},
            "one_timer": {"type": "boolean",
                          "description": "A slapshot wound up without the puck, to meet a pass."},
            "power": INPUT_PROPS["power"], "loft": INPUT_PROPS["loft"],
            "move": INPUT_PROPS["move"], **VIEW_PROPS,
        }},
    },
    {
        "name": "ping",
        "description": "The smart ping: one team call-out the bots obey, picked by what you "
                       "point at and who has the puck. \"me\": pass to me / I'm open. The "
                       "carrying teammate: shoot. Another teammate: get open / pick him up / "
                       "get the puck. The opposing carrier: get him. Another opponent: cover "
                       "him. \"puck\" when loose: get the puck. A bare point: over there. "
                       "It costs a moment of blade control: the cursor goes to the target for "
                       "the call and comes back.",
        "inputSchema": {"type": "object", "properties": {
            "on": {"description": "\"me\" (default), \"puck\", a skater id, or [x, z].",
                   "type": ["string", "integer", "array"]},
            "move": INPUT_PROPS["move"], "move_to": INPUT_PROPS["move_to"],
            **VIEW_PROPS,
        }},
    },
    {
        "name": "stage",
        "description": "Set up a situation in live play: put any skaters (yours, a teammate, an "
                       "opponent) at a spot with a velocity, and the puck loose, moving, or on "
                       "someone's blade. Everyone you leave out stays where he is. Bots carry on "
                       "from the new picture on the next step. Needs phase PLAYING (use wait "
                       "first).",
        "inputSchema": {"type": "object", "properties": {
            "skaters": {
                "type": "object",
                "description": "Skater id -> {pos: [x, z], vel: [x, z] (default at rest), "
                               "facing: [x, z] (default along vel)}.",
                "additionalProperties": {"type": "object"}},
            "puck": {
                "type": "object",
                "description": "{pos: [x, z], vel: [x, z], h: metres off the ice, rise: m/s "
                               "upward} for a loose puck, or {on: skater id} to lay it on his "
                               "blade (he picks it up on the next tick)."},
            "reset_goalies": {"type": "boolean",
                              "description": "Send both goalies back to their crease "
                                             "(default true)."},
            **VIEW_PROPS,
        }},
    },
    {
        "name": "wait",
        "description": "Let dead time pass with no input (an intro, a replay, a period break) "
                       "until the puck is in play or a faceoff is about to drop.",
        "inputSchema": {"type": "object", "properties": {
            "max_seconds": {"type": "number", "description": "Default 60."},
            "before_drop": {"type": "number",
                            "description": "Stop this long before a faceoff's puck drops, to "
                                           "set your blade for the draw (default 1 s; 0 waits "
                                           "through the drop)."},
            **VIEW_PROPS,
        }},
    },
    {
        "name": "end_match",
        "description": "Stop the match and its Godot process.",
        "inputSchema": {"type": "object", "properties": {}},
    },
]


class GameError(Exception):
    pass


# ── The Godot process and its socket ─────────────────────────────────────────

class Game:
    def __init__(self, own_process):
        self._own = own_process
        self._proc = None
        self._sock = None
        self._buf = b""
        self._user_data = None

    def _godot(self):
        path = os.environ.get("GODOT_BIN")
        if not path:
            try:
                with open(os.path.join(PROJECT, ".claude", "settings.local.json")) as f:
                    path = json.load(f).get("env", {}).get("GODOT_BIN")
            except (OSError, ValueError):
                path = None
        path = path or shutil.which("godot")
        if not path:
            raise GameError("Godot not found: set GODOT_BIN or put `godot` on PATH")
        return path

    def _connect(self):
        try:
            s = socket.create_connection(("127.0.0.1", PORT), timeout=1.0)
        except OSError:
            return False
        s.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self._sock, self._buf = s, b""
        return True

    def running(self):
        return self._sock is not None or self._connect()

    def _keep_replays(self):
        """The game records each match under its user data, which the next launch
        (or this server's exit) throws away: the recordings move out first."""
        if not self._user_data:
            return
        kept = os.path.join(LOG_DIR, "replays")
        for folder, _dirs, files in os.walk(self._user_data):
            for name in files:
                if name.endswith(".mreplay"):
                    os.makedirs(kept, exist_ok=True)
                    shutil.move(os.path.join(folder, name), os.path.join(kept, name))

    def _refresh_class_cache(self, godot):
        """A headless run reads the class cache as it stands, so one older than a
        script resolves a newer `class_name` as undeclared (run-gut.sh does the same)."""
        cache = os.path.join(PROJECT, ".godot", "global_script_class_cache.cfg")
        built = os.path.getmtime(cache) if os.path.exists(cache) else 0.0
        for top in ("Scripts", "tools"):
            for folder, _dirs, files in os.walk(os.path.join(PROJECT, top)):
                for name in files:
                    if name.endswith(".gd") and os.path.getmtime(os.path.join(folder, name)) > built:
                        subprocess.run([godot, "--headless", "--path", PROJECT, "--import", "--quit"],
                                       stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                                       stderr=subprocess.DEVNULL, check=False)
                        return

    def launch(self):
        self.stop()
        os.makedirs(LOG_DIR, exist_ok=True)
        godot = self._godot()
        self._refresh_class_cache(godot)
        if self._own:
            self._user_data = tempfile.mkdtemp(prefix="mitts_play_")
        else:
            # `call` outlives this process, so its user data has a fixed home.
            self._user_data = os.path.join(LOG_DIR, "user_data")
            self._keep_replays()
            shutil.rmtree(self._user_data, ignore_errors=True)
            os.makedirs(self._user_data)
        env = dict(os.environ, XDG_DATA_HOME=self._user_data, APPDATA=self._user_data)
        log = open(os.path.join(LOG_DIR, "godot.log"), "w")
        cmd = [godot, "--headless", "--path", PROJECT, "--audio-driver", "Dummy",
               "--fixed-fps", str(TICK_HZ), "-s", "res://tools/claude_play.gd", "--",
               "--port=%d" % PORT]
        detach = {} if self._own else (
            {"creationflags": 0x00000008} if os.name == "nt" else {"start_new_session": True})
        self._proc = subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=log,
                                      stderr=subprocess.STDOUT, env=env, **detach)
        deadline = time.time() + LAUNCH_TIMEOUT_S
        while time.time() < deadline:
            if self._connect():
                return
            if self._proc.poll() is not None:
                raise GameError("Godot exited at launch; see %s" % log.name)
            time.sleep(0.25)
        raise GameError("Godot never opened port %d; see %s" % (PORT, log.name))

    def send(self, msg):
        if not self.running():
            raise GameError("no match is running: call new_match first")
        try:
            self._sock.sendall((json.dumps(msg) + "\n").encode())
            self._sock.settimeout(REPLY_TIMEOUT_S)
            while b"\n" not in self._buf:
                chunk = self._sock.recv(65536)
                if not chunk:
                    raise OSError("closed")
                self._buf += chunk
        except OSError as e:
            self._sock = None
            raise GameError("lost the game process (%s); see %s" % (
                e, os.path.join(LOG_DIR, "godot.log")))
        line, self._buf = self._buf.split(b"\n", 1)
        reply = json.loads(line)
        if "error" in reply:
            raise GameError(reply["error"])
        return reply

    def stop(self):
        if self.running():
            try:
                self.send({"cmd": "quit"})
            except GameError:
                pass
        if self._sock is not None:
            self._sock.close()
            self._sock = None
            time.sleep(0.5)
        if self._proc is not None:
            try:
                self._proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self._proc.kill()
            self._proc = None
        if not self._own:
            self._user_data = os.path.join(LOG_DIR, "user_data")
        self._keep_replays()
        if self._user_data and self._own:
            shutil.rmtree(self._user_data, ignore_errors=True)
            self._user_data = None


# ── Tools ────────────────────────────────────────────────────────────────────

def _ticks(args, default_s, max_s=10.0):
    if "ticks" in args:
        return max(1, int(args["ticks"]))
    seconds = min(float(args.get("seconds", default_s)), max_s)
    return max(1, round(seconds * TICK_HZ))


def _step(game, spec, ticks, until=None):
    msg = {"cmd": "step", "input": spec, "ticks": int(ticks)}
    if until is not None:
        msg["until"] = until
    return game.send(msg)


def _merge(first, later):
    """One observation for a macro of several steps: the last state, every event."""
    later["events"] = first.get("events", []) + later.get("events", [])
    later["ran"] = first.get("ran", 0) + later.get("ran", 0)
    return later


def _run_long(game, spec, ticks, until):
    """A step longer than the runner's cap, as several."""
    total = None
    while ticks > 0:
        obs = _step(game, spec, min(ticks, 900), until)
        total = obs if total is None else _merge(total, obs)
        ticks -= max(obs.get("ran", 1), 1)
        if obs.get("stopped") != "ticks":
            break
    return total


def tool_new_match(game, a):
    game.launch()
    slot = int(a.get("slot", 0))
    return game.send({
        "cmd": "start", "practice": bool(a.get("practice", False)),
        "team_size": int(a.get("team_size", 3)), "team": int(a.get("team", 0)), "slot": slot,
        "bot_difficulty": DIFFICULTY.get(a.get("bot_difficulty", "normal"), 1),
        "goalie_difficulty": DIFFICULTY.get(a.get("goalie_difficulty", "normal"), 1),
        "rules": RULES.get(a.get("rules", "arcade"), 1),
        "periods": int(a.get("periods", 3)),
        "period_seconds": float(a.get("period_seconds", 180.0)),
        "overtime": bool(a.get("overtime", False)), "fighting": bool(a.get("fighting", False)),
    })


def tool_observe(game, _a):
    return game.send({"cmd": "observe"})


def tool_step(game, a):
    spec = {k: a[k] for k in INPUT_KEYS if k in a}
    return _run_long(game, spec, _ticks(a, 0.1), a.get("until"))


def tool_skate_to(game, a):
    spec = {k: a[k] for k in ("arrive", "stop", "cursor", "cursor_off", "cursor_on", "stance",
                              "check", "hit") if k in a}
    spec["move_to"] = a["to"]
    until = a.get("until", ["phase", "possession"])
    if "arrive" not in until:
        until = list(until) + ["arrive"]
    return _run_long(game, spec, round(min(float(a.get("max_seconds", 4.0)), 30.0) * TICK_HZ), until)


def _aim(target):
    if isinstance(target, (list, tuple)):
        return {"cursor": [float(target[0]), float(target[1])]}
    return {"cursor_on": target}


def _need_puck(game, what):
    obs = game.send({"cmd": "observe"})
    if obs["puck"]["carrier"] != obs["me"]:
        raise GameError("you do not have the puck, so there is nothing to %s" % what)


def tool_pass_to(game, a):
    _need_puck(game, "pass")
    spec = dict(_aim(a["target"]), loft=int(a.get("loft", 0)))
    spec["pass"] = True
    first = _step(game, spec, 1, [])
    return _merge(first, _step(game, _aim(a["target"]), 12, ["phase"]))


def tool_shoot(game, a):
    slap = a.get("kind", "wrister") == "slap"
    if not (slap and a.get("one_timer")):
        _need_puck(game, "shoot")
    aim = _aim(a["target"]) if "target" in a else {"cursor_on": "net"}
    held = dict(aim, loft=int(a.get("loft", 0)), power=float(a.get("power", 1.0)))
    if "move" in a:
        held["move"] = a["move"]
    held["slap" if slap else "shoot"] = True
    windup = float(a.get("windup_seconds", 0.9 if slap else 0.25))
    # Losing the puck mid wind-up ends the shot; a slapshot's set-up may not hold it yet.
    first = _step(game, held, max(2, round(windup * TICK_HZ)), ["phase"] if slap else ["phase", "possession"])
    if first.get("stopped") != "ticks":
        return first
    release = dict(aim, loft=held["loft"], power=held["power"])
    return _merge(first, _step(game, release, 20, ["phase"]))


def tool_ping(game, a):
    on = a.get("on", "me")
    spec = dict(_aim(on), ping=True)
    for k in ("move", "move_to"):
        if k in a:
            spec[k] = a[k]
    first = _step(game, spec, 2, [])
    back = {k: a[k] for k in ("move", "move_to") if k in a}
    back["cursor_on"] = "puck"
    return _merge(first, _step(game, back, 4, ["phase"]))


def tool_wait(game, a):
    ticks = round(min(float(a.get("max_seconds", 60.0)), 300.0) * TICK_HZ)
    return _run_long(game, {}, ticks, ["playing", "drop_in:%g" % float(a.get("before_drop", 1.0))])


def tool_end_match(game, _a):
    game.stop()
    return {"ended": True}


def tool_stage(game, a):
    msg = {"cmd": "stage"}
    for k in ("skaters", "puck", "reset_goalies"):
        if k in a:
            msg[k] = a[k]
    return game.send(msg)


HANDLERS = {
    "stage": tool_stage,
    "new_match": tool_new_match, "observe": tool_observe, "step": tool_step,
    "skate_to": tool_skate_to, "pass_to": tool_pass_to, "shoot": tool_shoot,
    "ping": tool_ping, "wait": tool_wait, "end_match": tool_end_match,
}


# ── Rendering an observation as text ─────────────────────────────────────────

def _v(p):
    return "(%6.2f,%6.2f)" % (p[0], p[1])


def _dist(a, b):
    return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5


def _label(s, obs, team_size):
    if s["id"] == obs["me"]:
        return "YOU"
    side = "mate" if s["team"] == obs["my_team"] else "opp"
    pos = SLOT_NAMES_5.get(s["slot"], "?") if team_size == 5 else "s%d" % s["slot"]
    return "%s %s" % (side, pos)


def render(obs, with_map=False):
    if "ended" in obs:
        return "match ended"
    out = []
    clock = obs["clock"]
    head = "tick %d | %s%s | P%d %d:%04.1f | score %d-%d shots %d-%d | you: team %d attacking %sz" % (
        obs["tick"], obs["phase"], " (locked)" if obs["locked"] else "", obs["period"],
        int(clock // 60), clock % 60, obs["score"][0], obs["score"][1],
        obs["shots"][0], obs["shots"][1], obs["my_team"], "+" if obs["attack_z"] > 0 else "-")
    out.append(head)
    if obs.get("ran"):
        out.append("ran %d ticks (%.2f s), stopped: %s" % (
            obs["ran"], obs["ran"] / TICK_HZ, obs.get("stopped") or "-"))
    if "drop_in" in obs:
        out.append("faceoff: puck drops in %.2f s" % obs["drop_in"])
    me = next((s for s in obs["skaters"] if s["id"] == obs["me"]), None)
    team_size = sum(1 for s in obs["skaters"] if s["team"] == obs["my_team"])
    puck = obs["puck"]
    carrier = puck["carrier"]
    who = "loose"
    for s in obs["skaters"]:
        if s["id"] == carrier:
            who = "carried by %s (id %d)" % (_label(s, obs, team_size), s["id"])
    out.append("puck %s h%.2f vel%s  %s%s" % (
        _v(puck["pos"]), puck["h"], _v(puck["vel"]), who,
        "  %.1f m from you" % _dist(puck["pos"], me["pos"]) if me else ""))
    net = [0.0, obs["attack_z"] * obs.get("rink", {}).get("goal_line_z", 27.1272)]
    if me:
        out.append("net you attack %s, %.1f m from you" % (_v(net), _dist(net, me["pos"])))
    out.append("%-9s %-11s %-15s %-15s %-5s %-13s %-15s %s" % (
        "who", "id", "pos", "vel", "spd", "facing", "blade", "state"))
    for s in sorted(obs["skaters"], key=lambda r: (r["id"] != obs["me"], r["team"] != obs["my_team"], r["slot"])):
        speed = (s["vel"][0] ** 2 + s["vel"][1] ** 2) ** 0.5
        extra = s["state"].lower()
        if s.get("puck"):
            extra += " [PUCK]"
        if "stagger" in s:
            extra += " staggered %.1fs" % s["stagger"]
        if me and s is not me:
            extra += "  %.1f m away" % _dist(s["pos"], me["pos"])
        out.append("%-9s %-11d %s %s %4.1f  (%5.2f,%5.2f) %s %s" % (
            _label(s, obs, team_size), s["id"], _v(s["pos"]), _v(s["vel"]), speed,
            s["facing"][0], s["facing"][1], _v(s["blade"]), extra))
    for g in obs["goalies"]:
        out.append("goalie    team %d      %s %s" % (
            g["team"], _v(g["pos"]), "butterfly" if g["butterfly"] else "standing"))
    for e in obs.get("events", []):
        e = dict(e)
        out.append("event @%d: %s %s" % (e.pop("tick"), e.pop("ev"),
                                         " ".join("%s=%s" % kv for kv in e.items())))
    if "rink" in obs:
        out.append("rink: " + json.dumps(obs["rink"]))
    if with_map:
        out.append(draw_map(obs))
    return "\n".join(out)


def draw_map(obs):
    """The rink from above, the net you attack at the top: a column a metre, a row two."""
    half_w, half_l, goal_z, blue_z = 13, 30, 27.13, 7.77
    up = obs["attack_z"]
    rows = [[" "] * (2 * half_w + 1) for _ in range(half_l + 1)]

    def cell(p):
        # Attacking -z puts -z at the top with +x on the right; attacking +z turns the sheet round.
        col = round(-p[0] * up) + half_w
        row = round((half_l - p[1] * up) / 2.0)
        return max(0, min(half_l, row)), max(0, min(2 * half_w, col))

    for z, ch in ((0.0, "."), (blue_z, "-"), (-blue_z, "-"), (goal_z, "_"), (-goal_z, "_")):
        r, _ = cell([0, z])
        rows[r] = [ch] * (2 * half_w + 1)
    for z in (goal_z, -goal_z):
        r, c = cell([0, z])
        rows[r][c - 1:c + 2] = list("[=]")
    for g in obs["goalies"]:
        r, c = cell(g["pos"])
        rows[r][c] = "G"
    for s in obs["skaters"]:
        r, c = cell(s["pos"])
        if s["id"] == obs["me"]:
            rows[r][c] = "@"
        elif s["team"] == obs["my_team"]:
            rows[r][c] = "abcde"[s["slot"] % 5]
        else:
            rows[r][c] = "12345"[s["slot"] % 5]
    r, c = cell(obs["puck"]["pos"])
    if obs["puck"]["carrier"] == -1 or rows[r][c] == " ":
        rows[r][c] = "*"
    legend = "map: @ you, a-e mates by slot, 1-5 opponents by slot, G goalie, * puck; you attack up"
    return "\n".join(["+" + "-" * (2 * half_w + 1) + "+"]
                     + ["|" + "".join(row) + "|" for row in rows]
                     + ["+" + "-" * (2 * half_w + 1) + "+", legend])


def call_tool(game, name, args):
    if name not in HANDLERS:
        raise GameError("unknown tool %s" % name)
    obs = HANDLERS[name](game, args or {})
    if (args or {}).get("json"):
        return json.dumps(obs)
    return render(obs, bool((args or {}).get("map")))


# ── MCP over stdio (JSON-RPC 2.0, one message a line) ────────────────────────

def serve_mcp():
    game = Game(own_process=True)
    try:
        for line in sys.stdin:
            line = line.strip()
            if not line:
                continue
            try:
                msg = json.loads(line)
            except ValueError:
                continue
            reply = _dispatch(game, msg)
            if reply is not None:
                sys.stdout.write(json.dumps(reply) + "\n")
                sys.stdout.flush()
    finally:
        game.stop()


def _dispatch(game, msg):
    method, mid = msg.get("method"), msg.get("id")
    if mid is None:
        return None
    if method == "initialize":
        result = {
            "protocolVersion": msg.get("params", {}).get("protocolVersion", "2024-11-05"),
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "mitts-play", "version": "0.1.0"},
            "instructions": GUIDE,
        }
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        params = msg.get("params", {})
        try:
            text, failed = call_tool(game, params.get("name"), params.get("arguments")), False
        except GameError as e:
            text, failed = str(e), True
        result = {"content": [{"type": "text", "text": text}], "isError": failed}
    else:
        return {"jsonrpc": "2.0", "id": mid,
                "error": {"code": -32601, "message": "method not found: %s" % method}}
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def main(argv):
    if len(argv) >= 2 and argv[1] == "tools":
        print(GUIDE)
        for t in TOOLS:
            print("%s — %s" % (t["name"], t["description"]))
            for k, p in t["inputSchema"]["properties"].items():
                print("    %s: %s" % (k, p.get("description", p.get("type", ""))))
        return 0
    if len(argv) >= 3 and argv[1] == "call":
        game = Game(own_process=False)
        try:
            print(call_tool(game, argv[2], json.loads(argv[3]) if len(argv) > 3 else {}))
        except GameError as e:
            print("error: %s" % e, file=sys.stderr)
            return 1
        return 0
    serve_mcp()
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
