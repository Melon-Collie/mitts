# Keeper: stopping a rim behind the net — Design Doc

Status: **Phases 1–3 built: he stops rims in a match, offline-tested by suite only; the bots do not yet expect him and the measured fields are due a regeneration** (#850; findings in §11–13). Per the CLAUDE.md
workflow this is the plan once agreed; deviations get discussed first.

Scope agreed so far: **stop-and-leave**. He goes behind his net, stops a rimmed
puck dead, and goes back to his post. He does not pass it, carry it or cover
it. Moving it himself, and coming further out the front for a slow puck, are
later phases (§9) and are not designed here.

## 1. What is missing today

- `KeeperFetch.plan` refuses any puck that comes to rest behind the cage
  (`CAGE_CLEAR_M`), and only goes one push from where he stands.
- `KeeperPositioning`'s `BELOW` zone holds him on a post while the puck is
  below the goal line. A rim goes round behind him untouched.
- The bots' dump search skips every path point behind the goal line when it
  prices their keeper (`AICarrierDumpSearch._keeper_time`), and
  `carrier_rim_search.gd` rims pucks with no keeper to stop them.

So a rim is a free puck to the far-side winger. The keeper who stops it turns a
set play into a dead puck behind the net that his own defenseman is nearest to.

## 2. The behaviour, as it should read on the ice

1. The puck is dumped or rimmed and he reads that it will go round behind his
   net and carry on out the other side.
2. If he can be set on its path before it gets there, and be back on his post
   before anyone of theirs could turn the puck into a shot, he goes: out past a
   post, round behind the cage, turned to face the puck coming along the boards.
3. He lays his blade on the ice against the boards. The puck stops on it and is
   left dead, a little off the boards.
4. He goes straight back, to the post on the side the brain wants him (`BELOW`
   already picks it), and the brain resumes.
5. At any point the race turns against him (a stick of theirs reaches the puck
   upstream, a deflection, a carrier picks it up, a shot is read), he abandons
   it and goes back by the nearer post.

He never covers a puck behind the goal line, so there is no whistle and no
faceoff from this in any ruleset.

## 3. Geometry (from `GameRules`, net frame: x across, +z back into the net)

| Quantity | Value | Source |
|---|---|---|
| Goal line to net back | 1.016 m | `NET_DEPTH` |
| Goal line to end boards' face | ~3.19 m | `INNER_HALF_LENGTH − GOAL_LINE_Z` |
| Lane behind the cage | ~2.2 m deep | the difference |
| Cage half-width, back | 1.02 m | `NET_BACK_HALF_WIDTH` |
| Trapezoid half-width at the goal line / boards | 3.35 m / 4.27 m | `RinkMarkings` |

Everything he does here is within about 1.5 m of the net's centre line across,
well inside the trapezoid. So **stop-and-leave needs no trapezoid rule**: he
never goes where one would bind, in any ruleset. The trapezoid becomes a real
question only when he goes to a corner (§9).

## 4. The decision: `KeeperRim` (new, `Scripts/domain/keeper/keeper_rim.gd`)

Pure, in the net's frame, filled in place, the shape of `KeeperFetch`. One
entry point, `plan(...)`, asked at the planner's rate; it sets `side` (which
post he goes out by), `spot`, `facing` and `blade` (where the blade lies on the
boards), and returns whether he goes.

### 4.1 Is it a rim?

Walk the loose puck's path forward (boards and corner included). It is a rim
when the path:

- crosses the lane behind the cage (behind the net's back, inside the
  trapezoid's goal-line width) **on the ice**, and
- would still be moving on the far side of the cage, so stopping it denies
  something. A puck that dies behind the net on its own he leaves; under
  stop-and-leave there is nothing for him to add.

A puck off the ice at the meet is not his: a blade on the ice does not stop it.

The walk is `AITrajectory.step_puck_3d`, the same step the host drives the
loose puck with, so the keeper, the bots and a client's predicted keeper read
one path.

### 4.2 Where he meets it

On the puck's path behind the cage, on the side it arrives from, far enough
past the cage's back corner that his body stands clear of the netting. He
faces along the boards toward the puck, blade out ahead of him on the ice
against the kickplate, his pads behind it as the backstop his gear already is.

Both sides are priced (the near side meets it sooner, the far side gives him
longer to get set) and he takes the one with the larger margin, if either
passes.

### 4.3 The race — three conditions, all from quantities he can see

Notation: `t_out` his route's time to `spot` and facing (from `KeeperRoute`'s
own model, two legs round the post), `t_set` the stick's time down
(his blocker speed, as the poke), `t_puck` when the walked path reaches his
blade, `t_back` his route's time from `spot` to the post he will hold, `read`
his tier's read of the play (`play.delay_s`).

