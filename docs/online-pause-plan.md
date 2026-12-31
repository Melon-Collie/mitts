# Online pause — design plan (#1037)

The agreed design, built in all three phases. What the code
does today is in `Scripts/game/CLAUDE.md` → *The pause is a tree pause on every
machine* and `Scripts/networking/CLAUDE.md`.

## What it is

The host pauses an online match and every peer's world stops with it; the host
resumes and every peer carries on from the instant it stopped at. Each peer
runs the solo pause on its own machine: a tree pause with `SimClock` held. The
host tells the others when.

## The one idea: every peer holds its clock for the same span

`NetworkManager.local_time()`, `ClockSync.estimated_host_time()` and through
them `sim_time()` are all built on `SimClock`. If the host holds its clock from
pause to resume and a client holds its own from the pause notice's arrival to
the resume notice's arrival, both clocks lose the same span, and everything
keyed on host time is simply translated across the pause:

- **The clock offset** is unchanged, so `ClockSync` has nothing to correct.
- **Interpolation buffers** hold host-capture stamps and are read at
  `estimated_host_time()`. The first snapshot after the resume is stamped one
  broadcast after the last one before the pause. No buffer sees a gap.
- **The jitter window and the arrival histogram** measure arrival gaps on
  `local_time()`, which stood still. The gap across the pause reads as an
  ordinary one.
- **Input stamps.** A client freezes a one-way trip after the host, having sent
  inputs stamped up to its own frozen instant. They land in the paused host's
  `RemoteController` queue and wait there, since the consumption gate reads
  `sim_time()` and that is frozen. On resume the host pops them as their stamps
  come due and the client's next stamp is one tick after its last. No drain, no
  starvation.
- **Claims.** `claim_is_fresh`, `is_claim_stamp_plausible` and the
  `DeferredClaimQueue` release all read the held clock or the frozen buffer, so
  a claim in flight across the pause is neither aged out nor released early.
- **The client's prediction** stays where it froze: its own skater an input
  lead ahead of the host's frozen state, exactly as in live play.

This is why "hold both clocks" is preferred to "stop pinging and repair
afterwards": the second leaves every consumer above to be patched one by one.

**What the idea does not cover** is the difference between the two notices'
delivery times. If the pause notice takes `d1` to arrive and the resume notice
`d2`, the client's clock ends `d2 − d1` off. On a reliable channel that is zero
give or take jitter, and one retransmit when a packet is lost. The existing
machinery absorbs it: `ClockSync` slews an error under `OFFSET_SNAP_S` and
snaps past it, the host's backlog drain covers late inputs, and the client pays
at most one reconcile. To shorten the tail, a client returns to the warm-up
ping cadence (`INITIAL_PING_INTERVAL`) for one sample window after a resume.

## The wire

One reliable authority RPC, `notify_match_pause(state: int, countdown_s: float,
host_time: float, pause_seq: int)`, host to every connected peer, spectators
included. `state` is paused, resuming (the countdown, still paused) or running.

- `host_time` is the host's `local_time()` at the stop. Both edges carry the
  same value, since the clock did not move. Nothing reads it in the first
  phase; it is there so a later re-anchor (setting the client's clock from it
  rather than trusting equal spans) needs no protocol bump.
- `pause_seq` rises by one per edge. A client drops an edge it has already
  passed, which covers a notice repeated to a peer mid-handshake.
- `BuildInfo.PROTOCOL_VERSION` goes up: a peer on the old build would play on
  through a pause it was never told of.

## Host side

`MatchPause.allowed` becomes "is the host, and the game is not over".
`pause()` and `resume()` are unchanged; `GameManager` sends the notice from
`_on_match_pause_changed`. The `peer_connected → resume` hook goes in phase 2
and stays until then.

RPC handlers run through a tree pause (the multiplayer poll is not a node), so
the paused host still receives. What it does with each:

| Arriving while paused | Handling |
|---|---|
| Input batches in flight | Queued as now. `_rate_ok`'s window is on the held clock and does not roll, but a link's worth of batches in flight is far under the cap. |
| Claims in flight | Always parked in `DeferredClaimQueue`, never resolved on arrival: a resolver must not mutate a stopped world. They release after the resume, by the buffer, as any parked claim. |
| Clock-sync pings | Not answered (below). |
| Slot swaps, ready, votes, smart pings | Refused while paused. |
| Kick (host's own menu), transport disconnect | Work as now: both are signal-driven. |

`NOTIFICATION_WM_WINDOW_FOCUS_IN` must not broadcast a snapshot while paused.

## `NetworkManager._process` is frozen, on purpose

`NetworkManager` stays pausable. Item by item:

| Block | Through a pause |
|---|---|
| Connect timeout (client) | A joining client is not paused until told, so it runs. |
| Clock-sync pings (client) | Stop. See below. |
| Handshake timeout (host) | Stops, on a held clock. A peer that connects and never sends `request_join` is dropped ten seconds after the resume. Steam's lobby gate bounds who can do that. |
| Liveness timeout (host) | Stops, on a held clock, so nobody is dropped for the silence the pause itself causes. A peer that dies during a pause is still reported by the transport. |
| Host pings and the ping broadcast | Stop. Scoreboard pings hold their last value. |
| Input batches, spectator snapshot acks | Stop. No new snapshot is made, so `SnapshotDelta`'s baselines do not age. |
| Loss window, jitter fold | Stop. |

## Clock sync across the edges

Pings stop on their own, but a probe in flight across an edge is poison: its
round trip is measured on a clock that was held for part of it. Rule, on both
sides and for both probe pairs (`send_ping`/`receive_pong`,
`host_ping`/`host_pong`): **a probe is discarded if it arrives while paused, or
was sent at or before the last release** (its send time, on the held clock, is
not past the instant the clock stopped at). The host does not answer a ping
while paused.

## Client side

On `notify_match_pause(true)` a client runs the same `MatchPause.pause()`,
marked as the host's. `set_match_paused` on a client is a no-op in both
directions, so its `PauseMenu` cannot resume and cannot pause.

A snapshot that arrives after the client froze is applied to the buffers as
usual, and skips the jitter sample.

**Client-only paths were never audited for the solo pause**, since a solo host
runs none of them. Before the first build, every timer on the prediction side
is checked for which clock it reads: the provisional carry timeout, the
predicted-strip deadline and takeback, the cue-echo stamps, `ContactForecast`,
`KeeperRestepEase`. Known already: `PuckController`'s predicted-cue latch reads
`Time.get_ticks_msec()` (harmless: a stale latch clears).

## UI

- A **paused card** on every peer: "Paused by <host's name>". A HUD panel under
  `Scripts/ui/hud/`, `PROCESS_MODE_ALWAYS`.
- **Escape must still open the menu.** The HUD's handler is frozen, which is why
  the solo pause resumes when the menu closes. A client cannot resume, so the
  card owns `ui_cancel` while a pause holds and opens the `PauseMenu`. With
  that in place the host no longer needs close-means-resume either.
- A client's menu keeps Options, the bug report and Leave. The slot grid is
  disabled while paused.
- Strings: `PAUSE_CARD_BY_HOST` and any countdown text, in
  `locale/translations.csv`.

## Leaving and losing peers

- **Host leaves or drops:** a client's `session_reset` already resumes its
  `MatchPause`. The existing reconnect prompt follows.
- **Client leaves or drops:** the host's disconnect path runs in the paused
  tree. It needs a pass for anything that assumes a running tick.
- **The reconnect reservation** is a `SceneTreeTimer` made with the default
  `process_always = true`, so it runs down through a pause. Waiting for a
  dropped player to come back is the pause's best use, so it should hold.

## Phases

1. **Pause and resume for the peers already in the match.** The RPC, the client
   freeze, the probe rule, the host's paused-arrival handling, the card and
   menu, the protocol bump.
2. **Joining and reconnecting into a pause.** The joiner is sent the pause
   notice behind the roster and holds it until its world is spawned, then
   freezes. Its clock warm-up cannot run against a frozen host, so it warms up
   after the resume; a client already plays through an unready clock when it
   joins a live match (stamp-0 inputs dropped, the interpolated fallback).
   The reservation timer holds.
3. **Telemetry.** `HostHitchSampler` skips the frame a pause ends in, as
   `_last_phys_tick_us` restarts; `try_broadcast` times its cadence on
   `SimClock`, since a pause under a second passes `is_cadence_gap`.
   `pause_count` and `paused_seconds` go in the `network_sessions` row's
   `metrics` blob (`NetworkSessionSummary.record_pause`) so a paused game can
   be told apart.

The goalie's last-save time (`GoalieController.seconds_since_last_save`) is on
`SimClock` too. It feeds only the shot telemetry row, so the four generated
goalie fields were re-stamped rather than regenerated. The intermission's two
timers and the smart ping's stop with the tree.

## How it is verified

- **Unit:** `MatchPause` with a remote cause (a client cannot resume it); the
  probe-discard rule on `ClockSync`; `DeferredClaimQueue` parking while paused;
  the rate cap across a held clock; `pause_seq` ordering.
- **`stage-net.sh pause <preset>`:** the host pauses mid-skate for a few
  seconds and resumes, under each latency preset, with the notices routed
  through `NetworkSimManager` (which must then process through a pause). It
  prints the client's clock against the host's true one before and after, the
  client skater's position across the resume, and reconciles, backlog drains,
  puck snaps, jitter samples and extrapolating frames in the second after.
  Target: all at their no-pause baseline on a clean preset.
- **Playtest over Steam,** which loopback does not stand in for: pause in live
  play, in a goal replay, in an intermission and at a faceoff; a long pause; a
  client alt-tabbed through one; a client leaving during one; the host
  quitting during one.

## Decided

1. **Who may pause:** the host only. No cap, no cooldown, no vote to resume.
2. **A countdown before play resumes:** three seconds, on every peer, when
   anyone else is in the match. A host alone resumes at once.
3. **Closing the host's menu does not resume.** The card owns Escape and
   resume is the button only, in the solo pause too.
4. **Any phase but `GAME_OVER`.**
5. **`pause_count` and `paused_seconds` on `network_sessions`:** yes, in
   phase 3, as keys of `metrics` rather than columns: no migration, and a
   branch build's rows keep posting before one would have been applied.
