# Adaptive input margin — design plan

Proposed, not built. What the code does today is in `Scripts/networking/CLAUDE.md`
(the paragraph on `estimated_input_stamp_time()`); the numbers behind the fixed
margin are in `docs/performance-findings.md` → *The input margin*.

## What it is

A client stamps its inputs `rtt/2 + margin` ahead of the host's clock. The margin
is there so an input still arrives before the tick it is for, and it is the same
2.5 ticks (27.8 ms) for everybody. It is too much for a smooth machine on a clean
link and too little for a rough one. Here each client gets the margin its own
inputs turn out to need.

**What a smaller margin buys.** Not the feel of your own skater, which answers at
once at any margin. Everything else on the screen is predicted to the instant the
margin sets, so it shortens the guess on every remote skater, the loose puck and
the goalie, and the host plays (and confirms) each input that much sooner.

**What a larger one buys.** Fewer ticks where the host has no input from a player
on a rough link and repeats his last one, which he can see as a correction.

## What was measured

How early or late each input reached the host against its stamp, turned into the
margin that would have got 99.5% of them there in time (0.5% is about one input
in two seconds). Today's margin is 27.8 ms.

**`NetTimingHarness`**, perfectly even frames, 60 ms RTT, ms of margin needed:

| jitter each way, loss | host fps | client 60 | client 90 | client 144 | client 240 |
|---|---|---|---|---|---|
| none | 60 | 24.6 | 21.9 | 19.0 | 10.0 |
| none | 144 | 21.5 | 18.0 | 14.7 | 15.7 |
| 16 ms, 1% | 60 | 28.9 | 24.9 | 22.2 | 23.8 |
| 16 ms, 1% | 144 | 24.9 | 21.1 | 17.9 | 19.4 |
| 40 ms, 6% | 60 | 39.0 | 34.5 | 32.2 | 33.0 |
| 40 ms, 6% | 144 | 35.4 | 31.4 | 28.1 | 29.6 |

**Staged pairs** (`stage-net.sh self`), one 36 s run each, both processes on one
four-core machine, the client at 74–83 fps:

| preset | 0 (off) | 1 (~10 ms RTT) | 2 (~20) | 3 (~40) | 4 (~100) | 5 (~150, 6% loss) |
|---|---|---|---|---|---|---|
| margin needed, ms | 31 | 27 | 46 | 37 | 40 | 56 |

Three things follow:

1. **Frame pacing is most of it.** With no network delay at all, the staged pair
   needs 31 ms. The network simulator also delivers on frame boundaries, which
   inflates presets 1 to 5 and is probably why they are out of order.
2. **The saving is real only on smooth, fast machines**: about 11 ms with both
   ends at 144 fps on a clean link, and nothing on the staged pair. Whether
   players' machines look like the first table or the second is not known, and
   it decides whether this is a latency feature or a rough-link one.
3. **The need holds still enough to follow.** Over sliding 20 s windows it stayed
   within about 3 ms in five of the six runs, and moved once, by 7 ms, in the other.

## Before anything else: the host's queue slips