1. **He is set first.** `t_out + t_set + read < t_puck`. (No `read` once he has
   gone, as the fetch does.)
2. **Nobody of theirs touches it before he does.** For every point of the path
   up to the meet, the first opponent stick there (`KeeperFetch.their_time`:
   full sprint from the first instant, a stick's length short) is later than
   the puck. A puck they can cut off upstream is not a rim he stops, it is a
   puck in their hands with him out of his net.
3. **He is home before it can be a shot.** After the stop the puck lies dead at
   a known spot. The soonest it threatens the net is the first opponent stick
   on it, plus the least time a puck there takes to become a shot: carried
   round to the near post, or passed out front and shot. So:
   `t_puck + t_back < their_time(stop spot) + t_threat`, where `t_threat` is
   derived from the stop spot (distance to the post over carry speed, against
   the pass's flight to the slot), not a tuned constant.

A teammate who is first to the meet by a clear margin makes it his puck: the
keeper stays. That is condition 2 read for our own side, with the same clock.

Hysteresis as the fetch has it: once going, he goes on while the conditions
hold without the `read` margin.

### 4.4 What the tiers change

Nothing new is tiered. His read is the margin in conditions 1 and 3 and his
blocker speed sets `t_set`, so an Easy keeper sets out later, for fewer rims.

### 4.5 Rough numbers (estimates, not measurements)

From the top of the crease the trip is about 4.5–5 m round a post, so roughly
1.6–1.9 s out at his T-push pace with the turns; the way back to a post is
about 2.3 m, roughly 1 s. A hard rim from the blue line takes about 1.5–2.5 s
to get behind the net. So he should go for most uncontested rims and stay for
one with a forechecker already at speed inside the zone, which is how it is
taught. Phase 1's instrument (§8) replaces these guesses with a table.

## 5. Getting there: the motor and the cage

His footwork already skates him to a spot on his feet (`KeeperMotor.go_to`
with `skate`). Two things are new:

- **The cage is not solid to him today.** `KeeperIron` models the posts only;
  "the bar and the netting are not modelled". Going round it needs (a) a
  waypoint outside the post so his route is two legs, and (b) the cage's side
  and back as a wall to his body, as `Skater.clamp_body_to_net` is for
  skaters, so a shove or a bad leg cannot put him through the twine.
- **`KeeperRoute` plans one spot.** The two-leg way (post waypoint, then the
  spot behind) is sequenced by the controller: leg one's goal, then leg two's
  once he is past the post. `KeeperRim` prices both legs with the route's own
  times so the plan and the motor agree (`test_route_timing` is the check).

No new stance on his feet. The stick on the boards is `KeeperSave.poke`'s
thrust held out rather than jabbed, the blade turned to lie flat along the
kickplate. Whether the taught paddle-down seal reads better is a render
question for Phase 2 (§8), not a design one.

## 6. In the match: `KeeperController`

A fourth owner of his feet beside the brain, the fetch and the play at his
feet, with its own flag and phase (`OUT`, `SET`, `BACK`):

- Asked at the planner's rate in `_play`, ahead of the fetch, under the same
  guards: no shot being read, the puck loose and not `pickup_locked`, not
  holding, covering or clearing.
- While it owns him, the brain and the fetch do not move him, and **the
  cover is off**: `_cover_the_puck` / `at_feet` must not take a puck he has
  just stopped at his blade behind the goal line, or he drops on it and draws
  a whistle. A puck behind the goal line is never covered by this path.
- **The stop.** When his blade's box comes onto the puck (`_on_blade`, as the
  clear and the poke test it), the host puts the puck down dead a set distance
  off the boards, crediting no skater. It is a scripted effect on the blade's
  contact, the same kind as `Puck.apply_goalie_poke_check` and the clear's
  send-off. A puck that misses the blade meets his pads through the ordinary
  contact and comes off them as the material sends it.
- **Icing.** His touch is reported as the goalie's
  (`GameStateMachine.notify_icing_touch(..., by_goalie = true)`); what that
  does to a pending icing is the existing rule's, to be confirmed when read.
- **Giving it up.** A shot read, a carrier, a condition of §4.3 failing: phase
  `BACK` at once, by the nearer post. A save cannot be made from behind the
  net; that is the price, and conditions 2 and 3 are what keep it rare.
- **Reset.** `_place_in_crease` clears the phase with the rest.

## 7. Everyone else who has to know

**The wire.** The phase, the side and the plan's outputs go into
`KeeperController.wire` / `KeeperRim.wire`; `test_keeper_wire_set.gd` and the
prediction instrument's `NOT_ON_WIRE` hold the set. A client's
`KeeperPredictor` steps the same code against its shadow world, so the path
walk must be a pure function of what the shadow puck and skaters carry. The
stop itself is host-only, as the poke and clear are. I will read
`Scripts/networking/CLAUDE.md`'s goalie invariant before touching any of it.

**The bots attacking him.** `AICarrierDumpSearch._keeper_time` and
`carrier_rim_search.gd` must price a rim he will stop as a dead puck behind
the net, read from `KeeperRim`'s own rule (the MIRROR rule: his code, never a
copy). `AIGoalieModel.GOALIE_HOME_M` already treats him as out of his net when
he is out, so a shot at an empty net is priced for free.

