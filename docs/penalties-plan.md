# Penalties — the NHL ruleset calls fouls

Status: **all seven phases built** (faceoff formations; the calls, the box and
playing short in 5v5; the penalty shot in 3v3; a fight's minors; the bots'
penalty kill; the stats; the bots' power play), playtest pending. Where what is built differs from
the proposal, *Phase 2 as built*, *Phase 6 as built* and the penalty shot's
own section say how.
Amends `docs/fighting-plan.md` ("No penalty. Both stay on."), the "Deliberately
out" line of `docs/defensive-play-plan.md`, and the rule-set paragraph of
`docs/gameplay-design.md`. Each phase is its own PR and playtest.

## Decisions banked (from chat, 2026-11-12)

| Question | Answer |
|---|---|
| Where | **The `NHL` rule set only.** `ARCADE` and `OFF` call nothing, as today. |
| The penalized player | **He sits in the box**, and a human watches from a box camera. |
| 5v5 | **A minor puts the team a man short** for its length. |
| 3v3 | **A penalty shot, not a power play.** A 3-on-2 is close to an automatic goal. Manpower never changes for a foul. |
| Fights | **Coincidental minors in 5v5.** Both sit for a minor's length and the teams play 4-on-4. There is one length of penalty; nothing is called a major. **A fight in 3v3 is not penalized**, so 3v3 never uses the box. |
| First calls | **Boarding and interference**, and **roughing** for a hit after the whistle. |
| Not called | **Delay of game** (the puck cannot leave the rink) and **charging**. |
| Stick fouls | **Deferred.** Tripping, hooking, slashing and high-sticking need a stick that can foul a body, which no verb does today. |
| The referee | **Deterministic.** A foul is a rule a player can learn and read before he commits; nothing is missed and nothing is rolled. |
| Length | **A minor is a tenth of a period**, the share two minutes is of twenty: 24 s at the default 4-minute period, floored at 15 s (`PENALTY_MINOR_MIN_S`) so a 1-minute period still has a penalty worth killing. |
| The whistle | **The call is delayed** until the offending team has the puck, with no extra attacker (goalies are AI-only and never leave the net). |
| Drawing a call | **The victim's back must be turned 0.3 s before the contact and at it**, so turning it as the hit arrives draws nothing. |
| Stacked minors | **The floor is three skaters** in 5v5: a third minor is queued until the first ends. |
| First build | **Real calls from the start.** No silent phase that only reports what it would have called. |
| Faceoffs a man short | **A winger takes the draw** when the centre is off the ice, and **both hash marks are always filled**: an empty one costs the draw's scramble, so somebody moves into it. They are the wing spots everywhere but a team's own end, where the boards one is a defenseman's. He is still a defenseman to the team brain. |
| Which box | **The one on the team's own bench's side of centre.** Benches are assigned by team for the walk-out (`PlayerRules.bench_start_position`); the box follows the same assignment. |

## Why

Mitts calls no penalties, and four decisions were made because of it: the
cross-check was retired as "openly illegal, Mitts calls no penalties", hooking,
holding and interference were left out because "without a penalty system they
cost nothing", fights end with both men staying on, and `NHL` lost its crease
rule "until a real contact-based interference system exists". The `NHL` set is
delayed offside, hybrid icing and two whistles (the cover, the frozen puck), and
every hit in it is legal.

The two fouls in the first set are ones the game already measures and a player
can see coming, and each has a legal way to play the same situation:

- **Boarding.** The contact step already knows the hit's strength, whether the
  victim is on the wall and driven into it (`BoardWallRules`), and how squarely
  he sees the hitter (`BodyBalanceRules.sight`). The legal plays are the ones
  the game already rewards: angle him into the wall from the side, or hold him
  there with the press.
- **Interference.** `HitRules.classify_contact` already separates a check on a
  man with the puck, or just rid of it, from one on a man nowhere near it. The
  third branch is a hit that is rejected for the stat and costs nothing. The
  legal play on a man without the puck is the press, which has no closing speed.

## 1. The fouls (pure, `Scripts/domain/rules/penalty_rules.gd`)

Both are judged from one contact, in the funnel every credited check already
passes through (`HitTracker.on_contact`, fed by the host's own contact step and
by `HitClaimResolver`), so a hosted and a remote hitter meet one rule and the
pair's cooldown dedupes the call as it dedupes the hit.

**Common gates.** The hitter delivered a check (committed, not carrying), the
two are opponents, neither is ghosted or in the box, and the skaters are free
to make contact (`PenaltyRules.judges_contact`: live play, a dropped faceoff,
the celebration after a goal).

**A foul is a check he threw** (`PenaltyRules.thrown_strength`, decided
2026-11-13). Holding Ctrl to lean is the same commit as a check, so the man
holding it is the checker in any contact, and the contact's strength is the
two men's closing speed. Judged on that, a defender leaning in front of the net
was called for every forward who skated into him. So every foul reads the
contact's strength capped by the hitter's own run-up into the man: his velocity
along the hit `RUN_UP_S` (0.25 s) before it, at his weight, from the state
buffer. A man skated into while he stands or leans threw nothing, two men
banging around the net from a shuffle never reach a full check, and a man who
catches one skating away from him lands only their closing. The bots' foul read
prices its own velocity as the run-up.

**Boarding** — all of:

- the check was thrown hard enough to knock a man down (`BOARDING_MIN_IMPULSE`,
  `HitRules.KNOCKDOWN_IMPULSE`), a step above the full check
  (`HitRules.FULL_CHECK_IMPULSE`) the other fouls are judged from;
- the victim is within `BOARDING_ZONE_M` of the boards (1.0 m, about a stride: the
  distance a man is thrown into them, wider than `BACKSTOP_MARGIN_M`) and the hit
  drives him into them, within 30° of square (`BOARDING_INTO_WALL_COS`), not
  along them;
- the hit lands on his numbers: he faces within 20° of the way he is driven
  (`BOARDING_NUMBERS_COS`), about the width of the number on his back, so a hit
  from behind the shoulder is the legal angling.

His facing has to pass **both** `BOARDING_TURN_GRACE_S` (0.3 s) before the
contact, from the state buffer the claim resolvers already rewind, and at the
contact. A man who turns his back as the hit arrives does not draw the call, and
neither does one who has turned to take it.

**Interference** — all of:

- the check was thrown at full-check strength or more;
- the victim is not *eligible to be hit*: not the carrier, not within
  `PenaltyRules.FINISH_CHECK_GRACE_S` (1.0 s) of losing or releasing the puck,
  and not in a loose-puck battle (the puck loose and within
  `INTERFERENCE_PUCK_REACH_M` of him, proposed 2.0 m). The grace is the
  referee's allowance for finishing a check, twice the half second in which the
  hit stat credits one (`HitRules.JUST_RELEASED_GRACE_S`).

**Roughing** is a check thrown at full-check strength or more after the whistle, on
anyone: in the celebration after a goal, once `WHISTLE_GRACE_S` of it has gone
(a check already on its way is let go). Where he stands and which way he
faces do not enter it.

Boarding outranks interference when one hit is both, and after the whistle
every such hit is roughing. A carrier is never called (he delivers no check),
and a fighter is never called for the fight's punches.

**The thresholds are set by playtest.** Each call writes its facts to the F3
overlay (the check's strength, the victim's distance from the wall, the angle he
was hit from, how long since he had the puck), so a call that felt wrong can be
read back and the number moved.

## 2. The call (host-authoritative)

`PenaltyTracker` (`Scripts/game/penalty_tracker.gd`, shaped like
`FightTracker`) judges the contacts and holds the call; `PenaltyLedger`
(`Scripts/domain/state/penalty_ledger.gd`) owns who has been called and who is
serving what.

```
foul judged ──▶ DELAYED ──offending team has the puck──▶ whistle ──▶ assessed at the faceoff
                   │ the fouled team scores first
                   ▼
                waived (the goal stands, nobody sits, no shot is taken)
```

- **Delayed.** The HUD shows the call is coming and against whom. "Has the puck"
  is possession (`GameStateMachine.notify_possession_established`), not a touch:
  a deflection off the offending team keeps play alive. A call against a team
  whose carrier already holds an established possession is due at once
  (`PossessionTracker.get_holding_team`), since no change of possession is
  coming to bring it due; one whose carrier has only touched it whistles when
  he establishes.
- **A second foul in the delay** by the same team is assessed too. One by the
  fouled team makes the two coincidental (below).
- **Any other stoppage** in the delay (a goal, an icing, a cover, the horn)
  assesses the call as well: every pending call becomes a minor as the next
  faceoff is placed, which for a horn is the next period's opening one. The
  final horn has no faceoff after it, so a call pending then is charged there
  (its PIM, as the faceoff would have charged it, coincidental calls in 3v3
  washing out) but nobody sits and no shot is taken; the minors still running
  and any penalty shot end with the game (`PenaltyTracker.end_game`).
- **A goal against a team already short** ends its minor nearest its end, and
  the call pending against it stands.
- **The faceoff** is in the offending team's end, at the dot on the puck's side
  (`GameRules.icing_faceoff_dot`), the geometry icing and the cover already use.
- **The toast** names the foul and the player. `PenaltyRules` returns a locale
  key and the HUD calls `tr()`.

## 3. 5v5: the box

- **Length.** `PenaltyRules.MINOR_PERIOD_SHARE` (0.1) of the match's period
  length, floored at `MINOR_MIN_S`. The penalty clock runs only while the game
  clock does.
- **Going in.** At the whistle the penalized skater skates to his team's
  penalty-box door, not to a faceoff spot, and is hidden on reaching it: the
  period break's skate-off to the bench door, pointed at a different door
  (`PlayerRules.bench_start_position` gets a `penalty_box_position` sibling off
  `ArenaRinksideLayout.PENALTY_BOX_CENTER_Z`). His team's box is the one on its
  bench's side of centre, straight across the ice from the bench.
- **In the box** he has no presence on the ice: no collision, no puck play, no
  place in a faceoff, the AI's snapshot, the offside count, time on ice, the
  camera's targets or the off-screen arrows. That is `Skater.in_box`, which
  each peer sets from the ledger. His controller holds him as a dead-puck
  phase does, the host ghosts him (`is_ghost` already gates contact and puck
  play), the bots' snapshot leaves him out, and each peer hides him.
- **Coming out.** When his time is up he steps out of the door into live play
  and is in it from his first stride. Nothing stops the play for him.
- **A power-play goal** releases the short-handed team's earliest minor. A goal
  while the teams are even (coincidental minors) releases nobody.
- **The floor is three skaters.** A third minor against a team with two in the
  box is queued and starts when the first ends.
- **Icing.** A short-handed team may ice the puck (`InfractionRules`).
- **Carry-over.** Time left at a horn is served from the next period's first
  drop, overtime included.
- **A disconnect** changes nothing: the penalty runs on the slot, and a
  reservation already holds that slot empty. A player who rejoins inside his
  penalty rejoins in the box.

**The box camera.** A local camera at a seated eye height inside the box, its
yaw following the puck, mounted the way `_become_local_spectator` mounts the
`CameraDirector`. It runs on the render clock and opts out of interpolation like
every other player camera. The HUD shows the foul and the time left, large.

**A strip under the scorebug** shows the manpower ("5 ON 4") and the minor
nearest its end, in the ink of the team with the extra man (`HudPenalties`).
The same panel carries the two banners: the delayed call, telling each team
what the raised arm means for it, and the boxed player's own foul and clock.

## 4. Faceoff formations by headcount (Phase 1, as built)

A faceoff spot was a function of the seat, and the centre's seat was what took
the draw, so a team whose centre was off the ice put nobody on the dot. That
was already true of a team holding a reconnect reservation for its centre.

The men a team has on the ice are now **cast** into the faceoff's spots
(`FaceoffFormation.cast`, pure). A spot is named by the seat whose place it is,
so a man cast into a spot stands where `PlayerRules.faceoff_position` puts that
seat, end-zone alignments included. Nobody stands anywhere new.

| Men | Spots filled |
|---|---|
| 5 | the dot, two wings, two D: seat for seat, unchanged |
| 4 | the dot, two wings, one D (in their end, at the middle of the line) |
| 4, in our own end | the dot, both hash marks (the boards D and the boards-side wing), the net front |
| 3 | the dot, two wings (3v3 at full strength is this, unchanged) |
| 3, in our own end | the dot, both hash marks |
| 2 | the dot, one wing |

Casting, the same on every machine:

1. **The dot** goes to the lowest seat on the ice. Seats run C, LW, RW, LD, RD,
   so that is the centre, then the left wing, then the right, and a defenseman
   only with no forward left.
2. **The spots the table names** are filled before any other, with the men who
   give up least to stand in them: a man's own spot costs nothing, the other
   line's (a winger back, a defenseman up) a little, the other side of the ice
   more. So an open wing is filled by its own side's defenseman, and in our own
   end a boxed defenseman's spot by the winger from his side.
3. **A man not needed there** keeps his own spot.

- **"The centre" is the draw-taker** wherever the faceoff used to read the seat:
  the reach-derived distance from the dot (`faceoff_center_distance`), the swipe
  capture (`begin_draw_tracking`), the drop's stamp (`mark_draw_drop`) and the
  crouch over the dot (`Skater.is_faceoff_center`).
- **Nothing changed on the wire.** The `on_faceoff_positions` payload already
  names every skater the host placed, and a client knows each one's seat, so it
  runs the same cast to find the draw-taker. Phase 2 keeps a boxed skater out of
  that payload, which keeps him out of the cast.
- **A seat swap during a faceoff's set-up resets the faceoff.** The swap
  itself still teleports the player to his new seat's centre-ice spot
  (`SlotSwapCoordinator`), as it does in live play. Everyone was already cast
  for the seats as they were, so the host then sets the faceoff up again from
  where everyone stands (`PhaseCoordinator.reset_faceoff`): the cast is
  redone, the countdown starts over, and clients get the positions through
  the ordinary payload. One reset a set-up; a second swap in the same one is
  refused, so swapping cannot hold the drop off. A bench intro (the opening
  faceoff, a period start) is not reset: its hold is the intro's own length.
- **A man the ledger names keeps his seat** (a call pending, a minor, a shot
  his foul gave up: `PenaltyTracker.holds_in_seat`), since his penalty is his
  team's, and nobody changes seats while a penalty shot is on.

Tests: `test_faceoff_formation.gd` holds the cast over every combination of
seats (one man per spot, the lowest seat on the dot, the wings filled first);
`test_phase_coordinator.gd` holds the placement and the client's read.

## 5. 3v3: the penalty shot (Phase 3, as built)

In 3v3 a foul is called and delayed exactly as in 5v5. What it costs is one
penalty shot, taken by the man who was fouled, a bot included.

**There is no new phase.** The proposal appended a `PENALTY_SHOT` phase; the
shot is built on the faceoff's own two phases instead, because they already
are a set-up followed by a puck waiting to be collected:

| Phase | In a faceoff | In a penalty shot |
|---|---|---|
| `FACEOFF_PREP` | everyone skates to his spot; the countdown | the shooter skates to centre, everyone else to his own bench; the countdown ("PENALTY SHOT IN 2") |
| `FACEOFF` | the puck drops and is live until someone has it | the puck, laid a stride ahead of the shooter, unlocks ("GO!") and waits for him |
| `PLAYING` | play | the shot, with the game clock held (`GameStateMachine.clock_held`) |

So the reliable faceoff-positions payload, the skate-in, the countdown hold and
the pickup that starts play are the faceoff's, unchanged, and nothing a client
does on a phase change had to learn a new phase.

- **Who is in it.** The ledger entry goes from `PENDING` to `SHOT`, carrying
  the fouled man (`victim_peer_id`), and every peer sets two skater flags from
  it: `takes_penalty_shot` on the shooter, `sidelined` on everyone else. A
  sidelined skater's controller holds him as a boxed one is held, in plain
  sight at his bench; his blade is kept off the puck by a pickup cooldown, the
  bots' snapshot leaves him out so a bot shooter sees an empty rink, and a
  local player who is sidelined watches from the broadcast camera.
- **When it starts.** As the next faceoff is placed, as a minor is assessed in
  5v5: the placement finds the shot staged and sets it up in the faceoff's
  place (`PhaseCoordinator._place_penalty_shot`, `FaceoffPlacement`).
- **More than one call.** A call against each team washes the other out, and a
  team called twice in one delay gives up one shot, to the man fouled first.
  If the man fouled has left the match, no shot is taken.
- **The attempt** is `PenaltyShotAttempt`, the running numbers
  `PenaltyShotRules.classify` reads, which the drill steps too. A shot is
  over once the puck has left the blade and is no longer going at the net
  (`PenaltyShotRules.shot_is_dead`: a save, a post, a puck lost wide), in the
  drill as in a match: there are no rebounds. A match also ends it when the
  shooter never collects the puck (`FACEOFF_TIMEOUT`) and when the goalie
  covers it.
- **A goal** is the goal line's to call, through the ordinary goal pipeline:
  the shooter is credited, there are no assists (the stoppage cleared the
  chain), and the celebration, the replay and the centre-ice faceoff follow.
- **No goal** whistles the play and faces off in the defending team's end, on
  the puck's side.
- **A penalty shot that misses the net is not an icing**, and the clock does
  not run.
- **A bot taking the shot** was measured in the duel harness at every tier: it
  collects the puck at once, drives the net without tripping the keep-driving
  rules, and shoots from in close (*slow* `test_bot_penalty_shot.gd`). The harness's
  goalie is the static one, so its scoring rate says nothing.

A skater who joins while a shot is on is sidelined as he spawns and put at
his bench (`PenaltyTracker.seat_late_arrival`). Known gap: the shot's banner
stays up over the play.

## 6. Fights (Phase 4, as built)

Under `NHL` in 5v5 each man who fought sits a minor: both go to the box at the
faceoff after the fight and the teams play 4-on-4. A fight in 3v3 is not
penalized, and neither is one under `ARCADE` (`PenaltyRules.penalizes_fights`).
A challenge that lapses costs nothing, so there is no instigator.

- **Called when the fights are over, not as they start.** The host notes each
  pair as they drop the gloves and calls them all as the fight's stoppage ends
  (`PenaltyTracker.note_fight` / `call_fighters`), so nothing reads as a
  delayed call while they fight. The faceoff placed next assesses them with
  whatever else is pending, and the toast says the minor is assessed rather
  than delayed.
- **A goal never ends a fight's minor** (`PenaltyRules.ends_on_a_goal`). Both
  teams sit a man for it, so neither is short because of it. With a foul's
  minor running as well (4-on-3), a goal against the shorter team ends the
  foul's minor and leaves the fighter where he is.
- **They count toward the floor of three** like any minor, so a fighter whose
  team already has two in the box waits his turn.
- **The faceoff after the fight** is where it was, with four a side.
- **The bots fight as before.** A grudge still sends a bot after a man, and
  nothing prices the minor: it costs both teams the same.

## 7. Bots

The bots learn each rule in the phase that adds it.

- **They do not foul on purpose.** The body-check gate reads the same
  `PenaltyRules` predicates off what the bot can see: a man without the puck is
  pressed, not checked, and a man with his back turned near the wall is held up
  or angled. A bot fouls the way a player does, when the situation changes
  inside its reaction time after it has committed, so `BotSkillProfile`'s
  existing reaction knob is the discipline dial and no new one is needed.
- **A boxed bot** idles until its time is up.
- **A bot takes its own penalty shot.** Whether the carrier's search drives the
  net alone without stalling under `PenaltyShotRules` has to be measured first.
- **A man down: the wedge and one** (Phase 5, as built; chosen over a box or
  a diamond, 2026-11-12). Three men hold a triangle in the house, two at its
  base either side of the crease and one at its tip in the high slot. Each
  plays the puck, and picks a man up, only on his own third of the house, and
  none of them leaves it. The fourth is the one: the whole perimeter is his to
  pressure, corner to point. With two in the box there is no one, and the
  three are the wedge alone.
  - **Why this shape.** It is the 5v5 coverage's own rule, exactly one man on
    the puck, with the other three told to stay home, so it reuses the roles,
    the election, the man matching and the pressure behaviour whole
    (`AIZoneCoverage`: only the areas, the anchors and who owns the puck
    change). A box asks four men to be passive at once, which the coverage has
    no way to say, and leaves the slot man in front of the net to nobody. And
    it degrades without a second design: take the one away and what is left is
    the three-man kill.
  - **It is read off the ice, not the penalty.** A team plays it whenever it
    has fewer skaters on the ice than the other (`TeamBrain.man_down`, counted
    from the snapshot), so a team short for a held seat plays it too. Four on
    four is even, and plays the ordinary coverage with a post missing.
  - **Men outside the house are nobody's** while the one is on the puck. That
    is the kill's trade, said in `TeamBrain`'s matching: a wedge man is never
    handed a man on the perimeter.
  - **Measured** in the duel harness, four killers against five attackers with
    the puck carried round the strong side (point, half wall, corner): with a
    forward in the box and with a defenseman in it, each wedge man was inside
    the house on every D-zone tick, and the one averaged 1.7 m from the puck
    against 7.5 m to 10.4 m for the wedge (*slow* `test_penalty_kill_shape.gd`).
    The attackers are scripted and there is no goalie in it, so that is the
    shape holding, not what the kill is worth.
  - **A man up sets a 1-3-1 in their zone** (decided 2026-12-11, replacing
    "keeps the ordinary offense" of 2026-11-12; `AIPowerPlayShape`,
    `AIRolePowerPlay`). A defenseman on top, the other D and a forward on the
    flanks at the tops of the circles, each on his off wing where the hands
    allow, a forward in the bumper and one at the net front. Read off the ice
    as the kill is, so a team up for a held seat plays it too. Breakout and
    entry are the ordinary ones.
  - **Measured** against the ordinary offense a man up
    (`test_ozone_possession_5v5.gd`, `MITTS_OZ_KILLERS=4 MITTS_OZ_STARTS=high
    MITTS_OZ_JITTER=1`, 96 possessions an arm, Hard bots, the real keeper, a
    possession ending at its first shot): a slot shot on 0.229 ± 0.043 of
    possessions against 0.125 ± 0.034, a turnover on 47 against 53, and the
    set read of the shot 0.012 ± 0.004 against 0.022 ± 0.010. So more shots
    from the slot and nothing yet in the keeper's read of them; the set read
    prices a keeper set on the shot, which a feed across the slot is made to
    deny. Possessions last about 3 s in either arm: nearly half end picked
    off or stripped by four killers.
  - **A flank one-times only a feed across the slot.** Set for every feed,
    flanks shot from the dot lane 6 to 9 m out and the keeper's live read of
    every one was 0; the bumper's were worth 0.04 to 0.17. The off wing is
    coached for the seam pass, the one the keeper has to cross his crease
    for, so a flank sets only when passer and receiver are each outside the
    post on his own side (`AIRolePowerPlay._crosses_the_slot`).
  - **The low three hold while the point man carries.** The shape has one
    man high, so the shared station read finds nobody home behind a flank or
    the bumper whenever he has the puck, and the kill's one, on him, is a man
    behind their stands. They keep their stands through that one man while
    our puck is goal-side of him (`AIRolePowerPlay._through_station_read`);
    a man behind the puck, or a second behind the stand, backs them off as
    it does any station. What it gives up is the layer behind a point man
    who is stripped. Same instrument, 96 possessions: shot 0.500 ± 0.051,
    slot shot 0.188 ± 0.040, set read 0.0183 ± 0.0072, 46 turnovers, each
    inside the noise of the arm before it.
  - **The low man pops out, and the point man is the reset.** With a
    teammate carrying on a flank the low man stands beside the net on that
    side, the low triangle with the bumper (`low_outlet`); the point man
    stands where the pass back reaches him, then where his shot gets
    through. With the flank's seam one-timer, each moved nothing outside the
    instrument's noise (shot 0.47 to 0.49 ± 0.05, slot shot 0.18 to 0.21 ±
    0.04, set read 0.017 to 0.019 ± 0.007): the possessions still end in
    under 3 s, before the shape is used.
  - **The short possessions are the offense's, not the shape's.** On the
    same starts at even strength a possession lasts 2.1 s and three in four
    end in a turnover (man up: 2.8 s, half). Of the strips, four in five
    take a man inside a second of his gaining the puck; three shots in four
    are worth under 0.02 against a set keeper; one pass in ten is lost.
    The high starts then listed a standing carrier twice, so a fifth of
    each arm above was the same run counted again and its errors are
    understated by about a tenth; the starts now differ.
  - **Staged in the shape, the possession is as short, and it ends on a
    worthless shot.** `MITTS_OZ_STARTS=set` starts the five on their posts
    (from the high starts the bumper stood on his station a tenth of the
    time: those runs measure getting into the shape). 96 possessions: 2.6 s,
    51 shots, 23 strips, 14 picks. By who shot: the flanks 26 times, one-timed
    or wristed, every one worth 0.000 against a set keeper (the keeper is
    back at mid-crease moving across at 3 m/s as a seam one-timer leaves);
    the bumper and the net-front man 15 times at 0.10 to 0.15. Taking the
    flank's one-timer away changes nothing (47 shots, 0.0173 ± 0.0085): the
    same possessions end on a perimeter wrister. The puck moves every 0.4 s;
    what ends the possession is the carrier's compete taking a shot the
    keeper has covered.
  - **The bumper one-touches a feed he would be stripped on.** Five of 18
    strips took the bumper inside a second of a catch in their box, so he
    sets for the one-timer whenever a killer's stick reaches his spot before
    a caught feed's first play is away. Same starts, with and without: 24
    strips against 23, shots 48 against 51, set read 0.0197 ± 0.0089 against
    0.0279 ± 0.0111. Nothing moved: he is set on a tenth of his ticks, being
    more than half a search step off the station the argmax last picked.
  - **A loose puck is not converged on.** Sending the bumper and the
    puck-side flank to a short pass off any loose puck that was nobody's
    pass halved the slot shots (0.094 ± 0.030 against 0.188 ± 0.040, shots
    0.375 against 0.479): a poke or a bobble mid-possession is such a puck,
    and it pulled the bumper out of the slot each time. Supporting a
    retrieval needs the puck read as a shot saved, which no bot is told.
  - **A puck lost in their zone costs a man up more, and a flank is the
    outlet** (2026-12-21, after playtest: the power play "loses it in the
    zone"). A turnover in their zone costs the carrier
    `AIPossessionFloor.man_up_zone_loss` on top of their possession, and a
    flank with no one-timer on stands where the pass reaches him
    (`AIRolePowerPlay._outlet_value`). Same set starts, 72 possessions each
    (`MITTS_OZ_JITTER=2`): passes picked off 3 against 7, strips 12 against
    13, shots 57 against 52, possession 2.65 s against 2.57 s. Added to what
    the puck is worth kept instead (0.05 and 0.10 tried), all-bot matches a
    man up all game had it held a second longer and shot less (11 and 13
    shots on goal in 8 minutes against 16 to 19).
  - **Measured in a match** (`.claude/hooks/measure-special-teams.sh`, Hard,
    one side a man up all game; goals swing 1 to 7 between two 7-minute runs
    of the same code, so only the shares are read): the puck in their end 50%
    of live play against 42% before, a possession in it 4.8 s against 3.3 s.
    At even strength the same side has it there 34% and shoots a third as
    often.
  - **Up the ice it is a passive 1-3** (decided 2026-11-12). A team a man
    down never forechecks: their puck outside our zone is always the set shape
    (`TeamBrain`), and the men a forecheck would send deep are the ones that
    shape is short of. Loose pucks are still raced. The set shape is the
    5v5 1-1-3 with one post given up, and the post is the middle layer, not
    the high man: three across our line and the forward who steers the
    carrier to a wall (`AIRoleSlots5` elects `NZ_F1` ahead of `NZ_MID` when it
    has fewer bodies than posts). A man down, that forward goes no further up
    the ice than their blue line and steers from there
    (`AIRoleNeutralZone.their_line_depth_m`).
  - **With the puck it clears** (decided 2026-12-21, after playtest: the
    killers "try too hard to play offense"). In our zone the carrier sends it
    down the ice at the first clear that gets out; past it he skates it to
    centre while nobody is on him and dumps it in, or dumps it the moment a
    stick is on him. Nobody goes with it: a pair holds our line and the rest
    stay behind the puck. Only a break (the rush read's numbers) is attacked,
    by the carrier and one forward (`AICarrierDumpSearch.search_clear`,
    `AIRolePosts5.kill_possession_specs`).
  - **Measured** in the duel harness, four Hard killers against five Hard
    attackers (*slow* `test_penalty_kill_clear.gd`), against the code before
    it: a defenseman in his corner with a forechecker a stride off was
    stripped and the puck never left the zone, and now it is out in 0.8 s and
    down to their end boards; a forward free in the neutral zone released it
    3.4 m short of centre and it was played 19 m up, and now he carries past
    the red line and it reaches their end boards.
  - **Measured** the same way, the attackers breaking out from behind their
    net: no killer was in their zone on any set-shape tick, the high man
    averaged 10 m from the carrier and 13 m from our line, and the three were
    2 m to 7 m from it (*slow* `test_penalty_kill_shape.gd`).

## Phases

| # | What | Playtest |
|---|---|---|
| 1 | Faceoff formations by headcount, and the draw-taker (**built**) | a faceoff with a seat empty: a lobby started short, or a reservation |
| 2 | `PenaltyRules`, the ledger, the delayed call, the box, short-handed play, the box camera, the scorebug strip, bots that avoid fouls and serve them (5v5) (**built**) | a penalty start to finish |
| 3 | The penalty shot (3v3), bots shooting (**built**) | a foul in 3v3 |
| 4 | Fights' coincidental minors (5v5) (**built**) | a fight under `NHL` |
| 5 | The bots' penalty kill: the wedge and one (**built**) | 5-on-4 against bots |
| 7 | The bots' power play: the 1-3-1 in their zone (**built**) | 5-on-4 with and against bots |
| 6 | Stats (PIM, power-play goals and points, short-handed and penalty-shot goals), the career page's PP% and PK%, Steam stats, Game Pucks (**built**) | the tale of the tape and the career page after a match with a power play |

## Phase 2 as built

- **The ledger travels whole, on a reliable RPC**, whenever it changes and to a
  joiner; nothing was added to the snapshot. A client seats the box from it,
  runs its clocks down for display and waits to be told who came out. It has to
  be the reliable channel: a client derives the faceoff cast from the
  `on_faceoff_positions` payload, a boxed skater holds no seat in it, and the
  ledger is sent ahead of that payload (`Scripts/networking/CLAUDE.md`).
- **Bots** let up on a foul through a last pass on the Hit button
  (`SkaterAgentDiscipline` → `AIFoulRead`), not inside each verb's own gate, so
  the press, the board hold and the stand-up are judged by one read. The
  possession they read is the snapshot's, already delayed by the tier's
  reaction, so no new knob was needed. A boxed bot's team brain drops him
  (`exclude_skater`) and plays the roles it has left.
- **A team short in its own end fills the posts by importance.** Measured on
  the 5v5 election as it stood, a team with a defenseman in the box left the
  net front empty and kept both wingers high: the net-front post is the D
  group's, and the forwards' posts were filled first. A D-zone post whose group
  is empty now takes a body from any group at its own priority when the team
  has fewer bodies than posts (`AIRoleSlots5.assign`), so the order is the
  puck-side defenseman, the net front, the slot, the strong wall, and the
  weak-side winger's ice is what goes uncovered. Phase 5 then gave the four
  the wedge and one to play.
- **The bots know a short-handed team may ice the puck**
  (`TeamBrain.icing_enforced`, off `WorldSnapshot.short_handed_team_id`), so a
  dump or a rim down the ice is no longer priced as a whistle against them.
- **The thresholds started as the proposal's**: the 1.5 m boarding zone, the
  rear 90°, the 0.3 s turn grace, the 2 m loose-puck reach. Playtests have moved
  these: a foul is judged on the hitter's run-up, a check may be finished up to
  1.0 s after the pass (section 1), and boarding takes a hit on the numbers
  (the rear 40°), driven within 30° of square into boards within 1.0 m, at
  knockdown strength. The turn
  grace and the loose-puck reach are still the proposal's.

Known gaps, each small enough to leave for the playtest to rank:

- **A replay hides a boxed skater by the snapshot's `boxed` bit** (out of
  sight in the box, as the host drew him). Hiding in live play is still each
  peer's own, from its ledger mirror; the bit exists because a replay poses
  whatever the frames hold, and a goal replay runs on the live skaters after
  the goal has already let the man out.
- **The box camera's seat has been rendered, not played**
  (`render-ui.sh penalty_box_view_home` / `_away`): behind the near boards at
  each box, looking across the ice at the benches. The boxed player's banner
  sits in the band above the play there, since from the seat the play crosses
  the band it holds for everyone else.
- **Contact is judged wherever skaters are free to make it**
  (`PenaltyRules.judges_contact`): in live play, at a dropped faceoff before
  the first touch, and in the celebration after a goal, where any full
  check is roughing; a check already on its way when the goal went in has
  `WHISTLE_GRACE_S` to land. The call is assessed at the faceoff after the goal, which stays at
  centre. Every other stoppage holds the skaters. Bots read the same thing
  off `WorldSnapshot.puck_in_play`.
- **The replay records no event for a call.**

## Phase 6 as built

- **A player's own stats** (`PlayerStats`, on the stats sync): `pim_seconds`,
  his penalty time: a minor's length on this match's clock for each minor he
  was assessed (a fight's included) and for each penalty shot his foul gave
  up, served in full or not (decided 2026-11-13; it was two minutes a minor
  whatever the minor lasted). Counted when the stoppage makes him pay and
  never for a call a goal washed out. Shown as M:SS; `pp_goals` and `pp_assists` (their sum is his power-play
  points); `sh_goals`; `penalty_shot_goals`. A goal's situation is the
  strength as it goes in (`PenaltyRules.goal_situation`), read before the
  goal releases the minor. Four on four is even strength.
- **A team's special teams** (`GameStateMachine.power_plays`,
  `power_play_goals`, on the same sync, so every peer holds them): a power
  play is counted each time a team goes short, and a second minor that makes
  it five on three is not a second one. A goal ends a power play, so a team
  still short after one is on a new one, and no power play is scored on
  twice. The tale of the tape shows penalty minutes, power plays and
  power-play goals under `NHL`.
- **PP% and PK% are on-ice** (`SpecialTeamsTally`, host). Each skater on the
  ice when a power play begins is counted one opportunity (`pp_opportunities`
  a man up, `pk_opportunities` a man down), and each on the ice for a goal
  scored on it is counted that goal (`pp_on_ice_goals`,
  `pk_on_ice_goals_against`). A man in the box is on the ice for neither, so
  nobody is credited with killing his own penalty, or charged with the goal
  scored while he sat. One who steps out into a kill still running (a
  teammate's minor) joins it there. With no line changes, on the ice means
  not in the box.
- **The career page** gets a Special teams card: PP%, PK%, power-play goals
  and points, short-handed goals, penalty minutes. Each career row carries
  the four on-ice counts and `career_totals_for()` divides the sums
  (`supabase/migrations/20261112120000_career_penalties.sql`): goals over
  opportunities, and one less the goals against over opportunities. They
  slice by roster size like every other rate and read "—" until a game with
  a power play is on record. Penalty-shot goals have no career column.
  Penalty time is the `pim_seconds` column
  (`supabase/migrations/20261114120000_career_pim_seconds.sql`); a row
  posted before it has only `pim`, two a minor, which `career_totals_for()`
  converts at the minor's length on that row's own period.
- **Steam stats**: `STAT_PIM` (penalty time in seconds), `STAT_PP_GOALS`, `STAT_PP_POINTS`
  (`steam/STATS.md`: each must be defined in Steamworks on both apps before a
  build that writes it goes out). No ladder reads them yet.
- **Game Pucks**: Man Advantage (a power-play goal), Shorty (a short-handed
  goal) and Ice in the Veins (a penalty-shot goal), each a single-game puck
  with nothing to set up on Steam.

## Wire summary

- **Phase 2 (v106):** three reliable RPCs — the call (peer, foul), the penalty
  whistle, and the ledger (`PenaltyLedger.to_wire`). No snapshot or replay
  format change (`docs/protocol-history.md`).
- **Phase 3 (v106):** the ledger's wire gains the fouled
  man and a `SHOT` state, and the penalty whistle says whether it is a shot
  ending without a goal. No phase was added.
- **Phase 6 (v106):** the stats sync's player record grows
  from 21 fields to 30, and its footer gains each team's power plays and
  power-play goals. **v108:** its penalty field is seconds, no longer two a
  minor.

## Not in this plan

- **Goalie interference.** It needs a read of a skater's contact with the keeper
  (`Skater.clamp_body_to_goalies` knows when it pushes one off him). It is the
  natural next foul, and it gives `NHL` back what it lost when crease camping
  became `ARCADE`-only.
- **A penalty shot in 5v5** for a foul on a breakaway.
- **Stick fouls.** The candidate is to make a foul the *miss* of a verb that
  already exists: a poke that takes the skates and not the puck is a trip, a
  lift that lands on the hands and not the shaft is a slash or a hook. That adds
  a blade-against-body test and no button, and it puts a price on a stick check
  thrown without looking.
- **A figure seated in the box.** The first version hides the skater at the
  door.

## Open questions

1. **What a penalty shot is worth to a human shooter.** Between bots it is
   measured (`tests/instruments/ai/test_penalty_shot_conversion.gd`, a real
   bot from centre against the real keeper, 15 shots a tier pairing): about
   18% over all nine pairings, 13 to 14% with shooter and keeper both on
   Normal or both on Hard, 21% with both on Easy, and 40% at the most for a
   Normal shooter on an Easy keeper. Every tier walks in to about 2 m before
   it shoots. That is in the range of a real power play (about one in five),
   so between bots a 3v3 foul is not obviously dearer than a 5v5 one; what
   the bots' own 5v5 power play converts at is not measured, and is the other
   half of the comparison. Fifteen shots make one goal 6.7 points, so read
   the pairings as a band. What a human scores is not measured either; the
   drill's results card is the quickest read.
2. **Which winger takes the draw.** Built as the left wing before the right
   (the lowest seat). The other reading is the winger on a particular side of
   the dot.
