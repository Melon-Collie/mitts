# Bot agents — structure

Scope: `Scripts/ai/` — the nodes that turn a role decision into inputs. The
design rules those decisions are built from (evaluators, difficulty axes,
determinism, grounded models) live in `Scripts/domain/ai/CLAUDE.md`; read that
one before changing what a bot *decides*, and this one before changing how the
agent is *wired*.

## How an agent is put together

`SkaterAgent` owns the `InputState` scratch buffer and the `AIController` glue.
`SkaterAgentStateMachine` owns identity, transitions, and per-state behaviour,
and follows the same dispatch + `match` + per-state-handler shape as
`Scripts/controllers/skater_state_machine.gd`, so a reader of one can read the
other.

Self-contained jobs live in collaborators the state machine holds, each
`SkaterAgentShotBlock`-shaped: identity at `setup`, the bot's knobs and state
passed per call, and only its own fields written.

| collaborator | owns |
|---|---|
| `SkaterAgentSteering` | body steering to an anchor: the field, brake-pivot, arrival brake, stance carve |
| `SkaterAgentStickPlay` | the pressurer's stick on the puck's path and the lift, the tie and its pull, the stick-check button |
| `SkaterAgentStandUp` | the timing of Ctrl: a check the dispatch is hunting held through the hunt and re-pressed as the contact comes once the drive has re-armed, and a carrier about to skate into us met with a press then, so the contact lands inside our drive (`CheckDriveRules`) |
| `SkaterAgentBoardPlay` | holding a man on the wall with the body, pushing back out of a hold, a carrier's answer to a square checker |
| `SkaterAgentShotBlock` | the shot block and the 2-on-1 dive |
| `SkaterAgentOneTouch` | the one-touch: the swing through a loose puck he has no time to catch, its line, its timing and the shoot button |
| `SkaterAgentPress` | the press on a screen we are leaned on, a screener setting his edges (Ctrl and the brake) against an engaged defender on him, a carrier putting his body into a man who stands him up, a coverer leaning on his man to hold him as he skates off toward our net, and a held bot engaging to get out |
| `SkaterAgentDiscipline` | letting Ctrl up on a check that would be a foul (`AIFoulRead`): a man who neither has the puck, just lost it, nor is playing a loose one, or a carrier with his back turned at the boards |
| `SkaterAgentReception` | reading an incoming feed: is it ours, the blade gate, the squared or wall-kill stance, and whether it is a shot reception |
| `SkaterAgentOneTimer` | the ready finisher's settle anchor on the feed line, the slapper zone, the feed's remaining flight, the press square-up |
| `SkaterAgentCarryCursor` | the carrier's blade target before a commit: the carry aim (facing, stickhandle, shield, cradles), or the hold of the release he is close to |

The state machine never writes a collaborator's fields, and no collaborator
names the state machine (`test_agent_collaborator_seams.gd`). A new
self-contained job is a new collaborator, not more state-machine fields.

Adding a behaviour is four steps:

1. Append a `State` enum value.
2. Add a `match` arm in `dispatch()`.
3. Write the `_state_<name>` handler.
4. Decide where the transition into it happens — usually a check inside
   `_state_carry`.

| from | to | when |
|---|---|---|
| OFF_PUCK | CHASE_PUCK | a loose puck this bot may play (`_should_chase_loose_puck`), or a pass released its way — unless he is set up to tip a teammate's shot too fast to hold (`RoleDecision.tips_shot`), which no one-timer press takes either |
| OFF_PUCK, CHASE_PUCK | CARRY | it picks up the puck |
| OFF_PUCK | ONE_TIMER_PRESSED | a ready one-timer man's feed is released on his line or reaches his zone (`_is_one_timer_ready`, `SkaterAgentOneTimer.line_anchor`, `_puck_in_one_timer_zone`) |
| CHASE_PUCK | ONE_TIMER_PRESSED | a ready one-timer man's feed reaches his zone, or a feed he is chasing is worth redirecting (`_try_shot_reception`) |
| CHASE_PUCK | OFF_PUCK | the chase ends, or the bot is out of play |
| CARRY | SHOOT_PRESSED, PASS_PRESSED | the carrier's committed intent is ready to release (a rim releases through PASS_PRESSED) |
| any press state | CARRY | the release fires, or the press bails |
| CARRY, any press state | `_post_puck_lost_state` | the puck is gone: CHASE_PUCK for the nearest teammate to a loose puck, else OFF_PUCK |