**The bots defending with him.** A dead loose puck behind our net is an
ordinary retrieval for the chase doctrine; nothing new is designed. What needs
checking is that the retriever does not skate through him or play it into his
skates on the way back (`stage-own-goals.sh` covers exactly that ice).

**Humans.** A skater's body already meets his gear wherever he is
(`clamp_body_to_goalies`). No interference rule exists and none is added.

## 8. Phases

Each ends with the suite, gdlint and the analyzer check green.

**Phase 1 — the decision, measured.** `KeeperRim` and its unit test (a rim
gone for with nobody near; left with a forechecker at speed, a stick upstream,
a teammate first, a puck that dies by itself, one in the air; each side
chosen by margin; hysteresis). The shared path walk. A report-only instrument,
`tests/instruments/keeper/test_rim_race.gd`: rims from a grid of release
spots, paces and forechecker positions, per tier, printing which he would go
for and each condition's margin. No behaviour change in a match. **Review
point: the table decides whether §4.3 is the right gate before anything moves.**

**Phase 2 — the trip.** The cage solid to his body, the two-leg route, the
held stick. `test_keeper_route.gd` / `test_keeper_iron.gd` extended; a
`render-keeper-strip.sh` scenario of the whole trip out, set and back, which
is where the footwork round the post and the stick on the boards get judged.
Still not wired into a match.

**Phase 3 — in the match, offline.** The controller's mode, the stop, the
cover guard, the icing touch, the give-up paths. Live-keeper tests in
`tests/unit/controllers/` (a rim stopped dead and him back on his post; one
given up when a carrier takes it; a stopped puck never covered; nothing of his
gear putting it in his net). The wire set and exactness tests. **You playtest
offline here.**

**Phase 4 — the bots and the link.** The dump and rim searches' mirror with
its test; AI benchmarks before and after (per-tick p95/max); `stage-own-goals.sh`
and an all-bot soak counting goals scored while he was out; `stage-net.sh`
for the predicted keeper on a client. **You playtest online here.**

## 9. Not in this plan

- **Moving it himself** (a pass to a defenseman, a clear up the boards): the
  rest of #850. `KeeperClear` is the natural start.
- **Corners and the trapezoid rule**, and a penalty for playing it outside.
- **Coming further out the front for a slow puck.** `KeeperFetch` does one
  push and a cover today; past that he should play it with the stick rather
  than freeze it. Separate issue once this lands.

## 10. Open questions for you

1. **How bold is he?** §4.3 is deliberately pessimistic (every opponent at
   full sprint from the first instant). That will sometimes leave a rim he
   "obviously" could have had. I would start there and loosen only if the
   Phase 1 table shows he almost never goes. Agree?
2. **Does he go for a rim when a teammate is close but not clearly first?**
   The plan says he stays only when a teammate is clearly first. The
   alternative is that he always sets it for his defenseman when the race
   allows. The second is more like real hockey; the first avoids two bodies at
   one puck behind the net.
3. **Where is the puck left?** The plan leaves it where it met his blade, just
   off the boards. Some goalies leave it out from the boards behind the net's
   centre so either defenseman can take it on the forehand. That needs him to
   nudge it, which is a first step toward "moving it himself".

## 11. Phase 1 findings

`KeeperRim` and `test_keeper_rim.gd` are in; nothing calls it in a match.
`tests/instruments/keeper/test_rim_race.gd` prints the table: rims down the
side boards from 8, 14 and 20 m out at 14, 20 and 26 m/s, alone and with one
forechecker from four spots, per tier.

**As §4.3 prices it he almost never goes.** Of 45 rims a tier, Hard goes for
2, both with nobody chasing and at the slowest pace. Two separate causes:

- **He is too slow to get set (`SET`).** The trip is priced at about 2.6 s:
  roughly 5 m at his T-push pace (3.8 m/s top, with its edge stop), a turn of
  up to half a circle at the pivot's 4 rad/s added on, and the stick out. A
  20 m/s rim from 14–20 m out is behind his net in 1.5–2.1 s. §4.5's guess of
  1.6–1.9 s was optimistic. His footwork has no forward stride; a T-push is
  the fastest thing he owns.
