# Bot AI — design rules

Scope: `Scripts/domain/ai/` (scoring, role behaviors, skill profiles) and its
consumers in `Scripts/ai/`. Read this before changing how a bot *decides*
anything; the per-file comments cover how each piece works. What the bots
consider, piece by piece, and where a new feature plugs in is the catalogue in
`DECISIONS.md` (`test_decisions_inventory_resolves.gd` keeps its citations live).

## Evaluators model perception, never feel

Every multiplier in the utility scoring must be a quantity the bot can
physically **see** — the open-net angle a shooter can hit, a defender's reach
vs. the puck's flight time, the goal mouth's projected width — not a curve
shaped to feel right (`1 - x/K`). A grounded model generalizes to situations
nobody tuned and stays honest when an upstream number moves; a magic curve is a
model you haven't built yet.

When a behavior is wrong, fix the **model** — give it the perception it's
missing. Do not bolt on a corrective multiplier or a hard positional gate: those
compensate for a model that isn't seeing something, and they rot.

Constants in an evaluator must be physical measurements (a reaction delay, a
reach, a body width), not shape parameters. *Feel* tunables — staging offsets,
difficulty knobs, how the game should play — are legitimately hand-picked; the
line is evaluation vs. feel, not "numbers are bad".

## One currency across the carrier's compete

SHOOT, PASS and CARRY are compared numerically, so all three price the shot
through the value seam (`AIShotValue` / `score_shoot_value`). Shots and passes
both release from a listed spot (`AIShotHolds`), each paying its pull's time
before the release and the odds the puck is still on the blade then; a pass
the puck already carries where it sits is priced from there, unpulled, since
that is where the press (`_load_ready`) fires it, and a shot's first hold is
the puck where the carry left it, which the press fires at once, where a pulled
hold's press waits for the puck to be on it (`_at_shot_hold`). A release priced
at one spot and fired from another is kept, by the model's own read, less
surely than it was priced. Leaving one leg on
a different model makes that leg win or lose on scale alone, and a hold priced in
the wrong model is a permanent veto on the other two. The committed shot is the
seam's own pick (aim and loft), so what is priced is what is fired.

The turnover COST is in the same currency as the gains it is subtracted from.
The carrier's gains are odds of scoring wherever he stands, so
`AICarrierField.turnover_cost` prices a loss as the opponent's possession of the
spot (`AIPossessionValue`), and passes `in_xg` to `counter_rush_cost`. What a spot
with no shot right now is worth — a turnover there, the carrier's search
horizon — is that one read, for either side. It is the better of the live
reads and the continuation (`AIPossessionValue.base_at`,
`docs/possession-floor-plan.md`): keeping the puck at a spot is worth a floor
by position plus a slot bonus, at the odds he can keep it at all, so it reads
below zero in our own end and a turnover deep in theirs costs nothing. A live
read's premium over the continuation where it ends goes stale with its time;
the continuation does not. The defence reads
a man on it too: `threat_of_carrier` (his shot, or his possession of the spot)
and `threat_of_feed` (his one-timer, or the lane × his possession), a candidate's
body pushed onto the read's defence for the one call. The outlet and breakout
roles stand where the lane to them × our possession of the spot is best, so
there is no second scale left to mix in.

The giveaway bars (`SHOT_MIN_VALUE` 0.05, `PASS_MIN_VALUE` 0.02) are scale-bound
to that seam — odds of scoring on today's goalie with a first shot. A pass's bar
is weighed against keeping the puck: when both reads of keeping it (the carry
and the drive-in) lose it where he stands, that loss comes off the bar, up to
the whole bar, leaving only settle doubt's raise. A pressured carrier with an
open man ahead is choosing between the pass and a turnover, and a 0.015 outlet
is not a giveaway next to that.

A pass's receiver is priced at the best of his shot off the feed, his straight
drive in, and the zone entries our possession of his spot is priced by, from
when the puck reaches him (`AICarrierField.entry_value`) — the read the defence
prices a feed to him by. He does not search, and a straight drive alone misses
every lane but the one at the net: a man taking a feed in stride at the blue
line with a defender in the middle is worth the lanes either side of him.