After dispatch, `SkaterAgent.tick` runs seven per-tick passes that may overwrite
the dispatched input: the stick lift, the stand-up (`apply_stand_up`), board play
(`apply_board_play`), the shot
block (`SkaterAgentShotBlock`), the one-touch's button (`apply_one_touch`), the press (`SkaterAgentPress`) and, after every
pass that presses the Hit button, the foul let-up (`apply_discipline`). Then the
board brake (`apply_board_brake`): a bot whose stop would no longer bring him to
the boards at his brace (`AIBoardBrakeRead`, `BoardWallRules`)
presses the brake, unless he holds Ctrl into a man on his path short of the
boards (`AIBoardBrakeRead.man_in_the_way`: the man is what he meets) or is down
in a block. The offside brake (`apply_offside_guard`)
runs after all of them as the last write to the move, so no writer — the rolled
carry inside dispatch, the slide out of a hold after it — can carry a bot over the line
(`test_agent_offside_guard.gd`). The one bot it stands down for is a hunter
without the puck, who follows the man he is after wherever he goes.

### The dispatch throttle

The DECISION is throttled; the blade is not. Outside the press states the full
dispatch runs every `_dispatch_period_ticks` (~45 Hz Hard, ~18 Hz Normal, ~13 Hz
Easy at the 90 Hz tick). Skipped ticks reuse the cached move vector and the brake / stance / hit /
stick-lift flags, but re-derive the blade target from CURRENT perception — the
chase reception aim, the off-puck ready stance, the pressurer's stick, lift and tie aims, and the carry
cursor — so a catchable feed never transits a blade that only re-aims on
dispatch ticks. Anything that re-derives on skipped ticks may only READ
dispatch-throttled state. The press states (SHOOT / PASS / ONE_TIMER) always
run full-rate: charge timing and pre-aim convergence are tick-sensitive. So
does the press of a latched release (`_press_if_ready`): what it waits on is the
blade's pull and the body's travel, and a press a dispatch late is a metre of a
breakaway the shot was never priced over. Every
counter sized in physics ticks (lift windows, pre-aim wait, the
role-argmax cooldown) advances by the dispatch span, never by 1, or its
wall-clock duration stretches with the tier.

**Off-puck behaviour does not live here.** Each `TeamBrain` slot maps to a role
module returning a `RoleDecision` (target position and velocity, optional aim
override, check commit, the man it covers); the state machine only consumes it.
`CARRIER` is the exception — `_state_carry` dispatches the carrier directly and
reads its public fields, because it needs its own steering rules (hold vs. drift
during pre-aim) and its own press transitions.

## How the brain hands out work

`TeamBrain` is one per team, ticked on the host's AI worker thread at the head
of each batch (`AICoordinator._worker_loop`: tick → `build_view` → every bot's
decide) at ~6 Hz. Each tick it publishes a blackboard the agents read: `state`
(the `AIPossessionState` shape), `slot_assignments` (peer id →
`AIRoleSlots.Slot`), `threat_assignments` (the man-on-threat partition) and
`threat_shoot_base_by_opp`, `rush_read` (the shared transition-defence
perception), `their_rush_read` (the same read from their side, of our attack:
whether we have the numbers), the one-timer readiness and the ping directives, plus
`coverage_downgraded` for instrumentation.

**Nothing is locked or sticky.** Every slot is re-elected each tick by a
momentum-aware soonest-to-arrive race; roles "stick" only because the body
already in the right place keeps winning, and hysteresis damps the ties.