The host plays one input a tick and a client makes one a tick, so a queue that
falls behind its stamps stays behind (#676). `_drain_backlog` does not step in
until 67 ms. Two staged runs, logging each play against its stamp:

| preset | plays a tick or more behind their stamp | arrived after their stamp | of those, played anyway |
|---|---|---|---|
| 1 | 3215 of 3260, about 27 ms behind for over 30 s | 442 | 382 |
| 4 | 1116 of 3248, in spells | 387 | 314 |

It matters here in three ways:

- **It hides lateness.** A late input is played late, not missed, so
  `input_starvations_per_sec` reads well *because* the queue has slipped. It
  cannot judge a margin by itself.
- **It would eat the saving.** Take a tick off the margin and the client's stamps
  move back a tick, but the queue still holds as many inputs: each is now played a
  tick after its stamp. The queue has to lose an input for the margin to fall.
- **It is an error today.** Claims rewind a player to `stamp + lead`, where the
  host should have played the input with that stamp. Two ticks behind, at 9 m/s,
  his body there is 20 cm from where he saw it.

What starts a slip was not traced. A lead that falls as the RTT estimate settles,
and a first input that lands late (`_stand_in_for_due_input` needs an earlier one
to count from), are the two to check first.

## The one idea: measure the need, not the error

The lead had a feedback loop from v39 to v64. It steered on how overdue an
input was when it was *played*. That number cannot go below zero, so it never says
how much room was to spare, and the loop ran to its ceiling. The rule it left
behind, *never close the loop on pop-overdue*, stands.

How early an input *arrives* reads both ways:

    slack = stamp − sim_time()            when the host first reads the input
    need  = margin it was stamped with − slack

An input stamped with 28 ms of margin that arrives 12 ms early needed 16. Stamped
with 20 it would have arrived 4 ms early, and still needed 16. **The need does not
depend on the margin in use**, so this is a measurement the client follows, not an
error a loop integrates: nothing in it can wind up.

It also takes in every cause at once: jitter, a lost packet (its inputs arrive in
the next one), frames that bunch ticks at either end, and a wrong `rtt/2`. It is
read against the stamp, not the play, so a slip does not touch it.

The clock offset stays pure NTP. Only the stamp lead moves.

## How it works

**Client → host: the margin in use.** One byte in the input batch header, in
0.25 ms steps. The host needs it for the sum above.

**Host: the estimate, per client.** A histogram of `need` in 1 ms bins, one entry
for each new input, fading with a half-life of about 10 s. Once per ping:

    target = clamp(the 99.5th percentile + 2 ms, 1 tick, 4 ticks)

- A single 100 ms hitch is nine inputs, about 0.5% of 20 s, so one is ignored and
  hitches that keep coming are not.
- Nothing is counted in the first second after a join or a resume. Until 10 s are
  in, the target is today's 2.5 ticks.
- It is an array of integers a client: nothing is allocated in the tick.

**Host → client: the target.** An argument on `host_ping`, which already goes to
each client every 2 s. A lost one is replaced by the next.

**Client: follow it.**

- **Up: straight away**, at today's lead slew (0.1 ms a tick). The stretched stamps
  leave the host about one tick short for every 11 ms gained.
- **Down: only while movement is locked** (faceoffs, goals, intermissions). Nobody
  is skating, and the host already drains the queue to a tick there, so the input
  that has to go costs no correction.
- Changes under 2 ms are ignored.

## What else has to change

The host already takes each claim's own lead (`input_lead_ms`), so claims need no
new argument. Five places assume the shared constant:

| Where | Today | Becomes |
|---|---|---|
| `ClockSync.input_lead_for_rtt` | `rtt/2 + INPUT_LEAD_SEC` | takes the margin |
| `LagCompRewind.clamped_lead_s` | floor at 27.8 ms, so a smaller margin would be rewound wrongly | floor at 1 tick, ceiling 100 ms + 4 ticks |
| `LagCompRewind.plausible_input_lead_ms` | within 25 ms of `rtt/2` + the constant | within 25 ms of `rtt/2` + the margin the **host** last asked for |
| `NetworkManager.peer_input_lead_s` (one-timer grace, one-timer staleness) | `rtt/2` + the constant | `rtt/2` + the margin that client reported, clamped |
| F3's queue row, `input_lead_extra_ms` and the telemetry dictionary's "~2.5" band | the constant | the client's margin |

`MAX_INPUT_LEAD_SEC` goes from 128 to 144 ms. That is inside
`DeferredClaimQueue.MAX_HOLD_S` (250 ms) and the 100 ms a stamp may run ahead on
arrival. Wire change, so `PROTOCOL_VERSION` goes up and mixed builds are refused;
replays are untouched.

**Cheating.** Claims are checked against the margin the host asked for, not the one
the client reports. A client that sends late on purpose can talk its own margin up
to 4 ticks, 17 ms more than everyone has today, and gets its own view of
everybody else predicted further ahead for it.

**Bots and the host's own player** have no margin and are untouched.

## Phases

1. **Measure.** The histogram on the host and two telemetry keys per client, the
   need and the slip, with no change in play. The margin is still fixed, so no
   wire change. Then a few real Steam sessions.
2. **Fix the slip** (#676). Worth doing whatever phase 1 says. Trace what starts
   it first. Where it still happens in live play, the candidate is playing two
   inputs in one tick: the owner sees no correction, since both are inputs he
   predicted with, and everyone else sees up to 10 cm of extra travel that the
   remote smoothing spreads out.
3. **Adapt the margin**, as above, if phase 1 supports it.

**What decides phase 3.** Worth building if a good share of real clients need under
20 ms (a saving of 6 ms or more) or over 32 ms (rough links starved today). If
nearly everyone sits between, 2.5 ticks is right: stop after phase 2.

## Tests

- **The need ignores the margin**: the harness run at 1.5, 2.5 and 4 ticks reports
  the same need within 1 ms. This is the claim the design rests on, so it is the
  first test written.
- **It settles and stays**: from any starting margin the target lands within 2 ms
  of the harness's known need, and does not hunt across a long run.
- **One hitch is ignored, repeated ones are followed.**
- **It only falls while locked**, and the queue is no further behind afterwards.
- **Render equals rewind at any margin**: `test_one_render_clock.gd` and
  `test_net_rewind_harness.gd` swept over 1 to 4 ticks.
- **The harness models uneven frames and the slip.** It draws even ones today,
  which is why it asks for less than a staged pair does.
- **Staged pairs are judged on late arrivals and slip**, not starvation alone,
  over several runs a side.

## Open questions

- **99.5%, 2 ms of guard, 10 s half-life.** Reasoned, not tuned. Phase 1's data
  can replay any choice offline.
- **Is 4 ticks enough of a ceiling?** The harness asks for 39 ms with both ends at
  60 fps on a rough link, and preset 5 for 56. Past some point a longer guess is
  worse than a repeated input.
- **Dedicated servers.** They run a frame a tick (90 fps), so every client there
  waits on a steadier host than most players' machines. Phase 1 should report
  them separately.