- **Any forechecker fails `HOME`, usually by a wide margin** (up to 3 s short). A
  skater's top speed is 10 m/s and the gate has him at it from the first
  instant, so a man 20 m up the ice is on the puck about 2.4 s later, while
  the keeper needs the puck's arrival plus about 1.3 s to be back.

So the gate is sound but, with the body he has today, it describes a keeper
who stays home. What would change it, in the order I would try them:

1. **A faster way there**: a forward skate for this trip (a new move on the
   motor, at something like a goalie's real 5–6 m/s over 5 m), with the turn
   made on the way rather than after. This is the larger piece of Phase 2 and
   I think it is required.
2. **Price the forechecker from what the keeper sees**: his present velocity
   and a skater's acceleration, rather than top speed from the first instant.
   Still grounded, and it only matters over the long runs this race has and
   the fetch's does not.
3. **A shorter way home**: the post is 2–3 m away but priced round two
   corners with a quarter turn; the route's own model should price it once
   the cage is solid to him.

**The four measured fields read as stale from here on.** Their fingerprints
hash every `keeper_*.gd` under `Scripts/domain/keeper/`, so the new file fails
`test_{shot,rebound,screen,tip}_field_is_current.gd` although nothing reaches
it in a match and the keeper they measured is unchanged. They are left
failing on this branch rather than restamped: Phase 3 changes him for real,
and the fields are regenerated once, then (hours of machine time).

## 12. Phase 2: the trip

Agreed after §11: a forward skate, the forechecker priced from his skating,
and the four fields left red until Phase 3.

- **The stride** (`KeeperGlide.striding`, `KeeperMotor.go_to(..., stride)`):
  ahead of him up to 5.5 m/s (`DEFAULT_GOALIE_STRIDE_SPEED_M_S`), built past
  his T-push at a skater's thrust; the motor turns him the way he goes and
  onto his facing as he arrives. Both numbers are feel constants.
- **The way round the cage** (`KeeperRim.skate`): by the post and the back
  corner, skated on through. `tests/instruments/keeper/test_rim_trip.gd`
  times it; `trip_time` prices it no more than 0.12 s under
  and 0.3 s over what the motor takes (`test_keeper_rim.gd`); the under
  side is inside the least read any tier sets out with.
- **The forechecker** (`KeeperRim.their_time`): what he has toward the puck
  now, built to top speed at a skater's thrust.
- **The cage as a wall** needs no new code: `GameRules.push_out_of_net`, the
  skaters' own, applied to him by the controller while he is on this trip
  (Phase 3). The way itself stays clear of it (`test_keeper_rim.gd`).
- **Not done here, moved to Phase 3:** the held stick, which is the
  controller's (`KeeperSave.poke`).

**The table now** (45 rims a tier, the forechecker skating at 6 m/s as it is
released): Hard and Normal go for 4, Easy for 2. He takes an uncontested rim
at 14–20 m/s from 14–20 m out, and stays for a 26 m/s rim from close in (not
set in time) and for nearly any rim with a forechecker already in the zone
(not home in time). Whether that is bold enough is a playtest question.

`render-keeper-strip.sh rim_trip` draws the trip. Its cameras sit in front
of the net, so he is small behind it: enough to see the turn, the strides
and the way back, not enough to judge the stride's legs.

## 13. Phase 3: in the match

- **The mode** (`KeeperController._rim`: HOME, OUT, BACK). At the planner's
  rate, a loose puck last carried by one of theirs, with no shot being read,
  is put to `KeeperRim.plan`; while he is out neither the fetch, the cover
  nor the brain runs. Out, he keeps to the side he took and is not asked
  again whether he is set in time (`plan`'s `going`); he turns back when the
  path stops being a rim on his side, a stick of theirs gets to it upstream,
  he could no longer be home, a teammate has it first, or a shot is read.
- **The stop**: within his poke's reach of the meet his stick goes out to it
  (`KeeperSave.poke`) and is held; the puck coming onto the blade is stopped
  dead (`Puck.apply_goalie_stop`, a goalie touch, so an icing is off) and he
  goes home by the same way round. The puck he left is not fetched or
  covered until someone carries it.
- **The cage** is solid to him on the trip (`GameRules.push_out_of_net`).
- **The wire**: the mode, its side and the two flags go with the keeper's
  state; the plan's outputs are scratch.
- `tests/unit/controllers/test_keeper_stops_a_rim.gd` plays it with the live
  keeper and puck: stopped, left, home; he stays with a forechecker on it or
  when the puck was last ours.

**Still open:** the four measured fields (shot, rebound, screen, tip) hash
the keeper's sources and are red until regenerated; Phase 4 (the bots'
mirror, the soak, the link).