**Two brains, two cadences.** Team 1's natural tick runs half a period out of
phase with team 0's so the two computes never land in the same batch — a late
worker batch costs bot quality (the batch's decisions are skipped), and two
brain ticks stacking is a recurring spike for free. Possession events
force-retick BOTH brains together, so the phase offset has to be re-applied at
every forced-tick accumulator reset, not just at construction.

Agents are phase-staggered for the same reason. Each bot's dispatch and
role-argmax counters start at a per-peer phase (`_stagger_cadence_phases`), and
every re-arm adds a small per-peer skew, because a possession flip zeroes many
bots' counters on the same tick and identical periods would keep them in
lockstep forever. Real bot peers only: tests pin tick-exact behaviour off phase
0.

**The agents do not read the live brain.** `TeamBrain.build_view()` freezes the
blackboard into a `TeamBrainView` after each tick, on the worker, sequenced
before any decide; dispatch reads that — `TeamStrategyView` (domain-side, so the
roles that consume it do not reach up a layer) is the interface both
implement. It is refilled, never reallocated, and the main thread never touches
it, which is why no mutex is needed. Writes the host raises against a brain are
queued and drained on the main thread only while the worker is idle
(`AICoordinator._drain_brain_commands`). Unit tests hand the live brain in
directly, which is legal because `TeamBrain` *is a* `TeamStrategyView`.

## The blade cursor leaves the agent untouched

`SkaterAgent.tick` returns the state machine's blade cursor as-is. Its slew — the
bot's real Hands blade speed — is the one motion limit on it, exactly the limit a
human's blade plays under. Like the controller's cap, it is relative to the
skater: the cursor rides the body and slews across it, so skating at speed
never eats the blade's own. A second smoothing stage in the agent is a trap:
straight-line world blending chord-cuts the state machine's shaped cursor paths
(the arc, the reach-cone clamp, the front route) across the body on big flips,
and can trip the pose IK gate's facing freeze.

**A carried puck never goes through the skater.** A reach to a spot in front of
the body (the carry cursor, and pre-aim's pull to a charged release's hold) walks
`BladeRoute`: straight when that line clears the body, else the shortest way that
stays a body-plus-puck radius off it, around the side the skater faces. A spot
behind the body is a turn-around and keeps the arc; a swing to a charged
release's hold walks the hold's own reach and lands on it, where other targets
stay on the aim ring. The shot-hold pricing (`AIShotHolds`) measures the pull on
the same route, and times the swing at the bot's arc rate, so what the carrier
prices is the path the cursor walks.

**A carried puck never goes into our own net.** The twine holds a carried puck
rather than stripping it, so nothing in the physics stops a carrier dragging it
over his own goal line. Every cursor step a carrier takes — the carry aim, a
cradle, a pocket, a wind-up — goes through `AINetObstacle
.own_mouth_safe_blade_target` in `_step_mouse_internal`. It reads the puck
three ways, never the cursor alone: where the carry will hold it, no nearer
than the floor (`AISkaterCaps.carry_reach_min_m`); where it is now, on our own
blade (`blade_contact_world`); and the way the blade takes it from there to the
target. Held in our mouth, in it already, or dragged into it by the body's
travel in the blade's time to sweep it clear, it goes out wide of the post on
the body's own side; taken through the mouth on its way (round the cage from in
front of the line), it goes round the post on its own side. From behind our
line the stick never reaches round our cage, and that wins over the rest: the
twine holds the blade on its own side, so the body skating on slid a stick
reached round the cage along the twine and round the post into the mouth
(#961). A target that asks for it round swings past the cage's back corner,
never its front, and a puck already round comes back past the back corner on
its side. So a carrier never walks the puck out on the far side of our post.
Beside our own
goalie the cursor holds the puck on the far side of the body from him: parked
on the body, as beside theirs, the puck trailed behind the carrier along a
bearing the lagging cursor made, into the goalie's pads, whose gear swept it
back over the line (`.claude/hooks/stage-own-goals.sh` staged it). A pass or
rim is priced from its pocket and fired from wherever the puck sits, so the
release checks the line from there: one crossing our goal line inside our mouth
(`AINetObstacle.release_into_own_net`) bails the press, as a man on the puck
does, and the carry takes it out. That is
the backstop; what keeps it from being needed is the route. A carrier's body
keeps a carry ring off our mouth (`AINetObstacle.own_mouth_keep_out_depth`):
his rolled moves end where they would take him deeper into it, his route round
our cage and past our posts is skated at its edge (`AIArrival.cage_waypoint`
with his own goal, `carry_path_enters_own_keep_out`), and he walks out from
behind our net that wide. And a carrier whose stop would run into our own
crease brakes (`AISteering.stops_in_own_crease`, after the dispatch): the repel
steers but sheds no momentum. So does one whose travel drags his puck over our
line inside the mouth before the blade could sweep it clear
(`AINetObstacle.dragged_over_own_line`), or whose travel takes a puck already
in our mouth deeper into it (`drags_deeper_into_own_mouth`): at its reach the
blade cannot take the puck out faster than the body takes it in. The guard's
exit keeps the puck on its own side of the line: from behind, out in front of
it wraps the post into the mouth. A loose-puck chaser does not brake: a puck loose
in our crease is the one most worth getting to, and is gone straight for. One
beside or behind our net, clear of the mouth, is come to round the keep-out
(`_state_chase_puck`): one behind our line past the post on its own side
(`AINetObstacle.own_post_side_waypoint`), one in front at the carrier's cage
waypoint. Straight in past our post at pace, the pickup carries the puck across
our line with the body. A carrier's cursor swinging round his body takes the way
that keeps out of our mouth (`_arc_step_mouse_target`). And a stick WITHOUT the
puck never reaches over our own line inside the mouth
(`AINetObstacle.own_line_safe_stick_target`, the same step): a pickup pins the
puck on the blade, and a ready stance aimed through a loose puck at our post
swept it up into the cage. A puck in the crease, or on the line, is still played
from in front of it. `test_own_goal_guards.gd` replays the own goals
`tools/own_goal_hunt.gd` and `.claude/hooks/stage-own-goals.sh` caught.

**A charged release comes from a listed spot, and is loaded before the press.**
A shot from where the carry left the puck, a pocket, a reach to either side of
its line or the snapshot out front on the forehand (where the carry presents
the puck, so a shot in stride needs no pull), and the press waits for the puck
to be on the one that won (`_at_shot_hold`); a pass from a pocket, or from where the puck sits when it
already carries the pass's share, since the press fires once the load is there
and the pass search prices that release (`AIShotHolds.pass_wait`). Never from
wherever the carry left the puck short of its load, or short of a hold another
spot's shot was priced from. A pre-aim's target is a spot off the body, so on
the throttle's skipped ticks it rides him (`_cached_aim_body_at`). The load a
shot waits for is read along the line it was priced on, from where it leaves
and kept from the commit (`_shot_line`), not along the line from here: that one
his skating swings round as he closes. A shot latched ahead of its planned
point keeps skating the carry to it, and the late-release hold of a lower
tier's hands ends at the crease or the goal line (`_hold_runs_out_of_ice`): he
misses by shooting worse, not by skating the puck onto the keeper. While a shot
look leads, or a pass is near the lead with nothing forcing him to evade (no
man to beat, the shield barely on, the puck kept in the pocket as surely as
carried), the carry cursor rests the puck in that release's hold, and it is
the hold the carrier locks at commit, so the cursor does not jump when the
press takes over (`SkaterAgentCarryCursor`). A latched shot whose puck already
carries its priced share where it sits stays there while the press waits for
its planned point (`_pre_aim_target`), the blade held where the load found it
off the body (`_rest_blade_offset`): pulled on to the hold, the sweep across
the body unloaded it, and a lower tier's press waited on the load until it was
on the keeper. Never hold it by aiming the cursor at the puck: the cursor names
mid-blade, and the puck slid across the body off its load as badly.

## Reception doctrine

**A feed is a reception, not a race.** The catch is decided by how near the
blade is to the puck's path plus the puck's speed *in the receiver's frame*, so
parking the blade on the line is what collects it and stopping is a wait rather
than a technique. Bots
receive in stride by default and brake only when arriving early enough to carry
the blade past the meet, or when their own skating is what carries a feed past
their own blade's bobble line (`SkaterAgentReception.gives_with`, leaned by the
curve as the passer prices it) — a feed already past it on its own bobbles
however they skate.