A caught feed is kept through its receiver's first play: the flight, his
settle, and the look up and release before he can move it again
(`AICarrierPassSearch.FIRST_PLAY_S`, the forecheck's clock for a pickup). Every
stick that gets to him by then is on the catch, so the defender on the passer
is on a teammate a stride beside him, and that pass moves the puck nowhere. A
one-timer holds it for none of that. Never end the read at the settle: a man a
stride off the passer's defender then catches it as safely as one across the
ice, his spot is worth what the passer's is, and the carrier hands the puck
sideways under the same stick (`test_pass_inherits_pressure.gd`).

## The score and the clock reweigh the currency, never the plays

The currency is odds of scoring, ours less theirs, and at most scores and times
the two halves are worth the same. `AIGameSituation` reads when they are not.
Every tier reads it alike.

**Behind, a goal against costs less than a goal for gains.** `concede_weight` is
that ratio in win odds: each side's remaining goals are Poisson at the match's
own scoring rate (blended with a prior), a level finish counts half, and the
weight is what one more against takes off our odds over what one more for adds.
It is 1 level, falls toward 0 as a deficit runs out of time, and is held at 1
ahead: a side protecting a lead is not modelled. It multiplies the cost half
where the compete subtracts one — the carrier's `turnover_cost` and
`counter_exposure_cost`, SUPPORT's counter-rush cost — so a trailing side's
riskier feeds, carries and stations are the same argmax over a cheaper loss.
Never add a "desperation" bonus to a play, and never lower a bar for it: the
bars are what the puck is worth to us, which a deficit does not change.

**Nothing carries over the horn.** A period ends on a faceoff, so a possession
is worth only what it pays out before then: `payout_share`, the odds its shot is
away by the horn when that shot comes at a steady rate
(`POSSESSION_PAYOUT_TAU_S`). The carrier's commit scales everything that keeps
the puck by it (carry, drive-in, pass, dump, the hold for a feed) and the two
giveaway bars with them, since the bars are the puck's worth. The clock it is
read on is the period's less a shot's own release and flight from where he
stands: whatever the puck is kept for still has to cross the line, and read on
the whole clock a carry toward the net out-values the shot until the horn. The shot now is
the one play that is not a possession: it keeps its whole value while it can
cross the line in time and is worth nothing once it cannot. A planned release
he cannot reach in time is no plan.

The host fills both onto the snapshot (`WorldSnapshot.period_left_s`,
`concede_weight_by_team`); with no clock running both read as no effect.

## Difficulty rides three independent axes

`BotSkillProfile` splits every tier knob onto one of three axes. Keeping them
separate is what makes tiers tunable without a rebalance cascade:

| axis | what it changes | knobs |
|---|---|---|
| **PRECISION** | how sharp the bot is | reaction delay, dispatch cadence, aim/timing error, settle doubt |
| **PACE** | how much time and space a human gets | pursuit standoff, anticipation lead, check aggression |
| **COGNITION** | which reads exist in its model at all | the bool gates |

Precision only shows up on the bot's *finish*. Pace is what a human feels on
**every** possession, which is why the two are separate dials — reach for pace
when a tier feels oppressive, precision when it finishes too well.

The pace knobs further split by what a lower tier concedes: standoff and
anticipation concede **space** (positioning); check aggression concedes
**threat** (physicality).

Two things deliberately outside the table. **Aim slew is not a tier knob** — a
bot slews its cursor at its build's lever-derived blade speed (`AISkaterCaps.blade_speed`),
so execution difficulty rides the bot's attribute build. Every knob is
denominated in seconds; the dispatch period is rounded to whole ticks at the
current rate.

Shot scatter (`shot_aim_error_rad`) acts on execution only: the compete prices a
spot through the value seam, which is a property of the chance rather than the
shooter, so a wobblier tier takes the same shots and misses more of them (#699).
The release timing (`shot_timing_error_s`) is the other way round: the hands'
hold moves WHERE the shot leaves, not its odds from there, so the compete prices
every shot over the hold it can be let go in (`AIBotMechanics.shot_hold_sample_s`,
whose samples average to `shot_lookahead_s`), a release that cannot leave in front
of the goal line counting as no shot. Left out, a lower tier at breakaway pace
decided to shoot from the spot it would have liked and released a metre or more
further in, on the keeper (#943). Never price it at the mean's spot alone: in
tight the odds fall off within a metre, and a hold carries a breakaway further
than that.

Tuning order, when a tier is wrong: if it plays like a pushover, raise the
precision knobs back toward Hard and let the pace knobs keep it beatable; if it
still feels superhuman, soften pace (standoff up, anticipation and aggression
down) before touching precision. If it makes plays a human wouldn't SEE rather
than plays it executes too well, that is settle doubt — raise the frac for a
higher bar, the τ for a longer one.

### Hesitation is a raised bar, never a timer

A lower tier is less sure of a puck it has just gained. That is expressed as
**settle doubt** (`BotSkillProfile.settle_penalty_frac`): a decaying fraction by
which a fresh carrier handicaps its own read of every ACTIVE option against that
option's *giveaway bar*. An obvious play out-values a raised bar on the first
tick; a marginal one waits for the doubt to drain. So the bot deliberates over
close calls and is decisive on clear ones — a tier reads as *less sure* rather
than *laggier*.

Charge it against the **bar**, never against the carry it competes with. The
stand-still carry candidate is by construction worth the same as firing from
where the bot stands, so a handicap inside the fire-vs-carry compete can only be
a uniform delay — it holds the doorstep tap-in exactly as hard as the hopeless
point shot, which is the flat "may not commit for N seconds" gate this rule
exists to rule out. The decay is exp(-t/τ) and never reaches exactly zero: that
is harmless against an absolute bar, but inside the compete, where stand-still
ties fire exactly, any residual penalty would suppress firing forever.

### The rule that keeps cognition gates honest

A gate may only remove an **input** the evaluator consumes (perception — the
lower tier scores with less information) or remove an **option** from the
compete (repertoire — the play simply isn't considered).

A gate must **never** corrupt a shared evaluator per tier. No difficulty-scaled
fudge factors inside the scoring, no tier-aware constants in the models. This is
what lets one set of evaluators serve every tier and stay unit-testable.

Normal and Hard deliberately run **all gates open** — they are the same player
separated only by continuous tuning, so the gap reads as "sharper" rather than
"knows moves the other doesn't". Easy is where gates close.

## A defensive stand is a moving frame, not a spot

Everything a defensive role computes — the gap ladder's stand, the angling
shade, a cover point, a backchecker's hip — RIDES an opponent and sweeps toward
our net at his pace. So the role publishes the stand's own velocity
(`RoleDecision.target_velocity`) and the steering flies the route in that frame
(`AISteering`, moving-frame pursuit): the commanded velocity is the stand's plus
a closing term that is spent by the time you arrive, so an approach ends
*matched* to the play rather than stopped in front of it. Flown as a parked
point, a defender could only defend from ice he was already standing on: one
starting 20 m off his stand meets the carrier at ~10 m/s of relative speed.

Three consequences:

- **Price a stand at the ride it is skated at.** A candidate pushed onto a
  possession read standing still is a man a carrier at speed out-skates
  (`AICarrySpace`'s escape credit), so only the end of his drive — the crease —
  would read as covering it, and the argmax walks the pressurer in.
  `carrier_best_option` takes the candidate's velocity; PRESSURE passes its
  `stand_ride_velocity` (`test_role_pressure.gd`).
- **Do not bound a route by placing the stand defensively** (a step-up plan, an
  approach-speed limit). The route already regulates its own approach, so a
  placement bound on top is two controllers on one axis: the stand lands where
  the defender already stands and he never closes on anybody. A bound on what
  the route may COMMAND is a different thing — the stand stays where it is and
  the frame still closes on him — and that is where the retreat floor and the
  advance cap live (below).
- **The incumbent rides too.** The argmax's switch-hysteresis incumbent is the
  last stand carried on at its velocity since (`RoleContext.prev_role_target`).
  Left where it was picked, it falls a metre behind a carrier every tenth of a
  second, and with the switch margin on it the defender keeps re-picking a
  spot the carrier has skated away from, his route pulling him back to it.
- **A ride velocity is a commitment with no terminating condition.** A stand only
  gets one when the role really produced a stand. A degenerate "hold where you
  are" fallback that also rides a man matches his velocity forever — out through
  the end boards. `AISteering.is_rideable_anchor` is the structural backstop; the
  role is still expected not to publish one it did not earn.

Both halves are pinned by `tests/slow/ai/test_defensive_routing.gd` (share of
time in shape, and whether a defence pair gets blown by) and
`test_rush_gap_discipline.gd` (up-ice speed and excursion at the meet). They
measure the BODY over multi-second rushes, which is the only honest home for a
claim about a route — a single dispatch cannot see one.

## DZONE is a shape, not a location

The raw possession table flips to DZONE the instant the puck crosses our blue
line with an opponent carrying. Slotting on that alone re-slots still-
backchecking forwards onto zone posts and dissolves the backcheck at the line, so
the brain holds the rush/recovery shape until the bodies the coverage assumes
have arrived (`AIRushRead.coverage_ready`, gated by
`AIPossessionState.coverage_read`). Get back, get set, THEN take your man.

Three rules keep the gate honest:

- **Parity, not everybody**, capped at the bodies we have. Requiring every body
  makes four home bots wait on a fifth who is late, and a team genuinely a man
  short (a human who will not backcheck, a ghosted bot) would never satisfy it.
  Once the numbers are even the late man joins as a layer for free: the bodies
  already home win the important jobs in the soonest-to-arrive election, and
  the straggler inherits the leftover.
- **Bots only.** A loafing human must not inflate a requirement he will not
  satisfy, nor count toward the cap.
- **No coverage clause, and no time floor.** Asking whether men are already
  covered is a MAN-coverage test gating entry into a ZONE, and a correctly
  executed zone fails it — so the gate could never be satisfied by the shape it
  gates, and a time floor would end up doing all the work. A home-ness predicate
  is monotone in the recovery it waits on, so it clears on its own.

The gate is asymmetric on purpose. Becoming UNSET is instant, while leaving
coverage takes a sustained stretch, because a body straddling the blue line to
pressure the point is not a broken structure.

## A draw is nobody's puck until somebody has it

Both teams stand level round a faceoff dot, so a man sent up the ice by a touch
leaves his side short when the next stick takes it back. `AIDrawRead` calls the
draw **live** from the drop until a carrier of either side has been left alone
long enough to make a play, or the puck has left the scramble. While it is:

- Off a dot between the lines the brain holds the NEUTRAL shape whoever last
  touched the puck, and never forechecks (`AIDrawRead.shape`). A touch of ours
  is not an attack: the shape seats him as the CARRIER in the chaser's place and
  everybody else stays where the loose puck had them. Our own zone's shapes
  stand.
- The D hold the spots they lined up on (`AIRoleDefenseman._hold_faceoff_spot`):
  the back pair its depth behind the dot, or our line when that is deeper (off
  a dot beside their line the spots are at centre ice), the points their place on
  the line, unwalked and unpinched. Off a dot beside our line the blue-line post is *up
  the ice* of where the back pair lined up, and skating to it spends the only
  gap there is.
- Lost off a dot between the lines, the deepest of us skates for our line until
  the draw is over (`AIBackLineStands.start_home`), and transition defence takes
  him from there with his feet moving. The gap ladder alone stops him: it reads a
  carrier still collecting the puck as no threat, and he is flat-footed when that
  man gets going.

`.claude/hooks/measure-faceoff-rushes.sh` is the measurement.

## Forecheck or set up

Their puck in their zone is a forecheck only while we can pressure it: our
soonest forechecker's blade on the puck before its carrier can make his first
play. A man with time to look up makes the stretch pass past an aggressive
forecheck, so `AIForecheckRead` prices exactly that time — the pickup and its
settle for a loose puck, his read (`CARRIER_READ_S`, a choice reaction set by feel, less
what he has already had of it free; the brain counts that) and the release window —
and the brain runs FORECHECK while we beat it, TRANS_DEFENSE (the set
neutral-zone shape) once we cannot. So a dump, a strip or a turnover we are on
when they collect it is forechecked, and a D who has had the puck settled
behind his net is not: the 1-1-3 waits for him. In 5v5 a D counts only as far
down the wall as the strong D's pinch goes; F1 is a forward. A loose puck is
raced on its path, from where it is first played, a tie counted as ours (a 50/50
in their end is gone after). The hysteresis sits on the margin
(`ENTER_MARGIN_S` / `HOLD_MARGIN_S`), not on the shape, for the reason the
recovery race's does.

**His read runs only while he is free.** A carrier protecting the puck from a
stick is not reading the ice, so a man of ours on him — his blade on the carrier
inside a release window (`carrier_pressured`) — restarts it, and once free he
has to look up again. Counting the whole hold instead, a settled carrier was
never forechecked again: past `CARRIER_READ_S` the margin is the release window
alone, under `ENTER_MARGIN_S` with our stick already on him.

**A forecheck we are running is held while dropping back buys nothing yet.** The
set shape is there so their first play cannot beat our back line, and deep in
their end it may not be able to: their soonest play to our blue line (a carry,
or a pass to a man once his first play is away, the puck at its launch speed,
and the man's skate there, at the line no sooner than both) against our back
line set on it (5v5 the D pair; 3v3 our second man, the two of the 1-2). While
our line is set first (`depth_margin_s` over `HOLD_MARGIN_S`), the forecheck
stands. It never starts one: with nobody near the puck it would send F1 the
length of their zone after a man he cannot reach.

Never price it as catching him before he skates the puck out: a retriever deep
in his corner is a long skate from his line, so that race reads a forechecker
from our own end as on him, and every stretch pass beats it.

**A dump-in opens the forecheck at the release.** The point of dumping it is the
forecheck it starts, so our release from a carry outside their zone, untouched
since, is raced the same way while it flies (`TeamBrain._read_dump_in`): FORECHECK
when we win it or are on whoever plays it before he can move it, TRANS_DEFENSE
when he has the time, and the possession table's shape when it is played before their line
(a feed taken in the neutral zone). The same release inside their zone — a pass,
a shot gone wide — keeps the attack's shape. Who released it and from where is
all the read uses; whom it was meant for is never published.

**The forecheck is the 1-2-2** (3v3: the 1-1-1). F1 pressures the puck (PRESSURE);
F2 reacts in front of their net (`F2_NET`: the breakout argmax centred in the
slot, where the reverse and the net-front outlet run);
F3 supports on the near wall (5v5 `F3_WALL`, the same argmax at half-wall height,
who also fills the strong point while its D pinches; 3v3 `F3_HIGH`, high on the
near wall at their line); the D pair holds their line, ready.

**The second layer takes ice off the breakout, not threat off our net.** F2 and
F3_WALL stand where their body leaves the breakout least
(`AIRoleForecheck._breakout_on_offer`): each outlet's feed at the odds its lane
is open × the ice it gains toward our end, plus the carrier's own skate out to
their line, read as a lane at a skater's pace. Never score it by the feed's
threat to our net: from their end that is nothing for every outlet, every spot
scores alike, and both forwards stand where the draw left them while the
carrier skates it out between them.
Each read is centred at its post's depth and never deeper in their zone than
the puck (`_read_depth_m`): a breakout runs from the puck toward our end, so
ice behind it takes nothing off it. Centred on the posts alone, a carrier our
high forward closed at their blue line turned the shape to a forecheck that
sent F2 to their net front and F3 to their half-wall, both skating up the ice
past him (`tests/instruments/ai/test_wall_carry_vs_the_set_shape.gd`).

**The 2-1-2 sends two.** A 5v5 team may play it instead (`AITeamTactics`): F1
the same, `F2_DEEP` down low on the far side where the reverse goes, and
`F3_SLOT` alone up the middle, both on the second layer's argmax. F3_SLOT elects
ahead of F2_DEEP, since two low with nobody behind them is the one way it is
beaten clean, and covers the strong D's pinch as F3_WALL does
(`AIRoleForecheck.pinch_filler_slot`).

**The set shape is the 1-1-3** (3v3: the 1-2), **filled from the back.** Our line's
posts elect first, each with a deadline — the carrier's arrival there less the
brake margin — so whoever can be set there in time holds it whatever his
position, a body already deeper than the line always can, and a team caught
short fills the line before it fills anything up the ice. When nobody can be
set on a post in time, it goes to the soonest body goal-side of the carrier,
from any group: a man behind the play is soonest to the spot only because the
carrier is already past it, and handing him the carrier leaves nobody on him
(`test_five_on_five_set_shape.gd` runs the whole shape against a three-man
break). A post nobody can be on in time is a line already lost, and its holder
rides the carrier back rather than holding it: a body already past the line,
or skating back goal-side of the carrier within a stick of level with him,
meets the deadline and races only his trip across to its lane, so the man
riding the carrier back in the strong lane keeps him whichever of the pair
crosses the post's depth first, and in 5v5 such a body takes no home-side bias,
which decides the rest state. Raced up to the post, he has the most momentum to
brake out, and the carrier went to the slower man in the middle while he
drifted off to it (`test_role_slots.gd`, `test_role_slots_5v5.gd`). The jobs:

- **In 5v5 the D keep the line they are on until something takes it off them.**
  Whether F1 can pressure the puck picks the shape; it does not send the D home.
  A D already on their line holds it in his lane, keep-ins included, while the
  puck is in their zone (`AIRoleDefenseman.hold_line_in_set_shape`), and starts
  the jobs below once the carrier is inside the gap he has to keep on him or a
  man of theirs is behind him: any man, though a forward of ours is home, since
  the stretch pass is what this shape is for. Never a trip back up to the line,
  and never a man down.
- `BACK_STRONG` owns the carrier — in 5v5, unless the brain names `BACK_MID`
  (`AIRoleSlots.owns_back_line_carrier`, `AIRoleSlots.back_line_owner`).
  A carrier in a lane, his lead outside both D, is the D's on that side
  (`AIRoleSlots.lane_owner`, off his lead), at any pace: the D-to-D switch, the
  D on the side he picks taking him and the other sliding behind. While his
  lead runs between the pair (`AIRoleSlots.lead_splits`) and he comes at our
  net at pace, the back-line D whose stick gets onto his line farthest out owns
  him (`AIRoleSlots.carrier_owner`, the election DZONE keeps), so a carrier up
  the middle is the D in front of him, and the strong D keeps the strong lane
  as `BACK_WEAK` keeps the weak one (`AIRoleNeutralZone.decide_back_lane`).
  Never the cut-off for a man in a lane: the higher D of the pair is farthest
  out on any line, so a winger down the wall drew the middle D across above
  his partner, and the man driving the middle went through the ice he left
  (`test_team_brain.gd`). With the puck in flight the D who had him keeps him. Never `BACK_STRONG`'s label: the posts mirror
  whenever the strong side flips, and a carrier drifting through the middle
  turned the man on him away and sent his partner across, while keeping him
  with whoever had him lost the switch. Until the carrier picks a side, while
  his lead runs between the pair, both D play him
  (`AIBackLineStands.bracket_side`): the carrier's D on his line at the
  ladder's gap, his partner a stick off it on his own side, each skated
  straight to rather than through `depth_first`. Once the ladder steps up on a
  stalled carrier, one D steps up and the partner goes back to his own job: two
  stepping up together leave the men still at speed behind them. The stand is
  sized from the carrier alone, so the route is bounded by the men still at
  speed beside him (`AIBackLineRunners.hold_depth`): while an attacker coming
  at pace whom no teammate is goal-side of would gain all the depth the D holds
  on him, were the D to settle to the pace his stand rides at, the route
  commands at least that runner's pace toward our net, down to the house gate.
  A carrier who slows at our line otherwise brakes his D flat while the winger
  takes the pass at speed behind him. That is the coached 3-on-2 —
  make him pick a side, no seam between the D — and it replaces the one-man
  cross to the middle, which gave up the crossing D's depth on the wingers and
  his lane to the pass (`test_five_on_five_set_shape.gd`). Crossing
  to a middle carrier from the strong post leaves the strong lane to the pass,
  and holding the lane instead leaves the seam between the D to the carrier
  (`test_five_on_five_set_shape.gd`). The carrier's D **stands him up at our line**: while even a
  man standing on the line would make his retreat in time (the stand priced with
  a standing start's ramp cushion is still up-ice of it) and he does not yet owe
  the carrier his pace ("Speed first", below), he waits on it, inside the dots,
  and the carrier comes to him. Then the gap ladder and its route as
  below. A back man deeper in the zone steps up to the line only if he can be
  set on it before the carrier eats that slack: arriving with up-ice momentum is
  how he gets walked into his net (`test_defensive_routing.gd`). A man already
  riding the retreat, or caught out in front of the carrier, rides the ladder
  back instead — holding the line from there brakes him flat-footed in front of
  a carrier at speed (`test_speed_rush_defence.gd`); a stalled carrier is still
  stepped up on.
- The D of the pair who does not own the carrier holds the middle, whatever
  his label: `BACK_MID`, and `BACK_STRONG` too while his partner's carrier is
  down a wing (`AIBackLineStands.carrier_in_a_wing`, his lead outside the band
  a middle driver is picked up in). Only with the carrier in the middle
  himself does a `BACK_STRONG` who is not on him keep the strong lane. Never
  give the middle to the label: the pair's labels follow their posts, so a D
  who took a winger at the wall as `BACK_MID` left `BACK_STRONG` at the strong
  post beside him, and the man driving the middle went by on his far side
  (`test_role_rush_d.gd`, `test_five_on_five_set_shape.gd`).
- `BACK_MID` holds the middle of our line behind him and the feed across is HIS:
  `BACK_STRONG` plays the pass (the odd-man lane fan) only while nobody holds the
  middle. Two bodies reading one pass leaves the carrier walking in. The man he
  picks up driving the middle he rides with the carrier's own retreat floor,
  read against that man (`AIRoleRushD.set_retreat_floor`'s `threat_peer`): with a
  gap, held at the net-front box's top; on him, in to the net front. Never hold his STAND
  out at the gate instead: on an odd-man rush the zone coverage is not home to
  take the man there, the ride pulls him in while the stand pulls him back, and
  the driver reaches the crease a stride goal-side of him
  (`test_odd_man_net_drive.gd`). He picks that man up as far outside his ice as
  the man would gain on him while he builds to his pace (the ramp cushion,
  `AIRushSort.in_my_ice`), and until the man is in his ice he matches him from his
  own lane: picked up only on arrival, a driver at pace is past a D still
  skating his post's, and crossing to him up the ice draws the pair into
  trading men.
- `BACK_WEAK` (5v5) the weak lane, and the man in it.
- **The rush is sorted once** (5v5, `AIRushSort.sort`, run by the brain and read
  back as the threat partition is): one list of picks, the net first. The D who
  has the middle's job takes the man soonest to our net through the middle, his
  partner on a middle carrier the strong lane's, `BACK_WEAK` the weak lane's
  (the middle's before the wall's while no D is home there), `NZ_MID` whoever
  is left, and a `BACK_WEAK` with nobody a second man through the middle. A man
  spare is the latest, never the one driving the net. A body still on his way
  back has nobody, and the passer of a puck in flight stays with whoever had
  him. Never let the roles pick for themselves: by the most central, the D left
  the driver for the trailer behind him, and `NZ_MID`'s nearest man on the ice
  was always somebody's already, so their winger was nobody's with one of ours
  free (`test_rush_sort.gd`). Each takes his man up once he is in his ice, or
  as much sooner as the man would gain on him (`AIRushSort.in_my_ice`), and
  until then from his own lane and no further out than our line
  (`AIRushSort.cover_man`); `NZ_MID` does so from his post up the ice too. 3v3
  has no list: its middle man takes the most central (`_mid_lane_man_peer`) and
  a `BACK_STRONG` on the strong lane the nearest in it bar that man.
- The back line moves with the carrier only as far as the gap and the ramp
  require (`AIRoleNeutralZone.back_line_depth_m`), never past the house gate, and
  a back man's ice is his post plus a cover envelope: covering a man still up the ice walks the line out to escort him.
- `NZ_F1` steers from in front while the carrier is in their half — the angled
  stand, no deeper into their zone than their circle tops (the forecheck we did
  not take) and not past the red line — closes a carrier the boards pin ("The
  wall squeeze"), then runs him down from behind.
  `NZ_MID` (5v5) holds mid-ice a layer up from our line, then comes back through
  the middle. Of the forwards the line leaves, the high man is the soonest to
  the puck and elects first; the middle post is raced where its holder stands
  (`AIRoleNeutralZone.mid_x`). Never elect the middle first: the high man's
  steer backs him toward centre ice, so he read as soonest to the middle post,
  the two traded labels mid-carry, and the man closing on the carrier turned
  away from him (`tests/instruments/ai/test_wall_carry_vs_the_set_shape.gd`).

## The rush fills the lanes the carrier leaves

On a 5v5 rush (TRANS_OFFENSE) the two lane slots fill the two of the three
lanes the carrier is not in: both wings round a carrier up the middle, the
middle and the far wing round one on a wall. A man driving the middle pushes
their D off the line and opens the entry; two men outside with the carrier on
one wall double his lane and leave the middle empty. The carrier's lane is the
brain's read (`AIRoleRushLane.carrier_lane`, hysteretic, held while the puck is
loose), so the slot election and the role agree on it. LANE_L is always the
left of the two, so a lane change swaps where the fillers go, never which of
them goes. The TRAILER (any group) is the activating fourth man: a D joins
the rush when a forward carries; DVALVE stays home.

## The defensive verbs

A defensive role should read as *pick who is mine, call a verb, add my extras*.
Three verbs exist as shared code; the roles compose them.

| verb | seam | callers |
|---|---|---|
| **cover a threat** — take the ice between him and our net, in the feed lane, riding him | `AIDefensiveVerbs.cover_threat` | MARK, the 5v5 zone soft-lock, BACK_MID, BACK_WEAK, NZ_MID |
| **close the carrier** — read his approach, hold the ladder's gap, angle him off the middle | `read_carrier_approach` + `carrier_stand` | PRESSURE, BACK_STRONG, NZ_F1's steer, MARK's spare marker a rung deeper, and the read alone for NZ_F1's backcheck |
| **go get the puck** — race it, or hold the pre-contain stand when somebody else has won it | `AIDefensiveVerbs.chase_puck` | CHASE |

`AICarrierApproach` is the carrier half's subject: his position and velocity, the
line he retreats us down, the route he has left, and his pace along it, filled
into caller-owned scratch.

Two things deliberately do NOT go through the second verb. **NZ_F1's backcheck
takes the hip, unangled** — a backchecker is behind the play and catching up, so he has
no inside to take; he shares the read and places his own target. And **PRESSURE
cannot simply call a verb that fills the decision**, because its argmax sits
between the stand and the answer: it consumes `carrier_stand` as the ring's
centre and `inside_dir` / `inside_shade_m` as a floor on the candidates, then
sets the target itself. Outside a forecheck its ROUTE is BACK_STRONG's
(`depth_first`, the retreat floor, `set_advance_cap`), so the argmax picks the
bearing and nothing about how the body skates there changes at the line; a
forechecker (the carrier in his own zone) has no retreat to manage.

A loose puck is not a fourth subject — it is a carrier nobody is holding. Both
of the first two verbs reach it through `resolve_defensive_play_ref`, which
answers with the puck when no one carries. `chase_puck`'s DECLINE branch is the
closing verb applied to the puck (`fill_approach` on the puck, then
`carrier_stand`), so the pre-contain point is exactly the stand BACK_STRONG will want
when possession flips.

The election of WHICH body runs the race is not part of the verb and stays in
`AILoosePuckChase` / `GameManager` — the verb answers "do I go", the election
answers "am I the one who may".

**The pressurer's extra is his stick on the puck's path, or a lift.** A poke is
any blade of ours within the poke radius of the carried puck, with no swing and
no button (`PuckInteractionRules.check_poke`), so the stick costs nothing to
have there and goes where the puck is going, not where it is
(`AIStickPathRead`): the first point of the puck's dead-reckoned path his
blade, slewing across his own skating, gets to no later than the puck; with
none in time, the carrier's line to our net where it comes into his reach, the
ice he has to skate the puck through. Never a discrete jab on a timer: a blade
that comes back off the puck between stabs is a gap the carry skates through.
The target is held inside the reach edges of the line his hips are on
(`FacingRules.reach_edge`), so the stick never pivots him; while a turn to skate
is still to come, the route's cursor makes that pivot and the stick waits. In
our house the lane point is held out of the shooting lane as any parked blade
is (`_deflect_safe_aim_dir`). `AIStickLiftRead` turns the reach-in into a stick
lift exactly when the carrier's body stands on the line to the puck and the
shaft's liftable point is still in reach. Reading the path is the
`reads_puck_path` cognition gate and the lift the `lifts_sticks` one, both
closed on Easy: its stick reads only where the puck and its own body are now, so
a carrier skating past outruns it, and a shielded puck draws a jab, never a
lift. The game's poke reads no body (`check_poke`), so a shield is worth only
the distance it puts the puck from the stick, and the carrier's protect read
prices it so: against a man whose stick reaches the back hip it buys nothing.

The cursor that carries the stick is a facing aim: it sits on the aim ring
toward its point (`AIBotMechanics.CARRY_BLADE_AIM_FORWARD_M`), so the blade is
on a point only when the point is that far off his body. Getting the puck there
is the stand's job (`AIRolePressure._gap_to_the_puck`, below), never the read's:
a path point a stick's length away is a direction to it. The lift and the tie
are started only on a shaft that blade gets to (`AIBotMechanics.STICK_HELD_M`
plus the lift's radius, or the tie's contact): from further off, the button
held for one that cannot land takes the stick off the ice for nothing.

**A defensive-zone coverer's extra is the stick tie** (`AIStickTieRead`), and its
price is its own stick. The man is tied only while the puck is coming to him — a loose
puck whose path reaches his blade, or his carrier with a pass lane no defender's
stick reaches — and only when the coverer's free stick could not have stopped it,
with the man's shaft in reach, and he holds it while that stays true. A puck
already at the man's blade starts no tie — loose for a tick under his own
stickhandle or a contested pickup, it is his puck, not a feed — but a tie already
made holds through the arrival, which is the reception it exists to deny. His blade
follows the man's stick through a lag of `StickCheckRules.TIE_LAG_BUDGET_S` —
what a human holder sees it late by over the network — so a bot holding a tie is
beaten by the same jukes a human would be. A tied attacker the feed is coming to
pulls his stick straight away; one it isn't coming to holds on, keeping that
defender's stick out of the play. Both halves are the `ties_sticks` cognition
gate, closed on Easy. The tie reads the covered man from
`RoleDecision.locked_man_pid`, which MARK and the 5v5 zone roles set and
`cover_threat` deliberately does not: BACK_MID, BACK_WEAK and NZ_MID cover a man in
transition, where the stick belongs in the passing lane, so they publish no lock
and never tie.

**On the boards a man is held with the body** (`apply_board_play`, every tick
after dispatch; `BoardWallRules`' squeeze). Leaned on a man at the wall who has
the puck or stands over it, from his open-ice side, a bot puts the body into him
(Ctrl, the stick toward him) while holding him is what is coached: our support
beats theirs to the puck (the same momentum-blind top-speed bound for both
sides), or it is our own end and the hold kills the play; never as the last man
back outside it. It rides the PACE physicality knob (`check_aggression`, zero on
Easy), not a cognition gate. A bot held there pushes back into the man and out
along the wall in equal parts, which unloads the squeeze, and lets the button up
whenever its drive has re-armed so the next press is a shove. A carrier at the
wall with an engaged checker coming square answers him as coached, bracing last
(`AIPinThreatRead`): he skates out of the checker's line along the wall if he
gets past the offset where the hit stops being square before contact, and holds
the commit only when he can't. Bracing costs the commit's grip and stride, so it
is never free insurance. Read through the tier's perception delay, a fast square
drive catches him still thinking he has time, and a slow approach gives him time
to leave. The `protects_the_puck` cognition gate, which a held carrier's push
back rides too.

**Any defender meets a carrier skating into him with the shoulder**
(`AIStandUpRead`, applied by `SkaterAgentStandUp` after dispatch): Ctrl held
inside `MEET_S` of contact when, committed, the contact rocks him. It is not
the body-check commit — nothing is chased and no containment is given up,
because by then the contact is happening anyway; it only makes a carrier who
skates into a set defender meet a check rather than a bump. It rides
`check_aggression` (zero on Easy).

**Any defender's extra is the shot block** (`AIShotBlockRead`, applied by
`SkaterAgentShotBlock` every tick after dispatch). He drops into it when an
opponent in our end winds up and we stand on the line from the release to our
net, the shot is still under the block's seal when it reaches us (his replicated
loft rung under gravity), and we are not inside the room our goalie needs to see
around a screen. A man winding up without the puck is a shot only once a loose
puck's path reaches his blade — the feed released, or one lying there — and his
release is that blade: a one-timer waiting on a pass that has not been made is
not blocked, and the block goes down as fast as the pass can be seen leaving.
He stays down while the released puck is still coming through us. The dive is rarer: only the lone defender back, goal-side (INSIDE, with
`AIRushRead.back_count` 1), against two or more, the carrier inside shooting
range in front of our goal line where our goalie can take him, dives across a
pass lane past his standing reach: his stick, plus what he skates toward the lane
while the pass travels to it from rest across it. The dive must still reach the
lane, and no teammate may be nearer it. A beaten defender, or one with a second
man back, stays on his feet and in the play. Both are the `blocks_shots`
cognition gate, closed on Easy.

**The coverer's other extra is the press** (`AIPressRead`, applied by
`SkaterAgentPress` after every other body and stick pass). Within
`STEP_IN_M` of the man who screens our goalie, he holds Ctrl and drives into him
when the pair's motion the host would lay (`PressRules` on the man's replicated
facing, posture, brake, stagger and intent) moves him off the sightline within
`READ_S`, by the goalie's own body test (`AIScreenRead`). The push runs along
the line through the man, so it clears a screen only from the side that moves
him off it; getting to that side is the role's.
A held tie keeps its stick through the press. It rides `check_aggression`. A
screener in their end with a defender on him digs in, braking in the stance,
whose anchored stop holds an equal man's drive; a carrier skating into a man
who stands him up holds Ctrl, the brace, when the pair moves his way harder
with his body in it (`AIPressRead.pair_accel`, with against without). Both ride
the `protects_the_puck` gate.

**The lean's grip is read the same way** (`PressRules.grip_force`, through
`AIPressRead.grip_m_s2`). A coverer leaned on his man at our net holds him (Ctrl,
skating into him) when the man is off the puck, not engaged and skating off him toward our net
(`leaving_toward`), they have the puck, and the grip his lean lays reaches what
the man's stride off him needs (`leaving_m_s2`): a hold that does not reach
gives up the stick for a man who slips anyway. The hold is a beat
(`PressRules.PART_HOLD_S`), so it is spent only on a man getting inside the
coverer; one leaving any other way is followed with the stick down. A tie or a lift under way keeps
the stick instead. It rides `check_aggression`. A bot skating somewhere with an
engaged opponent's lean holding him holds Ctrl himself, which the grip does not
hold, only while his stick has no work (off the puck, not set for a feed or a
tip); it rides `protects_the_puck`.

**In their end the net front is fought for.** FINISHER / NET_FRONT price a
station in front of each shot of ours (the carrier's now, and each teammate's
off a feed, at the lane to him) by what a body there adds to the shot the keeper
would save, NET_FRONT by that and the tip alone, in front of the puck alone,
never a feed to him nor a teammate's shot off one (a lane opening or closing
moved either by more than any hold, and sent him spot to spot faster than he
could reach one): the screen field's share turned into goals, and of the saves left,
his share of the rebound, raced against everyone else (`AIReboundValue`'s
`fill` once, `value_with` per station). They publish the station they hold
when it is worth anything in front (`RoleDecision.battle_spot`), whatever else
it is worth: a man at the slot's top keeps the net front's ice worth holding
while the carrier works the wall, and their D standing inside is a man to move.
A net-front station is held by what it is (`RoleDecision.station_key`: the
shot it is in front of, and how), wherever its shooter has taken it since.
NET_FRONT's stations, while the carrier has a shot, are on that shot's line,
so they move only with the shooter's angle: the crease top
(`AIRoleFinisher.TIP_STATION_DIST_M` out) and, a stride or more further out,
the depth the screen field measured that release's screen worth most at
(`AIScreenField.best_station_along`), each held by its key. Three stations a couple of metres apart sent him
between them about twice a second, and the best point along the whole line ran
between the crease and the screen's depth, so neither held him.
Never hold one by its place: the ice worth holding moves with the play, and
held where it stood it went stale, half as valuable, and he re-picked 2.3 m a
time almost once a second.
With no teammate carrying (our pass in flight, a loose puck) every station's
shooter is unknown, so the station last read stands and is still skated to
(`RoleContext.prev_role_target`). Never hold him on his own body instead: a man
on his way to a station then stops short of it for as long as each pass flies.
The press pass then wins it while one of ours carries the puck (skating into a man who
stands on it short of contact, `CLOSE_IN_M`, rather than stopping at the spot
his body holds), never with it loose: the press takes the stick off the ice, and the rebound it was won for
goes to the man it moved (`SkaterAgentPress._win_the_spot`): a man of theirs
nearer the spot, within `STEP_IN_M`, is pressed when the push moves him off it by both
bodies' width. Never value a screen off the line: the field measured a body
0.4 m off it adding nothing, because the keeper looks round it.

### The three facts a station reads, and the one that stays unread

**CONTROL** (`AIRushRead.pressure_eta_s`) drives NEITHER the hold decision nor
the station leash, and must not be wired to either. Contested control with nobody
behind you gives a retreat nothing to cover, so it cannot send bodies home; and
shrinking the leash under pressure turns an outer bound into an attractor that
drags a POINT into the corner. The pressure-dependent "give close support under
heavy pressure" belongs to SUPPORT's own positioning, which already prices
pressure. **SUPPORT** (`has_support_behind`) and **NUMBERS** (an attacker behind
my stand) are the two that bind.

**Support behind is a race home.** A teammate is behind me when his trip to our
net is shorter than mine and than the puck's (its carrier's, or a man's setting
off from a loose one), each on the arrival clock from where he is and how he is
moving. Never read it as depth down the ice: a carrier low in the corner is
level with our net front, so by depth the man on him is the last man back with
a teammate standing in the slot. And never as distance alone: a teammate nearer
our net who is skating away up the ice is not home first, and one a stride
further out who is skating back is.

The D-vs-forward asymmetry needs **no per-position appetite scalar** — it emerges
from who is physically rearmost. In an O-zone cycle the POINTS are the rearmost
bodies (~9 m from our blue line), so they read no support and respect any man who
gets behind them: they ARE the last layer. F3's high-slot float sits ~8 m further
up-ice, reads the points as support, and holds.

And when the read says back off, the target is **not home**. Better a 3-on-2 than
a pinch that becomes a 3-on-1: backing off restores a NUMBERS LAYER and then
stops.

### The play-connection leash

`pull_into_play` is the bound nothing else supplies. Every other bound pulls a
station toward home, so without it no term can ever say "you have left the
attack" — it is what makes the support triangle CONTRACT under pressure instead
of stretching. It is denominated in a FLIGHT TIME rather than metres, because
support is defined by whether a pass is on. It applies only while WE possess and
only to a HOLDING station: clamping a legitimate recovery back up-ice toward the
puck would undo the coverage the numbers read just called for.

### A pinch is priced on both halves, and its cover is another role's read

The back layer leaves the line in two ways. A **keep-in**
(`AIRoleDefenseman.wall_rim_keepin`) costs it nothing — the stand is still the
line, just out in the wall lane where the puck's predicted path crosses it — so
every line station runs it: the points, the forecheck pair, 3v3's F3. A **pinch**
goes down the wall to keep the puck in, onto their man as he plays it between
the line and the half-wall. It is the O-zone strong point's play on a puck we
are losing up his wall as much as the forecheck pair's on a carrier bottled
there, and it is gated on WINNING it and on COVERING it (nobody behind my stand,
my partner on the line, a forward able to take my point inside
`LATE_MAN_WINDOW_S`). Winning a carrier is reaching him before his skating gets
the puck to the line; winning a loose puck is my blade on its collector before
his first play is away (`AIForecheckRead.read_loose`, the forecheck's own
pressure read), and a loose puck we collect first is the chase election's, not
a pinch. Only the strong-side D makes it; never both.

The cover is not the pinching D's to arrange. It is keyed on the one fact every
teammate can see — the strong D is deeper than any stand his slot takes — and each
role reads it for itself: the weak D holds the middle of the line, HIGH_SLOT /
F3_WALL takes the vacated point. So it fires however he got deep (pinch, chase,
battle), and releases when he is back. The D slots race the lateral trip
(`SlotSpec.lateral_race`) precisely so a pinching D keeps his job while it runs.
While a D is that deep, HIGH_SLOT is elected by the race to his point, by any
forward (`AIRoleSlots5._race_the_high_slot_to_a_vacated_point`), since that is
where its holder is sent. Raced to its post in the slot, a D who lost the puck
low left the label on a winger at the far post, who skated the length of the
zone up past the forward already beside the point.

**A D who carries off his point is covered by the election, once.** He holds
CARRIER, not a point, so no role can read his slot. His own point (the one
nearer him) is raced for by the forwards, on the whole trip up to it and ahead
of the net front and the high slot, and his partner keeps the other
(`AIRoleSlots5._settle_the_carriers_point`). A point a forward holds is the
cover already made, so HIGH_SLOT's read leaves it alone
(`AIRoleDefenseman.point_vacated`). Never hand the one D left the points in
their listed order: the strong point is the carrier's, so his partner crossed
the ice to stand behind him, the weak point he left went to whichever forward
the low jobs had not taken, and the high slot filled the strong point on top of
both, four high and one low (`tests/slow/ai/test_ozone_spacing.gd`;
`tests/instruments/ai/test_ozone_spread_sweep.gd` runs more starts).

### A team picks a system for each phase

`AITeamTactics` holds one choice a phase: neutral zone (1-1-3, 1-2-2, 1-3-1),
forecheck (1-2-2, 2-1-2), our own zone (hybrid, man to man, box and one) and
power play (1-3-1, umbrella). `TeamTacticsRegistry` reads each club's from
`data/team_tactics.json`, the lobby's Team Options may replace it for a match
(`NetworkManager.team_options_of`), and `TeamBrain.set_tactics` takes it before the
puck drops.

- **A phase reads its own choice and no other**, which is what makes every
  combination a team (`test_team_tactics.gd` seats them all). A read that needs
  two phases' systems is a sign the job belongs to one of them.
- **5v5 with nobody short only.** 3v3 has no systems, and a team a man down
  plays the wedge and the 1-3 whatever it plays at five.
- **A system is posts first.** They are in `AIRolePosts5`, `AIPowerPlayShape`,
  `AINeutralZoneShape` and `AIZoneCoverage`'s `Shape`; the election and the
  defensive arrow both read them there, so neither needs telling.

**The other two set shapes** (`AINeutralZoneShape`). Both put a layer of forwards
up the ice where the 1-1-3 has its third back man: `NZ_WALL_L` / `NZ_WALL_R`
ahead of the D pair in the 1-2-2; the same two with a defenseman between them
(`NZ_MID`) and one D back in the 1-3-1. They stand only while the layer can be
back on our line ahead of the puck, with nobody caught up the ice and no more of
theirs behind it than our line has men. Past that the team is in the 1-1-3's
jobs, which defend the rush for everybody. Never defend a rush from the layer:
two back against three is the odd-man rush the set shape exists to prevent.

### A man down, the shape is a wedge and one

A team with fewer skaters on the ice than the other (`TeamBrain.man_down`,
counted off the snapshot, so a held seat counts as a penalty does) cannot tile
its zone, and the coverage stops trying to. `AIZoneCoverage` answers its three
questions differently and nothing else changes: the roles, the election, the
matching and the pressure behaviour are the 5v5 coverage's.

- **Areas.** `ZONE_D_STRONG` and `ZONE_D_WEAK` are the base, each the low
  house on its side; `ZONE_C` is the tip, the house above them; and
  `ZONE_W_STRONG` is the one, whose area is everything the house is not. No
  wedge man's area reaches outside the house, which is the whole of "the wedge
  stays home".
- **Anchors.** The base either side of the crease, the tip in the high slot
  rising as the puck goes to the point.
- **The puck's owner.** The wedge man whose third it is in, or the one for any
  puck outside the house: the corners, behind the net, the walls, the points.

One rule of the full coverage is deliberately switched off. There the puck
owner's area is every defender's while he is on the puck, so a man in it is
never in nobody's. A man down, with the one on the puck, his area is the
perimeter the kill has given up, and handing it to the wedge would walk all
three out of the house for men who cannot score from where they stand
(`TeamBrain._one_owns`). With two in the box no body is elected the one, the
perimeter has no owner, and the three hold the wedge alone.

**Up the ice a man down is a 1-3, and it never forechecks.** "Forecheck or set
up" has one answer for it: set up (`TeamBrain`, before the read is even asked).
A forecheck sends two forwards into their end, and a team already a body short
has none to send. The set shape it falls into is the 1-1-3 with one post
unfilled, and which post matters: `NZ_F1` elects ahead of `NZ_MID` (above, "The
set shape is the 1-1-3"), so the three hold our line and the one is the forward
who steers the carrier, with the middle layer the post given up. A man down, NZ_F1's stand goes no
deeper than their blue line (`AIRoleNeutralZone.their_line_depth_m`), where at
even strength it follows the carrier to their circle tops.

**With the puck a man down, it goes down the ice.** A tactical rule, as the
one-way valve is: the kill wants the clock run, which the scoring currency does
not price. While the carrier has no break (`RoleContext.numbers_up` false):

- **The clear** (`AICarrierDumpSearch.search_clear`): the dump-in's chipped
  launches from anywhere short of their zone, each walked and raced as a
  dump-in is, and the one first played farthest toward their end taken. It is a
  clear when that is outside our line (`CLEAR_OUT_MARGIN_M`) from our own zone,
  inside theirs from the neutral zone; an icing, where one is called on us, is
  none.
- **When it is fired** (`AIRoleCarrier._pick_commit_phase`): in our own zone as
  soon as one exists; in the neutral zone once a stick is on him
  (`clear_pressured`, their blade on him inside the forecheck's first-play
  clock) or he has reached the red line. Free short of it he carries: that is
  the clock running. With no clear to make, a pressured carrier plays the
  ordinary compete and a free one keeps it.
- **Nobody goes with it** (`AIRolePosts5.kill_possession_specs`): breaking
  out, the outlets less the stretch man; past our zone a pair on our line
  (`DBACK_L/R`, a forward filling for a D who carries) and the rest SUPPORT
  from behind the puck.
- **A break is played.** With the numbers the carrier's compete is the
  ordinary one, and one forward goes with him (`LANE_L`, in their zone
  `NET_FRONT`); the pair still holds our line.

- **Nobody chases it either, unless he wins it.** The loose-puck chase
  overrides a role, so the elected chaser a man down leaves a puck in their
  zone that a man of theirs can play no later than he can
  (`AILoosePuckChase.beaten_in_their_zone`), and holds his post. Left to the
  election, the killer who cleared it skated the length of the ice after his
  own clear.

`tests/slow/ai/test_penalty_kill_clear.gd` runs a pressured killer in his
corner, one alone up high and one free in the neutral zone.

### A man up, their zone is a 1-3-1

A 5v5 team with more skaters on the ice than the other (counted as `man_down`
is) sets `AIPowerPlayShape`'s 1-3-1 in OZONE: `PP_POINT` on top, `PP_FLANK_L` /
`PP_FLANK_R` at the tops of the circles, `PP_BUMPER` between the hash marks and
`NET_FRONT` low. Everything outside their zone is the ordinary offense.

- **A defenseman on top, the other on a flank.** `PP_POINT` elects among the D;
  the flanks are seated together (`seat_the_flanks`), a free D ahead of any
  forward, each man on his off wing where the hands allow it and the soonest
  there otherwise. Handedness does not change, so the sides hold all advantage
  long. The flanks are world sides, not strong and weak: a pass across must not
  swap them.
- **Our carrier's post is his.** The post nearest him leaves the election
  (`drop_the_carriers_post`), so a forward carrying up top puts both D on the
  flanks, and a flank who walks the puck up top sends the point man down to the
  flank he left.
- **The umbrella is the same jobs on other posts**: the flanks up above the
  circles, level with a pass from the top, and the bumper a second man low at
  the net.
- **Short of five, the bumper is given up**: the other four are the width and
  the depth.
- **The roles are stations** (`AIRolePowerPlay`): the point walks their line
  for a shooting lane, a flank and the bumper stand where the feed to them is
  worth most inside their own ice, all through `offensive_station_target`.
  The bumper sets for a one-timer when the feed clears the bar a shot is
  taken over, or when a catch at his spot would be played under a stick
  (`_caught_under_a_stick`, the forecheck's first-play clock read against
  him): he does not hold the puck inside their box. A flank sets only off a
  feed from the far side of the net (`_crosses_the_slot`), the seam pass the
  off wing is for. Never set a flank for every feed: from the dot lane the keeper is
  square to it, and the measured shots were worth nothing.
- **A flank is the carrier's outlet.** A spot of his ice is worth no less than
  the lane to it × our possession of it kept (`_outlet_value`, the outlet
  role's read), so with no one-timer on he stands where the pass reaches him
  and moves when a killer takes the lane. Left on his post whenever no
  one-timer was worth anything, he stood in the shadow of the man on the puck
  and the carrier had nobody to give it to.
- **The point man is the reset first.** Without the puck he stands where a
  teammate's pass back reaches him, then where his shot gets through.
- **The low man pops out for a flank.** While a teammate carries on a flank,
  NET_FRONT's holder stands beside the net on that side
  (`AIRolePowerPlay.low_outlet`, read by `AIRoleFinisher`): the low triangle.
  The crash and the tip still come first, and any other carrier has him in
  front. It is a tactical rule, as the one-way valve is, not a priced one.

**A man up, a puck lost in their zone costs more.** The carrier's compete is
the ordinary one, with `AIPossessionFloor.man_up_zone_loss` (a feel tunable)
on top of every turnover in their zone (`AICarrierField.turnover_cost`) and of
the puck lost where he holds it (`AIPossessionValue.base_at`, a read filled
`man_up`): the set-up that goes down the ice with the kill's clear. At even
strength a turnover deep in their zone costs nothing, so a pressured point man
priced a pass into their box at 1 to 4% beside the open flank. A shot pays
none of it. Never add it to what the puck is worth kept instead: every shot
then has to beat the dearer hold, and the power play measured fewer shots and
fewer goals for a second more of possession. A cost only lowers a total, so
the searches' turnover bounds (`LEAST_VALUE`, `most_lost`) stand.

## Covering a man is one behavior, and the role only chooses WHO

`AIDefensiveVerbs.cover_threat` is the whole of it: take the ice between him and
our net, from inside the lane the puck would be fed to him through, riding him.
On him comes first (`AIDefensiveVerbs.stands_on`: goal-side, the cover anchor
on his line to our net under the stick), and the feed only picks among those
stands. Scored on the feed alone, a spot in the lane from the point 3 m wide of
the man beat every stand on him.
Every off-puck defensive role calls it and differs *only* in which man it names —
MARK and the five 5v5 zone roles from the threat partition, the 5v5 rush roles
from `AIRushSort`, 3v3's from who is driving the middle or in their lane. **Man
defense and zone defense are the same behavior under different assigners**, so a
new coverage scheme is a new answer to "who is mine", never new positioning code.
Position and velocity come from one snapshot entry, so a stand cannot ride a body
its geometry isn't built on.

**A coverer does not cross in front of a man who gains on him.** The stand is in
the feed lane, which can be the far side of the man's line to our net from
where the coverer stands. In front of a man who would gain on him while he
builds to his pace (the ramp cushion, `AIRoleRushD.head_start_on_me`), he goes
across no further than the depth he holds past that cushion
(`AIDefensiveVerbs._depth_before_width`): every stride he spends crossing is
one his retreat needed. It is a rule for a body in front of the man: one with
the man's line out of his stick's reach is holding no depth on him, and goes to
the stand. Bound by it all the same, a D given the net-front man
from the far side of the zone was sent backwards on his own side of the ice
while the man stood alone. Sent to the stand, the weak D on a man driving the
middle at 8 m/s crossed 3.6 m to the strong side of him and was a stride behind
from the hash marks in (`test_odd_man_net_drive.gd`).

Zone coverage picks a man up on its own ice (`AIZoneCoverage.in_coverage_ice`:
our zone, out to a cover envelope past the line), in the partition and in
MARK's no-man fallback alike. A man still up the ice is the rush's trailer, and
escorting him walks the coverage out of its zone while the carrier is in it.

`TeamBrain` matches every man-covering body at once, and a zone role's AREA
enters as ELIGIBILITY — which men it may be handed — rather than as a private
search. Do not give the zone roles private argmaxes over their areas: the areas
overlap on purpose, and independent argmaxes double-cover (most D-zone ticks)
while leaving the best man open. The areas tile the zone, so a man can stand in
nobody's coverable area only when his area's owner is on the puck: the pressure
owner's area is therefore every zone defender's while he is (a strong D in the
corner leaves his net-front man to whoever the matching sends). An area's
holder who is not back is the same case: a man nearer our net than the holder
of every area he stands in, with none of them inside a cover envelope of him,
is every zone defender's (`AIZoneCoverage.behind_every_holder`). The defender
handed him keeps him until a holder is goal-side of him, however near one comes
from behind: a backchecker on his hip does not have him. Held to the areas
alone, an odd-man rush turning into coverage found the man driving the high
slot in the ice of forwards still outside our line, and the D riding him in was
handed the wide man in his place (`test_odd_man_net_drive.gd`). It is settled
coverage's rule too: with the wingers out on the points, a man in the high slot
above the centre's corridor is the centre's. A man down the one's area is left
out, as it is when the one is on the puck. A loose puck
with a teammate elected to race it (`closest_to_puck_by_team`) is HIS, not the
area's: the chaser leaves the matching and the area's owner covers a man
(`AIZoneCoverage.chased_by_another`), or one body stands off both the puck and
every man while the race is on (`test_zone_coverage_shape.gd`'s low cycle).

**The house is matched first, and a man in it goes to whoever is there.** Every
man who would more likely than not finish a feed (`NET_FRONT_DANGER_BAR`) is
matched before anybody else, all of them together, by danger over the time to
get to him. The defender who has him keeps him against one no more than
`HOUSE_HANDOFF_S` nearer, and no longer: kept for as long as his area allowed,
he stayed with a D drawn across the ice while a free one stood beside him.

**A defender with nobody helps at the edge of his ice.** An area can hold two men
while its neighbour's holds none. When the matching leaves a man to nobody, it
is run again with every zone defender it gave nobody eligible out to a cover
envelope past his own area (`AIZoneHybrid._send_the_free`): he takes the
open man, or a held one whose defender goes to the open man. From the edge of
his ice he still has a man there under his stick, so it is not given up. Not
further; not the D with the net; and not a man down, where the wedge stays home.

The matching's switch margin (`AIThreatAssignment.HYSTERESIS_MARGIN_FRAC`) damps
trading men, and only that. A fresh matching that keeps every man the last one
held and adds a man it left open is taken as soon as it is the better one,
handoff included: the margin is a fraction of the whole reward, so an open man
held to it waits on a bar that grows with every man already covered. In the
point-shot fixture the weak-wall man came down into the strong D's ice with the
centre idle beside the slot man, and the handoff that covers both was worth
less than the margin for three seconds.

**Zone low, man high.** At even strength 5v5 coverage is a hybrid
(`AIZoneHybrid`; a man down keeps the wedge, 3v3 keeps MARK). The puck above the
tops of the circles makes it man to man, the puck below the dots makes it a zone
again, and between them it stands.

- **A defenseman has the net, in both.** `AIZoneHybrid.net_keeper` is the weak D,
  or the strong D while his partner is on the puck. He is handed only a man in
  the box, one covered from it, or one driving down the slot behind everybody;
  with nobody he rests on the net front. He keeps the label until his partner can
  be there before the puck can (`keep_the_net`). Never send the centre to the net
  in his place: the centre supports.
- **Low, the job comes first.** The strong D contests, the centre supports low and
  has the slot, the strong winger has the point and goes low only with a point man
  he followed there, and the weak winger is in the high slot: the weak point is
  given up for it. A carrier taking it up the strong wall is the strong D's while
  he is under his stick, then the centre's, so the point stays covered.
- **High, the man comes first.** A defender keeps his man wherever he goes until
  beaten by him (`beaten`: behind him and out of a cover envelope), and whose man
  takes a pass has the puck, the passer staying his defender's
  (`keep_the_passer`). Two men who cross are handed across when both defenders are
  nearer the other's. A defender with nobody takes any man nobody has, whatever
  ice he is in. A man in the house left open frees every defender whose man
  is not in it.
- **Behind the net, each D holds a post** (`zone_defense.gd`), and the strong one
  goes after a carrier only with his back turned, or slow enough to be reached
  before he is out the far side; the centre fills the post he left.

**Man to man is the hybrid's high half everywhere** (`AIZoneHybrid.always_man`):
nobody keeps the net and nobody has ice of his own, behind the net included. The
carrier always has an owner by name, or the man who had him loses him with the
pass.

**The box and one** (`AIZoneCoverage.Shape.BOX`) is the areas alone, as the wedge
is, but the one rotates (`AIZoneBox`): the D pair the base, the wingers the top,
and the corner whose ice the puck is on goes out to it, the strong D anywhere low
and a winger above the hash marks. The centre covers the ice he left
(`fill_areas`) and stands on his post, or in the middle with the puck inside the
box. He goes to the puck himself only when he is sooner there, or when the
corner has a man in the house he could not take over first (`puck_owner`). The
centre keeps his label while he fills (`keep_the_filler`): raced, the winger in
the corner he fills to would take it. Opponents outside the box without the puck
are given up on the low perimeter.

**The body on the carrier keeps him.** The area rule names the puck's owner by
where the puck is, and the bodies are not always where their areas are: off a
lost draw the dot is the strong D's low ice, while our centre stands a stride
goal-side of theirs and the strong D is out on the boards. So while a zone body
is goal-side of the carrier inside a cover envelope of him, and the holder of
the puck's area is not, that body owns him (`AIZoneCoverage.on_carrier`,
published as `pressure_slot_override` like the carrier coming at pace), and
keeps him to the release margin until the area's holder is on him. It is the
rule a covered man is kept by (`behind_every_holder`), read on the carrier.
Left to the area, the centre skated off to a winger's post, the strong D came
in from the boards, and the net-front D, handed the winger he left, stood in
the feed lane to him beside the dot: two D on one spot and the net front
empty. A man down the areas alone stand: the wedge stays home.

**A label follows its man.** The strong/weak zone labels — the D pair and the
winger pair (`AIRoleSlots5.zone_pair_partner`) — are raced to their posts, not
to the men. A strong D skating across to a man on the weak wall reads nearer
the net-front post than his partner; swapped, his man stands outside the box
his new label owns, and the partner whose label could have him already has the
net-front man, so nobody has him. A weak winger
riding his man in toward the middle reads nearer the strong post than the
strong winger drifting the other way; swapped, the two cross the ice to trade
the man (`tests/instruments/ai/test_zone_winger_swaps.gd`). So a body whose man
the partner label could not be handed keeps his label through the election
(`TeamBrain._keep_the_labels_men_need`). A strong-side flip still mirrors the
labels: his man is then outside his own label's area. A man on the seam, in
both areas, pins nothing and is handed across. With the puck in the low battle
its owner's area is everyone's, no man pins a label, and the D nearer the puck
takes it (`test_team_brain.gd`). Never hand the men across with a swap instead:
each body then skates across the other to the man the other had.

## The gap ladder is one ladder, and both puck-owners read it

`AIRoleRushD` (the rush gap) and `AIRolePressure` (the in-zone puck pressurer)
size the same gap off the same function, `AIRoleRushD.ladder_gap_m` — ~3 stick
lengths at their blue line, 2 at the red line, 1 stick at ours, and inside our own
zone "1 stick / contact: you are on him" (`docs/transition-defense-plan.md` §6).
So the TRANS_DEFENSE → DZONE re-election is not a geometry discontinuity: *the D
who gapped a carrier through the neutral zone keeps him into the zone; there is
no handoff at the line.* The election keeps him too: while a carrier comes at
our net at pace, the puck is owned by the body goal-side of him whose stick gets
onto his route to our net farthest from it (`AIRoleSlots.carrier_owner`, the
cut-off race solved inside its walk's step, last tick's owner or BACK_STRONG's holder
taking the hysteresis, a dead heat to the man nearest his line) — 3v3's
PRESSURE, and in 5v5 the zone role that body holds, published as
`TeamStrategyView.pressure_slot_override` over the area rule
(`AIZoneCoverage.pressure_slot`), the same election that names the carrier's D
on the back line before it. Raced to where the puck is, the backchecker
he has just passed wins it and never catches him, and the D who rode him back
pays a reversal his line never asks of him: a lone carrier at speed walked to
the net front past five defenders (`test_lone_carrier_entry.gd`). The same holds for the route (above) and for the hit:
the pressurer commits a body check only with support behind
(`AILastManDiscipline.has_support_behind`) or a cover its caller has already
priced (the pinch's rotation), because a committed hit loads him on
a shoulder at half a stride, and the last man back who throws one at a carrier
with speed is skated around (`test_speed_rush_defence.gd`).

**A hit is priced on the checker too.** A checker skating in past his control
speed takes a growing share of his own hit (`BodyBalanceRules.leaned_into`),
and above the stagger band he is rocked as his man is: stick off the ice,
edges gone, sliding on from a puck that lies where they met. So the commit
reads its own rocked time (`AIBodyCheck.Result.rocked_s`), and a hit that
rocks him is thrown only when the puck it knocks loose is ours: a teammate on
it no later than their soonest man, on the arrival clock, neither body of the
hit counted (`AIBodyCheck.support_wins_the_puck`). The shoulder a defender meets a carrier
with is priced the same way (`AIStandUpRead.rocks_me`), on the line the two
bodies meet on and against the way he faces: set and square to him, he is
never rocked by it; skating into him at speed, or taking him across his own
facing, he is. Never read it as if he faced the man: a forward skating at the
wall into a carrier coming down it takes most of the hit side-on, and read
square it priced as a hit he skated out of. A hit he skates out
of needs no such race, and neither does the level finish, where he is beaten
without it. Priced on the victim alone, the high forward's hit on a wall
carrier at their line left both men rocked beside a puck whose nearest
support was 12 m off (`tests/instruments/ai/test_wall_carry_vs_the_set_shape.gd`).

**The angle has a finish.** The stand is shaded inside, so a carrier who keeps
driving at the net — one who ignores the defender rather than respecting the
angle — comes past the defender's outside shoulder, and a stick's gap off his
body leaves a puck carried on the far side out of reach. Once a carrier coming
at our net at pace draws within a stick of level in our zone
(`AIRolePressure.is_level`), the ladder has nothing left to hold and the
inside is lost or about to be: the last man may check, and otherwise steps into
his path at contact while still in front with the carrier's line to our net
inside his stick; wider of that line, or behind him, he takes the first ice
on the carrier's route to our net his stick gets to before the carrier does
(`AIDefensiveVerbs.cut_off`; the crease's top when he wins none short of it),
facing the man while in front and skated to behind, so the body or the
reach-in meets him on his way to the slot. The route is the arrival clock's
own: the carrier's first carve onto his line (`AIArrival.first_carve`) and the
straight from its exit, the carrier timed along it and the defender on the
arrival clock to each point of it. Never race the carrier to the points of
the straight line from where he stands: a carrier at speed off that line
carves wide of its first strides, and timed as the loop back onto them the
race handed them to a defender stepping onto him, who was skated round
(`test_speed_rush_defence.gd`). Never step out onto a man whose
line he is wide of: level inside a carrier on the wall, that walks him out
while the carrier cuts in across his front.
Letting him go wide is fine; letting him into the slot is not. Never chase the
hip: a carrier any faster than the defender is never caught there, and cuts in
across the slot in front of him. A carrier who is not coming gets the
goal-side stand instead. `test_one_on_one_to_the_crease.gd` drives a scripted
carrier who ignores the defence at the net, alone and two back, and a bot
carrier who goes wide and cuts in.

**Inside our line the gap is held to the puck, once a beaten challenge is
covered.** The ladder's last rung is a stick because that is where his stick
plays the puck, and his blade is held on the aim ring toward it, 1.3 m off his
body (the cursor off the puck is a facing aim). So with the carrier inside our
line the stand is taken where that blade is on the puck
(`AIRolePressure._gap_to_the_puck`): no wider than the ladder's gap, which
already reaches a puck held out toward him, and nearer for one held beside the
carrier or past him, down to contact, where a puck he shields is the body's to
play. The tier's standoff is not conceded there (the forecheck's stand keeps
it): it holds the blade outside the poke's radius of a puck the carrier stands
still with, and a lower tier never played him (`test_dzone_puck_owner.gd`). Held to his body, a carrier with the puck beside
him or a carry's reach past him is a stick and more off the blade: the defender
held his gap and nobody played him. The inside shade is the angle taken on him
at a stick's gap, so it shrinks with a gap closed inside one; left whole, the
shade alone holds the stand a metre and a half off him.

The same cover lifts the advance cap: no more speed up the ice than he can turn
out of if the carrier bursts past is the last man's bound, and kept, it held the
man on a carrier who skated away from our net, up the wall or out to the point,
to a couple of metres a second, slower than the carrier walked. The cap's other
half, the least retreat from a carrier gaining on him, stays.

Covered (`covered`) is the hit's own licence, a teammate home behind him
(`AILastManDiscipline.has_support_behind`), or the carrier below our goal line,
where every teammate in front of it is between him and the slot. The last man
back keeps the ladder's gap and its cap: he contains, as he does not hit. Up the
ice the ladder is a skating gap and reads the carrier's body alone.

**The puck's owner goes below our goal line.** A carrier at or below it has no
middle to be shaded off and walks nobody back, so his stand is unshaded on his
route and takes no retreat floor, facing or cap. Its candidates are held to
`AIStationSearch.is_legal_ice`, never `is_legal_position`: that rule keeps
stations in front of the goal lines, and held to it a carrier low in the corner
or behind our net had no legal stand and his owner stood where he was.
Behind the cage his line to our net runs through it, so the approach is re-aimed
down his way to the post he is sooner to (`_route_round_our_cage`,
`AIArrival.post_waypoint`) and ends there: the stand is between him and the post
he would come out at, at the post once he is within a gap of it, and the far
post is the net front's. Never read that post off `AIArrival.cage_waypoint`:
it answers a route's first waypoint, which from square behind the cage is the
corner behind a post.
`tests/instruments/ai/test_dzone_pressure.gd` sweeps a standing and a skating
carrier round the zone, each tier and both sizes.

Three things have to be true together, and each is load-bearing:

- **No anticipation lead in the anchor.** The route carries the man's velocity as
  a feed-forward, so leading as well double-counts his motion and inflates the
  frame-relative gap by `pace × lookahead` — a defender walked to his own goal
  line by a player who simply skates at him.
- **The ladder sets the gap, not just where the ring is centred.** The score is
  "how much does my body deflate his options". Closer than the gap it improves as
  you close, so an unconstrained argmax collapses onto the man; wider, a body on
  his inside takes as much off his possession at three sticks as at one (he can
  always step out of one man's reach), so an argmax left free there never closes
  and keeps whatever offset its incumbent was picked at. So PRESSURE clamps every
  candidate onto the gap ring, out or in, rather than filtering them (the set
  would empty exactly when it has closed): the distance is the ladder's, the
  argmax picks the bearing.
- **No last-man approach bound for a live carrier**, for PRESSURE or BACK_STRONG. It
  names a stand at wherever the body already is, so a pressurer being walked
  backwards is forbidden from closing on the man walking him. A loose puck keeps
  it.

**A retreat is timed to meet him, not braked at a line.** The ladder's cushion
is a race to the place the retreat has to have the defender on the carrier
(`AIRoleRushD.MEET_CARRIER_M`: the carrier a stick out from the top of the
net-front box, the defender on it at `MEET_DEPTH_M`). So the stand itself closes
to a stick by there, at whatever pace he has built, and a defender caught
standing starts back in time to be moving when they meet. Finished at the
crease instead, the stand kept a man who could not build the carrier's pace a
cushion ahead of him all the way in, and a floor at the tops of the circles had
to stop him: it braked a retreating defender flat, then let him go again from
rest once the carrier was near enough to catch him anyway
(`test_defensive_routing.gd`).

The floor on the ROUTE (`AIRoleRushD.set_retreat_floor`) is the backstop: while
he is still in front of the carrier, with more gap than the cushion and a stick
he goes no deeper than `MEET_DEPTH_M`; draped on him (inside that) he rides him
in to the crease (`RETREAT_FINISH_M`). It caps only the route's speed toward our
net (lateral ride untouched), and level or beaten it lifts and he chases. A
floor on the STAND is wrong: it only widens the gap past what the ladder asks
for.

**A carrier gaining on him buys no step-up: speed first.** While a carrier coming
at pace (`GAP_UP_CLOSING_M_S`) is still outside that meet and the defender holds
more gap than a draped man's, his depth buys the time to build the carrier's
pace only so long. Once the carrier would gain, on the retreat this body skates
from the pace it has now, all the depth it holds past the ladder's gap
(`_pace_is_owed`, `retreat_gains`' race), every stride is owed to matching him:
the advance cap below turns into a floor on the retreat, at its top speed, and
the line stand is given up. It is the last man's debt: deeper than his stand,
with a teammate home behind him (`has_support_behind`), he may hold his ice.
Until the pace is owed nothing sends him back. Never time his retreat to the meet
instead: a defender already deep then backs to the net front with his stand up
the ice in front of him, and leaves the top of the slot to the rusher
(`test_advantage_scenarios.gd`, `test_defensive_routing.gd`). The same read sends the forecheck's
high man back: left the last man on their carrier
(`AILastManDiscipline.is_last_man_on_their_carrier`), 3v3's F3_HIGH rides him as
the carrier's D does (`AIRoleRushD.decide_last_man`) rather than backing to a
post, which is a place and carries no pace
(`tools/rush_hunt.gd` counts the breakaways either way). The closing term spends spare depth by slowing the
retreat, sized as if it could be won back at the brake's rate, but the stride
is power-limited at speed, so a retreat let slow is not rebuilt in time. Never
the carrier's whole pace: a defender with a gap then keeps it to the crease,
and the stride it takes is the stride `depth_first` had for width. The stand is
untouched; only the command is bounded. A gap-up and the line hold are exempt.

The same route is capped the other way (`AIRoleRushD.set_advance_cap`): no more
speed up-ice than he can still turn into the carrier's pace before the carrier
eats the depth he holds past his gap — `approach_speed_cap`, the step-up bound
with its pivot, the carrier's pace being his whole speed turned at our net. A
gap-up keeps its stand a stick off the carrier; what the cap stops is the
moving-frame closing term walking him up-ice at a carrier who is crossing rather
than coming, which the turn down then beats. A carrier with no speed still has
his burst, which he starts the moment the defender commits: the cap prices what
he builds along his stride ramp while the defender brakes, so a stalled carrier
is closed on at a pace the defender can turn out of, never charged.

### The wall squeeze

A carrier on the boards has no dodge away from the man inside him: the only
ice away from that man is the room between the carrier and the wall. In open
ice that room is the rest of the rink, so a D who steps across is skated
round, which is why a D off the carrier's lane otherwise keeps retreating. At
the wall it ends. So the back-line D who owns the carrier leaves the ladder
for the squeeze (`AIWallSqueeze.decide_back_line`) while all of these hold:

- the room outside where the carrier's skating takes him (the rush read's
  lead) is inside the D's stick, so his blade covers it from the carrier's hip;
- he can be at contact inside the carrier's OUTERMOST lane, somewhere short of
  the goal line, no later than the carrier gets down to it at his top speed
  (`pins_him`): the race is priced against the widest the carrier can go, so a
  step outside does not beat it;
- he is inside the carrier and still ahead of him;
- a teammate holds the middle behind him (`AIRoleRushD.middle_held`), whose
  man the carrier is if he cuts in. The last man back keeps the ladder.

He angles to the first ice in the carrier's lane he is on no later than the
carrier, turned down the ice and no further up it than our line, then rides
his hip at contact (plus the tier's standoff, so a lower tier concedes the
space). The finish is what any defender has there: the check when the read
commits one, the stand-up, the board hold, the stick on the puck. Never gate it
on the lane alone: a carrier in the dot lane has six metres outside him, the D
who went to his hip was skating at the wall when he cut back, and the set
shape's open share went from 1.2% to 5.1% (`test_five_on_five_set_shape.gd`).

**The set shape's high forward reads the same wall** (`decide_high`, NZ_F1):
his steer gives the carrier the wall, and once the carrier has taken it the
steer has nothing left to give. So while the same room, race and inside-and-
ahead reads hold, he leaves the angled stand and meets him at the boards, in
their half: the race must be won short of the red line, past which the carrier
is the back line's and he is the backcheck, and the meeting point goes no
deeper into their zone than his stand does. He needs no read of the middle:
the four behind him are his cover. Held to the angled stand, he rode a wall
carrier four metres inside and eight off from their circles to our line
(`tests/instruments/ai/test_wall_carry_vs_the_set_shape.gd`).

### Facing the play, or turned to skate with him

A skater backward has 90% of his stride and 90% of his top speed
(`SkaterMovementRules`), so a carrier at speed outruns any backpedal. The
defender in front of him skates one of two retreats (`AIRoleRushD.retreat_gains`):
backpedalling facing the play, or turned to skate down the ice — each priced as
a race after the time his body takes to turn there from where it points now
(`AIStrideRamp.head_start`'s chase delay, at his facing turn rate). He faces the
play unless backpedalling loses the race — the carrier gains more on it than
the depth he holds past a stick — and then turns if that concedes less
(`set_retreat_facing` → `RoleDecision.face_travel`, which the agent skates by
putting the cursor down the route). Draped or stepping up, he faces the man.
The race is priced down the carrier's line to the net, so it only governs a
route that is mostly that retreat: a route to a stand more across the ice than
goal-side stays square to the man, so a cut back reverses his crossover instead
of a turn he has to undo (`test_role_rush_d.gd`).

**A ridden stand is not a turn to carve.** The stance carve
(`AISteering.stance_carves_to`) is for a turn the upright edges cannot make
before the body reaches its anchor, and a stand that rides a man is reached at
the speed the body closes on it, not the speed it skates at. Timed by his ice
speed, a stand a metre off a defender riding the rush at 7 m/s read as a turn
no edge makes on almost every tick, and he skated his whole retreat in the
stance, at its cost in stride and top speed (`test_nz_turnover_recovery.gd`).

The turn's cost is what keeps it honest: from a stand a turn costs more ground
than backpedalling, so a standing defender backpedals first and turns once he
is moving with a carrier he cannot match — the coached "turn and skate" — and
turning back costs as much again, so it does not flicker. The ramp cushion is
NOT priced on these retreats: a straight race cannot see that a carrier bursting
from a stick away has to go through the defender, and priced that way the
cushion never lets him step up on a stalled carrier.

### Pace enters through the stride ramp, and only there

The ladder is the gap between two bodies already travelling together. Under the
stride ramp a defender who is not yet one concedes ground while he builds speed —
a standing body against a 9 m/s carrier gives up over 10 m, more than twice the
whole 3-stick ladder. That head start is `AIRoleRushD.ramp_cushion_m`
(`AIStrideRamp.head_start`: both drive flat out down the line from their current
velocities, his up-ice momentum braked out first), and every ladder reader adds
it. It is nil for a defender riding the rush at its pace.

The threat starts from the better of his pace along the line and his whole speed
turned onto it, less the ground the arc costs at his edge-limited turn rate
(`head_start_on_me`). A turn keeps a skater's speed; read along the line only, a
carrier crossing the ice at speed looked like a standing one, and the defender
stepped up into the turn that took him wide.

The race finishes where the retreat has to have him (`MEET_CARRIER_M`): the
horizon is the carrier's trip there, the head start is capped at the ice he has
left to it, and the cushion never pushes a stand past it (`_with_cushion`).
Inside it the ladder alone stands him up.

The gap-up reads the same race. "His speed advantage is gone" means he is not
coming at pace AND cannot build it past us (cushion under a stick) — the regroup
clause too, so a man crossing at speed is not regrouping; pace alone
steps a standing defender up on a fresh receiver who then bursts past him. And
when the retreat cannot hold a gap — the cushion eats all but a stick of the ice
he owns — or the carrier is steered to the wall with no room outside, a defender
IN the carrier's lane steps up to meet him rather than be reached while turning;
off the lane he keeps retreating, across to that lane when his stick wins it
(`depth_first`, below). A wall carrier with the defender inside him,
off his line, still has the whole wall to skate down past a step-up, and walked
onto the crease untouched while the defender stepped across to him
(`test_one_on_one_to_the_crease.gd`).

Depth comes before width (`depth_first`). A defender short of his stand's depth
has one speed budget: the pace down the line that keeps up with the carrier and
wins back the missing depth in the time his depth buys, and only the stride left
over may go across — scaled by the share of that pace he already has, so from a
stand every push goes down the line. Chasing a wide carrier's lateral first
spends the retreat, and a cut back then finds the defender level with him. A
hard "no width until at pace" gate measured worse: a defender who never shades
across is beaten wide by the off-lane starts.

The time his depth buys is the carrier's soonest trip down to it — from his pace
along the line, or his whole speed turned onto it at the arc's cost — never his
speed alone: a carrier skating across the ice at speed is not coming down it, and
pricing him as if he were leaves no stride for width at exactly the moment he
goes wide.

Depth buys that time only while the retreat can hold a gap. Where it cannot
(the gap-up's race: the cushion eats all but a stick of the carrier's depth) the
carrier comes level with him part way down the retreat, and a defender a lane
off his line who spends that ice backing up is level with him and has played
nobody. So where his stick is on the carrier's line before the carrier is,
somewhere on the ice he would back over by then
(`AIDefensiveVerbs.cut_off_past`, `cut_off_m`'s race over that stretch), the
width is to that line and the stride it takes to be made by the time the carrier
is down to where he stands is spent on it. He still retreats while he crosses:
the stand stays the depth-first one, so a carrier who swings wide of the race
has not pulled him off his retreat. Where the carrier is first over all of it
the width cannot be made, and depth is still first
(`test_one_on_one_to_the_crease.gd`).

And the cap is on width the defender would ADD: speed he already
carries across, the way he is sent, he keeps, because braking it spends the push
the depth needs.
`tests/slow/ai/test_nz_turnover_recovery.gd` scores this against the best a body
could do, a straight-line retreat on the same ramp, with the carrier on a fixed
line; `tests/instruments/ai/test_rush_defence_sweep.gd` prints the same starts
against a bot carrier.

**But never the middle.** Depth before width is for a defender already between
the carrier's line to our net and the middle of the ice. One the middle is open
on (`AIDefensiveVerbs.middle_open`: outside that band by more than a stick —
wide of a carrier down the middle, or across the middle from a wide one) holds
depth in a lane the carrier is not in, and the slot is his: from the dots, a
standing D against a carrier down the middle at 9 m/s kept his depth to our line
and was 6 m wide of him the whole way. He takes the first ice on the carrier's
route his stick gets to before the carrier does (`AIDefensiveVerbs.cut_off`, the
same cut-off the level pressurer skates), facing travel, and the ladder takes
over once he is on it. On the 5v5 back line the pair's bracket replaces it
while the carrier's lead runs between the two D (`BACK_STRONG` above).
`test_five_on_five_set_shape.gd` runs it against a three-man break.

### The ladder has a domain: the carrier has to be coming at us

It measures ice remaining before he reaches our blue line, which is a RETREAT
quantity. Deep in the ATTACKING zone that quantity is at its maximum and means
nothing, and PRESSURE is also the forecheck's F1, who is not managing a gap at
all. Unbounded there the ladder saturates at its 3-stick ceiling, held as a hard
floor by the gap clamp, so the forechecker cannot close even in principle (his
poke reaches ~1.9 m).

Two reads bound it. The first is the forecheck: the carrier in his own zone
(`AIActionScoring.in_offensive_zone`), the pressurer in it with him, and a
teammate home behind (`AILastManDiscipline.has_support_behind`). That is a
gap-up whatever the carrier is doing, and the stand goes to the puck
(`_gap_to_the_puck`) unless a teammate is already on him, whose ice that is.
`should_gap_up` alone lets a carrier wheeling at pace across his own end back
onto the ladder and its ramp cushion, which stands F1 ten metres off him. A
pressurer still outside the zone, or with nobody behind him, is not
forechecking yet and keeps the read below.

Outside his zone the read is the shared `AIRoleRushD.should_gap_up`. Its
"not coming at pace" clause (`AIRoleRushD.is_stalled`: closing under
`GAP_UP_CLOSING_M_S` with no head start to build) is what the two
carrier-owning roles agree on at the TRANS_DEFENSE → DZONE handoff, exactly as
they do on the ladder itself.

### A marker with no man is the carrier's next layer

More markers than receivers leaves a marker with nobody to cover, and in our
zone he is named the carrier: the closing verb's stand one ladder rung deeper
than the man on the puck holds, riding the carrier, so a carrier who beats the
first man meets the second (`AIRoleMark._layer_carrier`). Further spare markers
stack a rung deeper each, nearest the second layer first, and the stack ends at
the net front. He publishes no lock — the carrier is the pressurer's to play —
and his route takes BACK_STRONG's retreat floor. Sent to recover to "the most
dangerous ice" instead, he was priced standing still against a carrier at
speed: with two back against one rusher the spare D walked up the ice above
him, and with three back the third stood on his own feet in the slot while the
carrier went by (`test_advantage_scenarios.gd`, `test_role_mark.gd`).

### Hold a post — the open question

The remaining per-role fallbacks (a loose puck, a carrier still up the ice) and
their anchor constants are still unfactored. Whether "hold a post" should be a
verb at all is open: if the assigner always names a man, the carrier, or the
puck, there is no fourth state and the constants go with it.

## Determinism

Bot decisions must be replay-safe: same situation, same difficulty, same
behavior, every time. The **only** RNG anywhere in the bot is per-release
execution sampling — hands, never decision dice — seeded per bot and sampled
once per release, then held through the windup.

Domain AI files stay engine-free (no Godot APIs, no `tr()`), so the whole
decision layer is unit-testable headless.

**Tie-break on peer id, never on iteration order.** `AIThreatAssignment` and
`AIRoleSlots` both do, because `WorldSnapshot`'s dictionaries follow peer
REGISTRATION order. A symmetric geometry — two markers and two men mirrored about
x = 0, i.e. the faceoff net front — scores bit-identically, so without the
explicit tie-break the winner depends on who joined the session first and a
mid-session rejoin flips a standing assignment. Hysteresis cannot damp it: both
matchings score the same, so the retain branch holds forever.

## The goalie is tiered, but only ever as a weaker goalie

`GoalieSkillProfile` is the goalie's counterpart to `BotSkillProfile`: one bundle
of knobs per difficulty, which the keeper takes onto his reads, his hands and
his drop (`KeeperController._tier`), selected per match from the lobby.

Every lever in it must be a trait a real weaker goalie actually has, so a lower
tier still reads as a goalie — tracks the play, squares up, drops butterfly —
who gives up the net and can't rob you, never as a dumb one. Today every lever
is a read latency or a hand or drop speed (when he starts moving, and how fast
he gets there); his positioning is the same on every tier.

**The skater AI's goalie model is a MIRROR, not a second tier.** What the bots
predict of him outside the shot field — his leg read, his push, the depth he
takes, the post he holds, his rise, his going down for a carrier in tight and
as far outside it as the carrier skates while he drops (`down_in_tight`, by
his own `KeeperPositioning.down_range` and the tier's drop, which a carry's
shot on arrival reads his stance by) — lives
on `AIGoalieModel`, read from his own
code (`KeeperPositioning`, `KeeperFootwork`, `KeeperDrop`, his gear), with the
leg read synced from the match's profile by `set_goalie_profile`.
`test_ai_goalie_model_mirrors.gd` holds each one against him. The shot field is
measured against each tier's goalie, and the bots read the one in net
(`AIShotOdds.use_tier`, called wherever `set_goalie_profile` is). The rebound,
screen and tip fields are still measured against Hard alone. Any memo of a
goalie half is keyed by the tier too (`AIShotOdds.tier`).

---

## Where an evaluator goes

The files are split by dependency, not by topic, and the shape is load-bearing:
a const read across a GDScript `class_name` cycle can fail at PARSE time, which
takes the whole class down and every static call on it from every file at once.

- **Leaves** read no evaluator:
  - `arrival.gd` (`AIArrival`) — the momentum-honest arrival clock
    `time_to_arrive` and the reference speeds it assumes;
  - `net_obstacle.gd` (`AINetObstacle`) — segment tests against the cages and
    our own slot;
  - `feed_reception.gd` (`AIFeedReception`) — a feed as its receiver takes it:
    its closing speed in his frame, the settle of a catch, the odds and the
    regather of a bobble;
  - `puck_lane.gd` (`AIPuckLane`) — whether a fired puck gets through: the lane,
    the saucer, the release contest, the pass's launch speed and its own miss;
  - `bot_mechanics.gd` (`AIBotMechanics`) — the league-default execution
    constants the evaluators price and the agent executes (blade reach, the
    carry-cursor ring, the wrister charge and its lookahead);
  - `goalie_model.gd` (`AIGoalieModel`) — the keeper the bots plan against: his
    body's cover numbers, the difficulty-synced reads, planned depth, lateral
    push, post seal and predicted position;
  - `icing_read.gd` (`AIIcingRead`) — NHL hybrid icing read off a walked
    release: the crossing, the touch, the race for the puck
    (`InfractionRules.judge_icing_race`) and the faceoff it hands over;
  - `possession_floor.gd` (`AIPossessionFloor`) — the continuation: what
    keeping the puck at a spot is worth by position alone, a floor up the ice
    plus the slot bonus (`docs/possession-floor-plan.md`);
  - `rebound_field.gd` (`AIReboundField`) — the generated rebound field read in
    the frame of the net attacked: per measured spot its shots, their outcomes,
    their sampled rebounds and the second chance measured at each;
  - `screen_field.gd` (`AIScreenField`) — the generated screen field: what a
    body hiding the release from the live keeper adds to a shot from a spot,
    by how far out along the release's line it stands;
  - `tip_field.gd` (`AITipField`) — the generated tip field: the odds a shot
    on the ice tipped by a stick held to deflect on the release's line
    scores against the live keeper, by how far out the tip is and its height;
  - `tip_point.gd` (`AITipPoint`) — where a man tips a shot coming at him:
    the point his reactive tip plays and the shooter's rip is priced at, so
    the two are one solve;
  - `field_grid.gd` (`AIFieldGrid`) — a measured field's spot grid read
    between its spots by bilinear weight. The rebound, screen and tip fields
    read through it (`crash_point_at`, `best_station_along`, `uplift`,
    `AITipField.odds`):
    read at the nearest spot, a body's place snapped ~2.5 m as the carrier
    crossed into the next one, and the net front re-picked on every snap.
  - `game_situation.gd` (`AIGameSituation`) — the scoreboard and the clock:
    what a goal against costs a side behind, and how much of a possession pays
    out before the horn;
- `action_scoring.gd` (`AIActionScoring`) holds the shot and pass reads on the
  value seam, the xG stat, position value, the races and turnover pricing.
- `carry_space.gd` (`AICarrySpace`) holds the carrier's room to operate:
  reachable-set evasion, the safety maps and the crossing sample.

Both evaluators read the leaves and never each other. `possession_value.gd`
(`AIPossessionValue`, what possession of a spot is worth) reads both from above,
so neither may read it; so does `rebound_value.gd` (`AIReboundValue`, a
rebound's second chance raced over the field); so does `evade_read.gd` (`AIEvadeRead`, the
evadability it keeps the puck at). `test_scoring_split_stays_acyclic.gd` holds that. A
primitive both need goes in a leaf; an extraction is cut where nothing in the cut
reaches back into what remains.

## The models in detail

- **Shot value — the one shot model** (`AIShotValue`, `shot_value.gd`). Every
  "how good is a shot from here" asks it — the carrier's compete, the threat
  surfaces and coverage reads, a pass's worth to either side
  (`score_pass_value`), a tip into an empty net (`deflection`; against a keeper
  at home a tip reads the tip field) and the
  post-game xG stat (`now_at_spread`, at the shot's context spread) — so offence
  and defence price a chance alike, and the model behind it can be replaced in
  that file alone. It answers the odds of scoring on today's
  goalie, read from `AIShotOdds`: the live keeper's open set,
  measured cell by cell (release spot × how he was beaten or set) and generated
  into one table a tier under `generated/` (`AIShotOdds.FIELD_PATHS`, unpacked by
  `AIShotField`; `docs/shot-currency-plan.md`). The Easy and Normal tables measure
  feeds at one pass speed where Hard's has three. A goalie
  change is a regeneration (`.claude/hooks/generate-shot-field.sh`;
  `test_shot_field_is_current.gd` fails until it is run), never an edit here.
  - **Every measured carrier skated in** (`shot_odds_stager.gd`), so "set" is a
    keeper who tracked the carry, rushed back off it, and settled. A carrier who
    appears in tight with the keeper on his crease draws a committed slide,
    which no carry the bots price ever produces. A breakaway's keeper is not
    that one: he backs in on a carrier at pace, deeper for the same release, and
    is never settled. DRIVE cells measure him (a carrier driving straight in at
    breakaway pace from 25 m, charging in stride), and DRIVE_DEKE cells the same
    drive dekeing onto the spot from a lane either side; both are carried-in
    history. Where he plays the drive down, each is measured again from lanes
    a little either side (`DRIVE_LANE_JITTER_M`), each its own row of the
    spot: there the open set turns on centimetres of lane, and one lane's
    staging read alone priced a lucky hole as the spot's.
  - **The keeper is read as a Stance** — upright, down, or sealed on the post —
    plus his offset off the square, his lateral speed, his depth, and how
    square he faces the release (`AIShotOdds.squareness`, left out when his
    facing is not read); the field is kernel-weighted over those within the
    four spots around the release, each spot counting by how much matching
    evidence it holds, so a spot whose only cell is unlike the query yields to
    a neighbour with a close one. Squareness is what tells a keeper set on the
    shot from one a feed dragged off it at the same offset, so the keeper a
    carry arrives at is read facing the shot, which he has tracked: unread,
    his facing averages in those decoy and feed keepers, who in tight read far
    more open than the keeper the carry meets. Out-of-position keepers are
    measured, not extrapolated: DECOY cells set him on a carrier
    elsewhere, then shoot from the spot; WRAP cells seal him in the RVH on
    a carrier behind the net, who carries it round the post to a spot in
    close; and PASSOUT cells seal him the same way on a passer beside the net,
    who feeds a man in front of the dots: the field's only keepers on the post,
    since in front of the goal line he stands on its overlap and reads as
    upright. A keeper on the post is read by whether the
    release is inside his seal zone (`AIGoalieModel.in_post_seal_zone`):
    inside it he is set there, outside it the puck has been pulled off the
    line and he is leaving, and blending the two priced a shot into a set seal
    off the pull-out cells a row out. A keeper "square and set" on the
    release (`AIShotValue.set_keeper`) is read from his own grid alone, half a
    metre across (`AIShotField.set_odds`), because a feed cell can show the same
    visible keeper and a different outcome, and because what he gives up set
    changes faster than the release spots are apart: on his feet he leaves the
    low five-hole, and once he goes down for a puck in tight he does not. A pass is priced from the passer, the keeper square on him, at the
    feed's travel and flight. Every measured feed crosses him, the least of
    them asking 0.02 to 0.4 m of travel by spot; a pass that asks less keeps
    that share of the measured odds and is otherwise a shot at him set on the
    receiver (`AIShotOdds._travel_share`), so a drop pass straight back, which
    asks none, is not priced as a pass across his crease (live, a one-timer off
    it scores 2 of 72 aims against 30 off a feed from 3 m across). With him
    out of it (`AIGoalieModel.is_home`: past `GOALIE_HOME_M`, or behind his goal
    line playing the puck) the net is empty.
  - **A keeper unlike every one measured at a spot** is read off all its cells,
    each by how much worse its worst axis is than the least unlike one's
    (`AIShotOdds._weigh_spot`), and the spot yields to its neighbours. Never the
    single nearest cell, and never by the axes summed: a keeper turned away from
    the shot then stands in for a square one because he is near on the rest.
  - **The shot's pace is part of the price.** A charged release within 9.5 m is
    measured at three paces (`AIShotFieldData.PACES`) and read between the two
    either side of its own, so a quick short-loaded shot is worth less than a
    full one from the same spot; farther out a slower one reads as the full one.
    A one-timer is measured at the pace its swing and its feed give it
    (`SlapperRules.one_timer_contact`), so it has the one.
  - **Odds are at one placement scatter** (`REFERENCE_SPREAD_RAD`): a property
    of the chance, not the shooter (a wobblier tier misses more of the same
    shots). It is an angle, so along the goal line it widens with the range
    and with how sharply the shot meets the line
    (`AIShotOdds.crossing_sigma_m`). First contact is the outcome: rebounds and screens are not in it
    (#785), so a clean shot from range against a set keeper is worth ~0. The
    carrier's compete credits a shot that reaches the net with its rebound
    (`score_shoot_value`'s `rebound_credit`: `AIActionScoring.with_rebound`),
    so a point shot is weighed against keeping the puck at more than nothing.
    Today that credit is flat (`FLAT_REBOUND_CREDIT`). The measured one
    (`AIReboundValue`, raced over the rebound field) waits on the follow-up that
    wins it: priced before the bots played it, the carrier shot for rebounds
    nobody collected (`docs/bot-net-front-offense-plan.md` step 3a). A
    screen is credited the same way, on top of the field: the share of the
    keeper's saves a body hiding the release turns into goals
    (`score_shoot_value`'s `screen`, `AICarrierField._screen_at` over every
    other body, either side's).
  - **The open set is goal intervals, not aim samples.** The generator sweeps
    24 aims per loft and bisects every edge of a goal run to ~5 mm
    (`tests/unit/ai/open_set_edges.gd`); a run reaching a post ends at the post.
    A crossing is priced by the interval it lands in, so a gap a millimetre wide
    is worth a millimetre. Never price an aim sample as standing for its whole
    band: a gap narrower than the aim step then reads as either nothing or the
    full step, and the field flickers between neighbouring spots
    (`docs/shot-field-resolution-plan.md`). The 24 aims are only the candidates
    the pick chooses among.
  - **The grid reaches the boards and the blue line.** Spots run to ±12 m
    across and 19.5 m out; a spot whose carrier would stand in the boards has no
    cells, and its bilinear share goes to its neighbours. A release past the
    grid reads the edge spot's value unchanged, so only releases off the ice or
    out of the zone ever do.
  - Held against measured cells it was not generated at by
    `test_shot_odds_vs_truth.gd`, whose error, concordance and pick-share
    bounds are ratchets.
  - The committed shot fires the field's own pick (`AIShotOdds.pick_shot_now`:
    the aim and loft with the best odds of the matched cells' blended open
    sets), and a shot now is priced at that same blend's best, so the price and
    the shot are one. Never price it at the mean of each cell's own best aim:
    cells with their holes in different places then promise a shot no aim
    makes.
  - **A shot now is read against the play the shooter saw** (`AIShotOdds.History`:
    carried in, carried straight in, fed, round the net), weighing only cells of
    that history. Straight in is a carry with no cut across the keeper in the
    last deke's time (`AIRoleCarrier._shot_history`): it leaves out the dekes
    whose keeper ends up looking like the settled one but concedes more. Keepers
    who look alike in position and stance concede differently by how the play
    got there; the history is the bot's perception of it, never a gate, so a
    history no matching cell shares reads every cell
    (`docs/shot-field-live-read-plan.md`). Every reader names the play it
    knows, the xG stat too (`ShotOnGoalTracker.release_history`): read
    history-blind, a deep keeper matches the in-tight decoy cells and a set
    keeper's shot reads as a near-certain goal.

- **Carry safety** (`reach_clearance` / `AIEvadeRead`) — a reachable-set
  pursuit-evasion model. Each skater is a bounded-accel body: over a short
  horizon its stick can touch anywhere within (½·A·(T−reaction)² + stick) of its
  **momentum-projected** position. So a hard charger's reach rides downrange to
  where you *were* (beat him by letting him overshoot), while a jockeying
  defender's disk stays on you and a stick on the puck stays a strip threat.
  A man skating WITH a carry can also just stop from his read: the carry comes
  to him, so stopping commits him to no spot, and a defender backing off in
  front of a carrier is a wall he skates into, not a gap that holds
  (`AICarrySpace._stopped_clearance`; a chaser behind only loses ground by it).
  The carrier's projected defence reads him the same way: backing off in front
  of the carrier, he gives up no more ice, in any direction, than his stop
  takes (`AICarrierField.project_opponents`), and so does the carrier's read of
  our possession (`AIPossessionValue.read_from_puck`), which prices where his
  moves end. Carried on, his retreat shows
  every delay of the entry an emptier blue line and his drift across (which
  mirrors the carrier) the far lane opening, so the carrier pulls up to wait or
  flips lanes each time the drift reverses. Which lane the carry is FOR is held
  the same way: the incumbent destination competes at the plan last found toward
  it, not at its straight-carry estimate, through which every lane past a
  defender reads alike.
  - A defender the carry path **meets** between samples is priced by the
    crossing band (`carry_crossing_keep`) on his full reach
    (`AISkaterCaps.max_blade_reach`) plus the poke's contact, the reach a
    poke-check is thrown at, less the little the shield buys at that range —
    measured by `tests/instruments/ai/test_crossing_band.gd` against a poker who
    leads the carry. The dwell and transit maps keep their own calibration on
    the stick's span: priced at full reach everywhere, a carrier in his own end
    read every forechecker's disk as closed and escaped fewer forechecks.
  - The **shot on a carry's arrival** reads a man behind the carry, skating its
    way, as on it for the whole carry (`AICarrySpace._chases`, through
    `AIShotHolds.solve_arrival`): a puck in the shooting pocket is not shielded
    as a carried one is, so the carry's own samples keep the short lunge while
    the wind-up at the crease does not. Never read that man as coasting to a
    last lunge there: a backchecker out-skating a carrier who slows into the
    crease then sails past it on paper, and the drive in out-prices the shot.
  - **Evadability** (`AIEvadeRead.evade_safety`, "can I keep the puck at
    all") prices the carrier's current safety and the possession value's keep
    odds: the best cut of his handling envelope, centred where his momentum
    takes him, stopped where his body meets a defender's
    (`AIArrival.body_contact_time`). Each cut is priced along its ROUTE — the
    body pushing off his momentum, the hands carrying the puck out — read a
    quarter and half way through the horizon (transit) and at its end (dwell).
    Never price a cut at its end alone: a cut through the man, or past him
    inside his stick, then reads as the ice beyond him, and a closer man read
    safer than a farther one (#777). The stop is one of the cuts (the envelope
    spends the greater of the push and the hockey stop), so it is not read apart.
    Where the body goes to beat a
    man is not a seam read: it is the carry's rolled moves, each priced at its
    own end (`docs/hybrid-carry-plan.md`).
  - **The boards bound the seam search** (`board_gap_m` rejects off-surface
    samples; a wall alone strips nothing). Pinned against the boards, half the
    envelope is illegal and the best seam runs along the wall, so a wall-pinned
    carrier's evadability collapses and it moves the puck.
  - **Body steering** with the puck is threat-gated and route-around
    (`AISteering._carrier_threat_repel`): each defender repels from the closest
    point of his momentum-swept reach (a beaten man exerts nothing; a charger
    sweeping through produces a sidestep, to the anchor's side or else the side
    with the ice, never into the boards), and the summed force loses any
    component opposing the anchor direction — pressure bends the carry line but
    never reverses it. Retreat is the carry *deliberation's* call, never a
    reflex.
  - **Blade-level protection** (`best_handle_protect_point` + the carrier's
    `protect_offset` / `protect_gain`): the carry mouse swings toward the
    protected seam, weighted by the safety the shield buys. HOW MUCH reads the
    max-clearance point; WHERE reads the **directed** one (`_best_clear_point`
    with the presented-forward spot as objective). Aiming at max clearance puts
    the puck on the back hip against any checker in front — on neither a shot nor
    a pass. A beaten / behind man is filtered out (`PROTECT_SCREEN_BEHIND_M`), so
    the carrier squares up the instant it clears its man.
  - **A rolled move is priced with the puck where the hands will hold it**
    (`AICarrierRolledKeep`): presented toward the net while that carry is sure,
    else the best of presented and each shielded hold — the carry-handle swung
    a half or the whole of the protect aim's swing
    (`AIBotMechanics.CARRY_PROTECT_MAX_TURN_DEG`) to either side, held off the
    boards and the goal line as the cursor is. A move is read at one hold from
    end to end, against every man, the least swing winning a tie, and the
    swing out to a whole-swing hold is read where it passes the half swing:
    the blade goes round the front of the body, on the side a man in front
    of him is. A move won
    on a shielded hold publishes it (`AICarrierCarrySearch.shield_offset`) and
    the carrier's protect read takes it whole while his intent is the carry,
    so the stick goes where the move was priced. A move whose worth is a shot
    on the way is the shielded carry or the planned release, whichever is
    worth more, never both: the release leaves the presented puck. Never price
    the moves presented alone: a defender riding goal-side of the carrier is
    on the presented puck's side, every move reads as a certain loss from a
    stick and a half out, and with nothing left to compare but the turnover's
    cost the carrier skates to the corner, the cheapest ice to lose it on
    (`tests/instruments/ai/test_container_duel_sweep.gd` reports it). Never price the shield without
    holding it: the carrier then skates past the man behind a shield his stick
    has not put up. And never aim the hold off the nearest man sample by
    sample: between two men the nearest changes mid-move, the priced puck
    jumps from one side of the body to the other, and each side is held out
    to the man the other hides it from.
  - **Every answer to pressure is a rolled move.** The carry search prices its
    hard cuts and its BRAKE (the stop that lets a committed checker's sweep fly
    past) by the same rollout as every other input; no separate maneuver
    overrides them. There is no deke: in the bot duels a defender does not
    bite on a fake (measured, he drifts away from it), and the rolled carry
    keeps the puck as well without one.
  - The carry mouse is clamped a blade-length inside the boards
    (`CARRY_BLADE_WALL_MARGIN_M`): a target at the kickplate slams the stick into
    the wall and knocks the puck loose.
  - The protect read is the `protects_the_puck` cognition gate
    (Easy carries naively presented so a newcomer's poke-check works).

- **Pass lanes** (`lane_clear`) — reach-vs-flight-time reachability: a defender
  blocks iff they can get a stick onto the puck's path before it passes; faster
  pucks thread better for free. The pass a carrier fires is read on the
  momentum-honest arrival clock (`AILaneReach`): at each point of the lane, can
  the defender's body get within a blade of it before the puck, skated from
  where his momentum has him when he reads the pass — a man backing in has to
  stop his retreat first. He reads it on the release (`lane_read_delay`): no bot
  moves to a pass's windup, and a man reading it is slower than it lasts. Only a
  man whose stick already reaches the puck reads the windup, his hands on it
  throughout. It is the reach the loose-puck chase plays a pass with
  (`AILoosePuckChase.reach_meet_time`, stick out), so a lane the passer reads
  open is one the defender cannot take. Graded by the clock's calibrated error,
  not a shaped curve; it ends a blade short of the receiver, whose own stick
  takes the puck there (a defender on his back is the reception's
  `catch_safety`). The lane is the one at the release: the carrier braked through
  his windup (`AICarrierField.pass_origin`), the receiver led from where he has
  skated to (`AIPassLead.lead`'s `release_s`), the defenders where their momentum
  has them (`opponents_release`). The cheap read the shot and off-puck searches
  use keeps the closest approach at a constant closing speed. The carrier's own read also takes each
  defender's **stick where he holds it** (`opponent_blades_release`): a
  forechecker reaching for the puck has his blade a metre nearer the lane than
  his body, and a stick on the puck plays it through the windup, so the first
  metres of a pass out past him are his. Only a pick his body can hold the stick at counts
  (`AISkaterCaps.max_blade_reach`), skated to on the arrival clock his body's
  own block is read on (`AILaneReach.holds`): never at a constant closing
  speed, which has a standing man a metre and a half over in the time his
  acceleration gives a third of one. `test_feed_past_a_defender.gd` sets the
  read against live defenders. **Our own men are on the lane too**
  (`AICarrierPassSearch._mate_take`): the pickup takes whoever's blade the path
  crosses, meant for him or not, and a mate a feed comes to goes to play it, so
  each in play is read on the same arrival clock, the receiver aside. What a mate
  takes is neither a turnover nor the receiver's catch: it is a feed to him, at
  his reception (his closing speed, his bobble odds, the sticks on him) and his
  worth (`_taker_value`). The **saucer** (`lane_clear_saucer`) is the same
  model under the flight a charged LOW release really gets (the shot ladder's
  set angle, so the lift and the carry grow with pace): during the over window a defender's reach
  collapses to their body radius (sticks fly under it), a stick stuffs it on the
  release, and from the touch-down on the rest of the lane is the accurate flat
  read, so the man it flew over still plays it sliding off behind him. A flip
  only clears a stick when it lands out of his reach. The flip must land with
  runway before the receiver's stick takes it (`saucer_max_launch_speed` to his
  reception gate, `receiver_gate_m`), so the carrier scores each receiver flat and
  saucered and lets EV decide (`carrier_pass_search.gd:_pass_variant_ev`, the saucer paying
  `SAUCER_EXTRA_MISS_PROB`); below ~4 m no legal saucer exists. **Receiver
  commitment** enters the completion model as an execution-miss term: a receiver
  mid-cut curves off the straight-line lead by his heading arc's tangent
  deviation (`receiver_heading_uncertainty_m` = R·(1−cos ω·t), from
  `WorldSnapshot.heading_omega_by_peer`), added to the passer's own spread in
  `pass_miss_prob`, so a feed into a hard pivot reads as the giveaway it is. The
  `reads_receiver_commitment` cognition gate.

- **Reception geometry** (`AITrajectory.solve_reception_gate`) — where a loose
  puck comes into a receiver's reach, solved on the puck's REAL path (friction +
  rounded-corner board caroms, the same integration the chase election uses), not
  the straight ray off its current velocity, which on a rim lies about both the
  arrival time and the incoming direction. One walk per receiver feeds the
  side-stand stance, the timing gate and the blade aim; each step is tested as a
  **segment**, so the walk stays coarse enough to run per tick. "Is this coming
  to me" is whether the path ever **closes**, not a dot product against the
  current velocity — a rim running away down the far wall is closing, it just has
  a corner to turn first. Boards-hugging gates are played as a **wall kill**
  (`SkaterAgentReception.wall_kill_aim`): the stance side is forced rink-inward and the blade target
  pushed ONTO the wall surface, because a blade parked on the path line leaves
  the gap the puck squirts through.

- **A pass in flight is still ours.** `AIPossessionState` keeps a fast loose
  puck with its last carrier's team outside our zone, and the rush read takes
  the same answer (`AIRushRead.fill`'s `possession_team`): read as a loose puck,
  our feed to the point is a puck advancing on our net, and the points bailed.
  A dump-in is the one release of ours the brain reads as a race instead
  ("Forecheck or set up").

- **Loose-puck retrieval is two reads, not one** (`AILoosePuckChase`).
  - The **election** names exactly one chaser per team: momentum-aware
    intercept, incumbent hysteresis, per-build top-speed caps, and the friction +
    board-aware path walk for every loose puck. Race times are solved to the
    sub-step, so bots inside one walk step of each other resolve on geometry
    rather than the peer-id tie-break. A man down or rocked races from when
    he can play a puck again (`out_of_play_s`): the man who threw a check
    is beside the puck it knocked loose with his stick off the ice, and read as
    nearest he held the election while he slid away from it. A puck in the AIR is raced from where it
    lands: no point on the path before `AITrajectory.time_until_on_blade_plane`
    is makeable, in the election, the race-lost decline, the chaser's steer and
    the reach band alike. A puck coming to a teammate's stick is his in the
    election too, raced at the puck's own time to his band (`reach_meet_time`,
    never the passer's own blade as a feed leaves it): a 15 m/s feed steps clean
    over a receiver between two samples of the body race, and the far point was
    elected to chase our own pass while it reached its man. The election times
    his body only to within a blade of the meet (`stick_out`), so a receiver
    skating into a feed a couple of metres off his body is still its man; the
    band itself times the body to the crossing, since it breaks a bot off his
    job and a feed is never in reach of the blade it is leaving.
  - The **incidental reach band** (`puck_comes_to_reach`) answers "is this puck
    coming to *me*", which is not the election's business. Losing a race by
    0.3 s is no reason to hold your station while the puck slides past your
    skates. The band is reach + one stride, gated by the bot's calibrated ETA
    against the puck's own time to the crossing point, so it self-narrows with
    puck speed and stays "extend the stick", never a second chaser. It overrides
    the one-timer camp and the race-lost decline, and yields only to a **dead**
    puck (the `-1` election), a **teammate already first to it**, or a teammate
    whose own band the puck's path reaches sooner
    (`teammate_band_meets_first`): a slow feed crawling through our slot crosses
    four bands, and one man breaks off his job for it, not four, who each
    dropped the man he was covering.

- **Teammates don't stab at each other's puck**
  (`AILoosePuckChase.teammate_first_to_puck`). The contested-pickup rule is
  symmetric by design: two blades on one loose puck means nobody gets it, which
  is right for opponents and for a genuine jam. Our own bots must not
  manufacture jams, so when a teammate's blade is nearer the puck (and near
  enough to be taking it) the second bot takes his stick off and the reach band
  declines. Deadlock-free: yielding requires the other blade to be nearer by more
  than `YIELD_MARGIN_M`, which cannot hold in both directions.

- **Race commitment is per-path, not per-position**
  (`loose_puck_race_lost`). A chaser declines a race an opponent has already won,
  but only to an opponent actually *running* it: on the puck, closing on the
  point he'd meet it at, or standing where the puck's own line runs through his
  contest band. `path_intercept_time` asks whether a body *could* be there, never
  whether it is going. A lost race is then only *declined* when declining buys
  something: a body between the collector and our net, worth a chaser only when
  there isn't already one, and only when the chaser would be that body himself.
  One read (`_contains`) answers both, for him and for each teammate, with **two
  reads OR'd**, because each is unobtainable in the regime the other covers —
  goal-side of the pickup (the forecheck), or able to reach the house gate
  (`AIZoneCoverage.HOUSE_TOP_DEPTH_M` off our goal line) inside
  `AIRushRead.LATE_MAN_WINDOW_S` (a puck rimmed behind our own net, where nobody
  can be goal-side of it). A chaser who is neither — deep in their zone with the
  puck rimmed up-ice past him — covers nothing by stopping, so he runs the race;
  the high man goal-side of the pickup still declines and contains it. Do not
  re-phrase containment as a race to `best_opp_meet`: when the puck caroms
  behind our goal line that point IS our net, so nobody beats the collector
  there. Doctrine: a LOOSE puck in our end is
  always pressured — the nearest player goes and everyone else adjusts so the
  house stays covered. The question is never "may I go?" but "if I go, is the
  house still covered?". `test_loose_puck_engagement.gd` asserts the aggregate
  ("did *anybody* go?") over perturbation families, since every individual
  decision in that failure is defensible.

- **A dump-in is a race for where it is played** (`AICarrierDumpSearch`). From
  the neutral zone the carrier may release the puck into their zone with nobody's
  tape to aim at: aim points in their zone (the corners, a rim round the end
  boards, a chip off either wall at the circle tops) × a soft and a hard pace,
  each walked on the puck's path at the chase election's resolution and raced by
  the soonest body of each side by the election's own rule — settled on it, or
  the path coming to his stick — and their keeper too, for path in front of his
  goal line he can push and reach to. Every dump goes in chipped: the charged
  LOW release, over every stick while it is above the blade plane (only a body in
  its way stops it), raced from where it lands as the election races a puck in
  the air. A man standing in a flat dump's way plays it there; priced side by
  side, the flat one never measured better. The side that meets it first plays it
  there: `p · ours(meet) − (1 − p) · theirs(meet)`, p the arrival race in
  `arrival_race`'s contest band, widened by the clock's error over the trip
  unless their keeper decides it (he is no skate mis-timed seconds out), theirs
  the turnover there plus the 5v5 counter exposure. A race lost to their man is
  read when his first play is away, by the forecheck's own clock
  (`AIForecheckRead`: the pickup's settle, his read, the release): a dump starts
  the forecheck, so our soonest forechecker's stick on him before then (that
  race in the contest band, widened by the clock's error) wins a battle for it,
  a 50/50, and the puck back where he played it with him still on it; the rest
  is their possession with the dumper where his skate has him by then, never
  against the ice he left. Ours is our possession of
  the spot on arrival or the feed it opens to our support dead-reckoned to the
  race's horizon (each man's shot there × the lane against the defence then ×
  the race for its reception, as the pass search races a catch: their first
  body from the release against the feed arriving with our man there, the man
  who raced us for the puck setting off from where we won it):
  the continuation prices a won corner at the zone's floor, and the support
  is the live, defence-aware half on top of it. The defence there goes back
  for the puck at its momentum; it is not held on its line as a carry holds
  it. Never leave that reception
  unraced: the dump's seconds of flight are when a lone D gets back to his
  house, and a feed priced to a man alone at the post dumps away every 2-on-1.
  **With the numbers there is no dump-in at all** (`RoleContext.numbers_up`):
  a tactical rule, as the one-way valve is, read off their own rush read of our
  attack (`TeamBrain.their_rush_read`, `AIRushRead` filled from their side, so
  a backchecker on our hip counts as a man back exactly as he does for our D).
  It counts only our men who are going (`AIRushRead.is_outnumbered`: the
  carrier, a man ahead of the puck, a man behind it skating at their net): a
  man standing behind the puck is defended as a late arrival but is not in a
  break, or a carrier standing in his own end with his team at his crease
  reads a 4-on-3.
  It stands in for what the possession read cannot price yet: a man taking a
  feed at their line is valued as one man carrying in, blind to the defender
  having to choose, so an odd-man rush reads as cheap as an even one (#892).
  Once that read prices the pass option, the rule should never bind. So a dump is a 50/50 or better
  exactly when our side gets there first, and it is worth what the spot is worth
  with the men arriving. Under NHL rules a release from our half that crosses
  their goal line untouched, without our side first to the puck by the clear
  margin, is an icing: a faceoff at our dot, priced as a coin flip for their
  possession there. It is held to the pass's giveaway bar. Never value a dump at
  an aim point it passes through at speed, never price a chip we would play
  short of their line as one (that is the carry's), and never leave their keeper
  out of the race: a rim that dies in his crease otherwise reads as our man's
  puck at the net, and out-scores an open carrier on an empty rink. He plays
  no puck out, though: one slowing at his feet he covers, one going by he
  saves and it stays live, so where a cover is whistled (`RoleContext.covers_whistled`, NHL and Arcade) it is the
  faceoff in his zone, priced as an icing's: the coin flip for their
  possession of the dot, nothing for ours (`_cover_value`), never their
  skater's puck where he stopped it. At even
  strength there is no defensive-zone clear (a man down there is: "A man
  down, the shape is a wedge and one") — a carrier in our own end with nothing worth
  keeping the puck for keeps it, protects, takes the hit, or moves it with a
  qualified pass, the rim included, and the next re-eval looks
  again (`AIRoleCarrier._pick_commit_phase`'s `retention_hopeless` branch).

- **Rims are passes whose lane is the boards** (`AIRimPass`; each receiver's
  best launch is ranked by `AICarrierRimSearch.launch_for`, and only the single
  best is priced through `carrier_pass_search.gd:_pass_ev`) — a third pass variant beside the flat feed
  and the saucer, in the same currency. It is searched as a RELEASE,
  not aimed at a receiver: bearings banked glancing off the boards near the
  passer, each walked at a pace ladder up to the passer's own wrister max. Of the
  launches that reach a receiver nearly as surely as the best
  (`AICarrierRimSearch.RIM_SOFT_SHARE`), the SOFTEST is fired: easier to stop, and
  one that gets by him dies sooner. The walk is the chase election's own, so the
  receiver a rim is priced to reach is the one the election will send to it. The
  LANE is a race along that path in `arrival_race`'s contest band — the
  receiver against the soonest opponent, their keeper among them for one going
  round behind his net (`AIGoalieModel.stops_behind_net_s`). Arrivals over the receiver's catch threshold are
  dropped. Zone rules mirror the straight feed's. Under NHL rules
  a rim that gets by our receiver, or that their man reaches first, goes on down
  its path: from our half and across their goal line before their soonest man
  meets it, with their side first to it past the line, it is an icing, and both loss
  modes are priced as the faceoff at our dot (`AIIcingRead`, as the dump's is)
  rather than as their puck where it dies. A winner is
  released as a FLAT charged dump along its bearing at its pace. In the O-zone
  the currency prices a rim to a man low in the corner near zero; the breakout
  rim up the wall past a forechecker is where it wins.

- **Last-man discipline is universal**: the three-fact read on `AIRushRead`
  (control / support behind / numbers), never a private per-station race.
  *Stations that hold forward ice while WE possess* — the 5v5 points, the
  forecheck line pair, F3, the high slot, the trailing valve — go through
  `offensive_station_target`: hold the forward stand (leashed to the play), or
  give it up — to `numbers_floor`, goal-side of the deepest attacker behind it,
  while we still have the puck. Once we don't, their puck coming at us moves a
  station only from inside the gap it has to keep on it: the ladder's gap plus
  the ground the puck's man gains on it from a standstill, the stand BACK_STRONG
  takes (`_gap_shortfall_m`). Inside it the station backs down its own lane by
  what the gap asks or the numbers do, and no further than its home post
  (`_their_puck_floor`), so the forecheck's D pair gives ice in step with a
  carrier and is on the ladder's stand when the shape turns to transition
  defence. Never send it home on the puck's pace toward our net alone: a
  carrier leaving his corner with F1 on him, or a puck knocked loose off a
  draw, is the length of their zone from the line, and both D skated out to
  our blue line while the forecheck was still on. "Behind" is
  a race (`AIRoleRushD.race_depth_to_net`), each side turning first from where
  it faces: a point faces up the ice and a man breaking for our net does not,
  and raced square to our net he read as level until he was past. *The two
  NEUTRAL shapes* —
  3v3 FLANK and 5v5 DBACK — go through `neutral_station_target`: a slow loose
  puck is not a rush, so giving up the stand restores a **numbers layer**
  (`numbers_floor`, floored at the house gate) instead of a post. NEUTRAL also
  demands a second clause (`home_layer_behind_me`): somebody home behind me, not
  merely nobody past me, because in a loose-puck race nobody is behind anybody
  yet and the reactive half alone lets every body step up. The clause is
  antisymmetric (strictly deeper, by a cover envelope, with the elected chaser
  excluded), so exactly one body draws the layer. PRESSURE's last-man step-up is
  the one thing apart (`settable_stand_depth`, a rendezvous clamp on how far a
  challenge may lunge). Do not resurrect a per-station graded counter race
  without a reason the shared read cannot serve, and a measurement.

- **Openness** (`release_contest_clean`, inside every shot's defender share) —
  could a carrier get his action off from this spot: the release-contest race, run to the
  puck a carry-handle ahead of the body toward the net.

- **Positional value** — the carrier searches forward until play reaches
  something concrete, and only values a spot where the search stops. One unit
  on both sides of the line: the odds of scoring.
  - *In the zone* (the spot or the carrier) every candidate is priced through
    the value seam, or worth keeping the puck there when that is more
    (`AICarrierField.continuation_at`, against the defence carried on to his
    arrival). Behind the goal line every shot is 0, so a candidate there is
    worth the continuation and the pass OPTION it opens.
  - *Outside it* the carry searches two steps (a rolled move, then each move
    again from where it ends, for the `CARRY_PLY2_WIDTH` best: shoot, pass or
    carry on), pricing the defence it meets on each. Where a line stops outside
    the zone it is worth our possession of the spot
    (`AICarrierField.horizon_value` → `AIPossessionValue`): the best zone entry
    (the better of the shot and one straight drive in from it, to the net at the
    odds the carry-safety read keeps it over the drive's horizon, worth the best
    shot it passes) × the skate there × the race to it
    (`arrival_race`, its band widened by the arrival clock's own error over the
    trip), or the continuation of the spot when no entry beats it. In the zone
    the same read is the best of those, the shot and the drive.
    The leaf is read on arrival: its man reaches the spot when the line does,
    at the pace he arrives with, and races the defence for the entries from
    then (`horizon_value`'s `arrive_s` / `arrive_vel`). The carry's moves and
    destinations read it so, and so does a straight drive in, a receiver's
    starting when the feed reaches him: a leg read from rest against the
    defence as it stands now out-prices the others, so a cut back ending short
    of the line read as an entry still to win, and a feed back to a man 15 m
    out read as his drive in. A receiver's own spot is still read at the
    release: the race prices any defender reaching an entry first as the entry
    lost, and over a breakout's 25 m a rim's flight hands every such race to
    the forecheck.
    No shape terms and no guess at where the defence will be: the leaf ranks by
    how far the zone is and whether a defender gets to the entry first. The
    race is what keeps the leaf honest against the searched lines — without it
    a line that stays outside reads better than one that crosses into the
    defence, and the carrier stalls at the line. Standing still pays the
    horizon's decay like every move, and in the zone it is read as the
    continuation against the defence at the horizon's end. A straight carry on to a destination across
    the attacking line is not credited from outside: the race prices getting
    in.
  - Candidates also price the **pass option** they open
    (`carrier_field.gd:pass_option_from`: cached per-teammate spot values × the lane from
    the candidate, discounted as a future action), credited as the *improvement*
    over the same read at the current spot, so a lane already open belongs to the
    live pass and repositioning earns option value only where it reopens one.
  - The **cut back** (`AICarryRollout.Move.CUT_BACK`, skating backward facing
    the destination) and **regroup** (a destination) are the peel-outs; backing
    out to reopen a lane can out-value grinding on a defender.
  - **The net is a carry / blade obstacle** (`carry_path_blocked_by_net` /
    `net_safe_blade_target`): a destination whose route crosses a cage prunes
    (the wheel is priced round it), two **post-walkout** destinations appear
    behind a goal line, a rolled move is held off the cage as the body is, and
    the carry cursor
    swings around the nearer post (stick-on-net contact dislodges the puck).
    Our own mouth is a hard no-go for a carried puck
    (`own_mouth_safe_blade_target`, `Scripts/ai/CLAUDE.md`): an execution
    clamp like the boards', not an evaluation term.
    Behind-the-goal-line ice is playable for a carrier already back there
    (`AICarrierCarrySearch._candidate_ice_legal`), or the walkouts are the only moves and
    a pressured carrier plants on the end wall.
  - An in-zone candidate reached from outside also gets its **entry
    continuation** — the drive-in from it — so a drop pass wins only when the
    trailer's entry genuinely beats the carrier's. Either side of the line a
    candidate reached from outside is worth no less than our possession of it
    (`horizon_value`), which is what standing still out there is worth: read
    by his own shot alone, a spot his hands' hold carries over the line is a
    step down from where he stands, and he brakes short of it.
  - **One-way valve:** a carrier in the zone prunes any carry candidate or pass
    receiver that would leave it. The pass half keys on the PUCK where it leaves
    the blade (`AICarrierField.zone_taken`), because that is what the offside line reads. The
    valve is a hand-set *tactical* choice (zone control is a rule of the game, not
    a perception), **buffered on both sides**: carry candidates stay
    `OZ_RETREAT_LINE_BUFFER_M` off the line (the pass windup sweeps the puck a
    stick's reach behind the body), and a pass target's lead sits
    `OZ_RECEIVE_LINE_BUFFER_M` inside it: a blade and the puck, since a catch
    keeps the puck where the blade meets it and a bobble comes back off the
    face into the zone (`tests/instruments/ai/test_line_reception.gd`). Never
    widen it to a reception's "give": that excluded every feed to a point
    on his stand, and only a feed that misses runs out, which the pass prices.

- **The carry is a destination and a skated move** (`docs/hybrid-carry-plan.md`).
  The destination (`AICarrierDestinations`) is where the carry is FOR, chosen
  with hysteresis and priced as one straight carry there. The move is one of
  `AICarryRollout`'s seven held inputs, skated a second toward it through the
  movement physics, the facing rule and the body's containment, and priced on
  where that leaves him — the arrival value there or the destination's carried
  on, × the keep odds along the rolled path (`AICarrierRolledKeep.along`), − the strip
  cost. The chosen input is the carrier's stick until the next re-eval: what is
  priced is what is skated. Never price a near move by a straight line and a
  closed-form clock — that is what let a carrier plan spots it could not reach.
  The shot on its arrival is the shot now's, from there: released from the hold
  the carrier would shoot from, through the same line gate
  (`AICarrierField.leaves_ahead_of_line`, a release behind it priced as no shot),
  against the keeper at the depth he takes for the pace the carry closes on him
  at arrival, in the stance the release meets him in: down in tight, and from
  further out the faster the carrier comes
  (`AIGoalieModel.down_in_tight`), which the shot now reads too
  (`AIRoleCarrier._stance_met`). Priced from the body, or against the depth the
  drive's average pace pushed him to, a carry promised shots the shot now
  refused once it got there, and the carrier braked into the slot or coasted
  into the keeper; read as he stands at the decision, a release a metre further
  in priced the keeper the drive had not yet dropped. A drive in, the carrier's
  own or a receiver's, is shot by the same read (`AICarrierArrivalShot.value`),
  where it ends and where on the way the set keeper gives up most (the best of
  the shot field's rows it crosses in range, and the row before it, the hands'
  hold letting go later than he decides): from inside the zone it runs to the
  net, and one worth only its end's shot is worth nothing from wherever that
  end is a spot the keeper has covered. Two full reads more a drive, not one a
  row: a receiver's drive is priced for every pass.
  A move is worth its best shot on the way as well as its end
  (`AICarrierArrivalShot.best_on_path`): the carrier plans where he releases,
  and the drive in plans its own (`AICarrierField.drive_in_release`, the end or
  the row its value was read at).
  The plan is a point on the ice, kept until a re-plan finds one better by the
  hysteresis margin or he passes it (`AIRoleCarrier._plan_release`); the shot
  is committed once he reaches it before the next re-plan, the press waiting
  for the point (`shot_press_point`), and held back until then unless the shot
  now beats the plan. The plan says when, never whether: reached, the shot
  still has to clear the giveaway bar on its own read from there
  (`planned_shot_score`), since a plan made a second ago does not see the
  stick that has closed on him since. Never re-pick the point every re-plan on a grid that
  moves with him: the best read sat a step ahead each time, and a lower tier's
  re-plan came a couple of metres past it.
  A destination across a cage is skated at the arrival clock's waypoint round it
  (`AIArrival.cage_waypoint`), round our own cage at the edge of our mouth's
  keep-out, and so is one past our own posts nearer than it. A move whose path
  reaches a crease, the goal line from in front, or deeper into that keep-out
  ends at its last sample short of it and is priced there
  (`AICarryRollout.reach_short_of_net`): the carrier re-plans many times a
  horizon, so a drive at the net is a release on the way in. Never prune it
  whole — at pace in tight that leaves only the brake and the cut back.