**The stance rides the receiver's own skating.** The meet is a rendezvous, so a
receiver driving into the feed stands where his skating takes him, a stance off
the puck's path *in his frame* with the blade on it (the face, square across the
shaft, is what a bobble comes back off), and only that correction needs the
flight's time. He never steers onto the puck's own
line, which turns the hips to it before contact. The net-forward catch of a shot
reception stands him behind the catch point, so it is only taken when he gets
there first; one driving past it takes the feed in stride. Whose feed it is
reads the same way: each teammate where his own skating has him when the puck
reaches his level (`SkaterAgentReception.skating_point`), so a forward driving
onto a feed is its man however far off its line he is now.

**A feed is a puck that was sent, and who sent it is all a bot knows.** A fast
loose puck reads as one (`RECEIVE_TRIGGER_PUCK_SPEED_M_S`), and so does a
teammate's release at any pace while it slides
(`WorldSnapshot.loose_puck_released_by`, kept until any stick, body or goalie
touches it): the teammate nearest its line goes to it (`incoming_pass`), and
squares up to it where its real path reaches him (`read_pass`). Whom the passer
meant is never published: the bots read what a human watching the play would
see, the passer and the puck, and nothing a human cannot. The shot-aware
reception and the one-timer plan on the puck's line without its friction, so
they keep the fast trigger.

Against the boards the read inverts: the blade goes ON the glass and the body
stands rink-side, because a blade out on the puck's line leaves exactly the gap a
rim squirts through.

**The one-timer is what a staged finisher is for.** With the seam open to a ready
one-timer man, the carrier feeds him rather than holding the carry; and a
cross-seam feed that arrives while the keeper is still on the passer's side is
one-timed (`_try_shot_reception`), not caught and turned — turning hands the
keeper the time the pass took from him. `test_one_timer_chain.gd` holds both.

**Wound up, the one-timer man only glides, pivots and shuffles**, so he presses
once that is enough to set before the feed arrives (`SkaterAgentOneTimer
.time_to_set`): the hips into the stance at their pivot rate, the circle onto
the pass's line on the glide he carries and a shuffle. Until then he skates to
the line; a feed that will arrive before he could set, and before a wind-up
could open the window, he catches instead, and stays given up on it until
someone has the puck again (`_one_timer_spent`): re-committing on the next tick
leaves him neither swinging nor squared to catch. The passer feeds him on his
tape, the zone his stance sets for the net, when he can set for it in the
feed's flight (`AIPassLead.feed_point`, on the same `SlapperRules.time_to_set`
he presses on), and at his body to catch when he cannot. He leads the swing against the
feed's pull (`swing_for`), so the shot lands where he aimed it, and lets go one
downswing ahead of the puck (`swing_is_due`).
`test_bot_one_timer_loop.gd` drives the real controller through it.

## Chase doctrine

**Chasing a carrier is angled, not straight-line.** The intercept is shaded one
stick-reach toward our own net so the approach arrives on the inside lane and the
carrier's only escape is outside; a straight-line chase lets them cut to the
middle. Loose pucks get the raw intercept — there is no carrier to angle off.

**A cage in the way is gone round, by the route the clock prices.** Any steer
but a carrier's (his carry search routes him at his own mouth's keep-out) is
sent to `AIArrival.steer_point`: the anchor, or the first waypoint of the
arrival clock's route round a cage its straight line runs through, pace carried
through it. The chase's blade-first pull-short is not taken across a cage: short
of a puck behind the net is a spot inside it, and the chaser stood on the front
of the frame (`tests/instruments/ai/test_net_routing_sweep.gd`). Behind our own
net the post he comes past is the one on the side the puck is MET, not the side
it is on: a rim still coming round the boards otherwise sends him to the wrong
post until it crosses behind the cage.

**A pass in reach is played where the stick gets on it.** A loose puck whose path
comes within a stride of the stick is chased to the first point the stick can
reach in time (`AILoosePuckChase.reach_meet_time`, stick out), not to where the
body could meet it after settling it: the setup margin prices killing a fast
puck, and waiting for it chases a pass down the lane past the man it is going
to. This is what lets a defender play a passing lane, and the carrier's lane
read prices it on the same clock (`AILaneReach`).

**A hopping puck is left alone until it settles.** A blade fumbles a puck on a
high hop, so a chaser holds his short of it (`AIHopRead.waits`) when the hop dies
inside his reach before he would have a fumble back and before any of their
sticks gets there. A longer hop he knocks down, which costs him less than the
wait; one going by him he plays as it comes.

**A puck there is no time to catch is struck.** A chaser whose stick is about
to meet a loose puck, hopping or not, reads whether an opponent's stick gets to where
he would be carrying it before he could have caught it and moved it (his
reaction plus a release's press and what the hop costs a catch,
`AIOneTouchRead.no_time_to_catch`). If so he
holds the shoot button without the puck and swings through it
(`SkaterAgentOneTouch`): at their net inside shooting range, else up the
clearer wall, and outside his own end straight up the ice when that is clearer
still; behind their goal line there is nowhere to send it and he plays it
as any chaser does, and a center whose draw is still on wins it with his
stick on the puck. The read is made inside the last `HORIZON_S` before the touch and the
swing, once on, is carried through. The blade is drawn back clear of the
host's touch radius and starts its sweep so that it is at pace when the puck
comes into that radius: a blade parked on the puck's line touches it standing
still, which is a bounce and not a strike. The blade's target goes through the
chase's own cursor (`_chase_reception_aim_target`), so the swing is at the
bot's real blade speed. His tier's error is in his hands, drawn once a strike
from his own RNG (`set_hands`): the swing's line is turned and the sweep begun
early or late, so a still puck goes near where he meant and a feed, which has
moved on by its pace times the timing error, is glanced or missed. Nothing is
added to the puck. `test_bot_one_touch.gd` drives the real controller and
the host's touch detection through it.

## Who may play the puck

"Can this skater legally touch the puck right now?" is
`WorldSnapshot.is_out_of_play(peer_id)` — a ghost, or a skater owing an NHL
delayed-offside tag-up (`tag_up_peers`, whose touch would whistle the play).
Don't read `is_ghost` alone for it: under NHL nobody is ghosted for offside.
The bot answer to being out of play is the tag-up override in
`_state_off_puck`; a carrier with a teammate out of play holds the puck short
of the blue line (`offside_brake` on the puck), since carrying it in is an
immediate whistle. The coverage reads in `defensive_verbs.gd` and `role_reads.gd` still read
`is_ghost` on purpose — an NHL offside skater is physically on the ice.

A teammate owing a tag-up is a TEAM state, not a personal one: until the whole team
is out, nobody may enter (`offside_brake`'s `hold_line` keeps the line shut
even once the puck is in), and the carrier keeps its carries, feeds and
rims out of the zone (`RoleContext.zone_entry_blocked`). The brake runs on
every tick, decided or not — a throttled bot still moves on its cached vector.
An out-of-play bot is also never the elected loose-puck chaser: it would refuse
the chase while nobody else was sent.
