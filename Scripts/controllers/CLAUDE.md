# Controllers

Scope: `Scripts/controllers/` — the layer that drives actor bodies from
decisions. Controllers use the domain to decide and reach into infrastructure to
execute; they never reach up.

## The goalie

Every match plays the keeper; how he plays is `Scripts/domain/keeper/CLAUDE.md`.
These files hold him in the game:

| File | Owns |
|---|---|
| `goalie_controller.gd` | his seat, which every caller, the puck, the wire and the replays address: his node, puck and net, the puck's signals routed to whoever plays him, the host's snapshots and a client's interpolation of them (the fallback), a client's newest blob of his sim state (`receive_wire_state`), the reads the shot log takes of him |
| `keeper_controller.gd` | the keeper in that seat: KeeperPositioning at the planner's rate, KeeperMotor at the tick, the node placed on him and his gear's save boxes on its part bodies (`Goalie.set_stand_in` / `seat_save_box`), a shot read and saved (KeeperShotRead, KeeperSave), a glove catch held and covered, a loose puck he can reach covered (KeeperCover), a puck a carrier of theirs drives at him with jabbed off it (KeeperPoke), a pad reached out for a puck a carrier of theirs in tight has wide of him (KeeperReach), his hands set low for one he is down against (KeeperHandsLow), one at his feet an opponent beats his cover to swept to the corner (KeeperClear), a loose one in front only he can get to skated out for (KeeperFetch), a rim stopped behind his net (KeeperTrip), a screened shot read late and a screen looked round (KeeperScreen); played on the host (`step_sim`, his tick), drawn on a client from its predictor and in a replay from the wire; his whole sim state written to an online snapshot, snapping him to it (`wire`, `append_wire_state`), and rebuilt from one (`apply_wire_state`) |
| `keeper_predictor.gd` | a client's own keeper for one goalie (`KeeperPredictor`): re-seeded from a snapshot's blob, stepped by `step_sim` to the render instant against a shadow world, its own blob and drawn state kept per broadcast tick and re-stepped only when a snapshot disagrees beyond a centimetre, the drawn state blended between its two stepped ticks; its rules are `Scripts/networking/CLAUDE.md`'s goalie invariant |
| `keeper_restep_ease.gd` | what a client draws when that prediction jumps (`KeeperRestepEase`): eased from what was on screen onto it, a teleport snapped |
| `keeper_world_source.gd`, `game_keeper_world.gd` | the shadow world the predictor steps against: the interface, and the game's (this client's predicted skaters and puck, read-only) |
| `keeper_shadow_puck.gd`, `keeper_shadow_skater.gd` | the shadow world's puck and skaters: the actor classes with their ready-time rig, group and effects skipped, so the keeper reads them as the real ones and nothing else finds them |
| `goalie_state_machine.gd` | the stance enum the wire carries (`state_enum`) and the bots and the pad sounds read, and its families |
| `goalie_world_view.gd` | one scan of the skaters a tick, shared by every read of them |

The goalie's rules in `Scripts/domain/rules/goalie_*.gd` are pure and shared:
the rebound doctrine (`GoalieSaveRules`), the push kinematics his footwork runs
on (`GoaliePushRules`), where a pass in flight is shot from (`GoaliePassRead`),
and how a body hides a shot from him (`GoalieScreenRules`, by which he reads a
screened shot late, loses his look at a hidden puck and looks round a screen,
and which the bots read to clear or not make a screen in front of their own
goalie).

### Delete the copy, don't correct the number

Nothing connects a literal to the collider it was copied from, so every
hand-built replica of the goalie elsewhere — in the bots' model of him, in an
instrument — drifts off the body that actually makes the saves, silently and
without anyone being wrong on purpose. Anything that believes something about
his SHAPE derives it from his own anatomy and gear (`KeeperAnatomy`,
`KeeperGear`), so changing the body moves every reader of it for free.

## Beatable realism

The goalie should look and move like a real goalie while staying deliberately
scorable. **Realism should not produce an unbeatable goalie; it should produce
one who gets beaten the way an NHL goalie gets beaten.** Making him better is
not the failure mode — closing off a way he *ought* to be beatable is, and a
save count alone cannot tell the two apart.

Two traps, both measured on the goalie before him:

- **A goalie who pre-commits cannot be read, and being readable is the game.**
  A change that makes him block or commit earlier tends to measure as *more
  saves* AND *deception ceasing to pay*. Deception paying negatively is the
  tell: a change with that signature is wrong even when the save count
  improves.
- **Blocking concedes the top of the net.** Any path that blocks a shot already
  read as elevated is strictly wrong.

## Difficulty

Goalie tuning is bundled per tier in `GoalieSkillProfile`: the keeper takes its
reads and speeds (`KeeperController._tier`). Whenever the bots' shot model reads
the same quantity, the two must be synced (`AIGoalieModel.set_goalie_profile`)
or the bots score against a goalie they do not face. See the AI MIRROR note in
`goalie_skill_profile.gd`.

## What kills a collaborator extraction

**A collaborator may accept any number of inputs written from outside. It must
exclusively own every field it writes itself.**

A collaborator taking twenty fields its caller writes is healthy; sharing
ownership of one field is not. Once the caller writes a field the collaborator
also writes, the caller has re-derived when to write it — the lifecycle — and
the collaborator's own updater for it is dead from that moment. Measured on the
old goalie's collaborators, the contested fields per collaborator (0, 2, 2, 12)
predicted the methods that died (0, 0, 0, 17 of 27), none of which failed
anything.

The layout that stays healthy: tuning pushed at config time, geometry set once
at setup, its own state owned outright, and an explicit "requests to the
caller" block read after its per-tick entry point, which takes the world as
arguments and clears its own outputs at the top.

## SkaterController

`SkaterController` delegates to eight `RefCounted` collaborators —
`SkaterAimingBehavior`, `SkaterIKCoordinator`, `SkaterPoseCoordinator`,
`SkaterShotPoseCoordinator`, `SkaterSkatingCoordinator`, `SkaterStickCheck`,
`SkaterSettleGate` (the settle lock a hard catch leaves; its deadline
contract is in `Scripts/networking/CLAUDE.md`), and `SkaterFightHands` (a
fighter's two fists and what the holding hand holds, stepped on live ticks
only and laid back on a replay, like the pose bridge). `GameManager` calls
methods on the controller and never pokes collaborator internals.

**Attributes, one line each.** Skating splits three ways: top speed rides the
skate profile alone (size never buys it), first-step burst and agility ride
height and weight, so a small player is explosive and shifty without owning the
top gear, and a heavy build feels it in the TURN rather than being glued to the
ice. No build
tracks the cursor more precisely ("your hands are you"). The blade caps derive
from lever geometry instead: the long lever sweeps but cannot cut back, the
short lever is the scalpel. Shot power means "what a charge buys you, and how
fast you can charge it", never the uncharged snap. Full detail lives in
`Scripts/domain/state/CLAUDE.md`.

`apply_attributes` is **idempotent**: it captures baseline values on first call
and recomputes from those baselines every time, so repeated applies (the
free-play picker) never compound. Config objects built from `@export`s are cached
here and rebuilt on apply — do not restore per-tick rebuilds for live tuning,
which is not a workflow on this project.

## The gait publishes channels; it never writes body rotations

`SkaterSkatingCoordinator` is the whole procedural gait — no animation clips,
everything derived from replicated velocity plus the intent byte, so it costs
zero network state and a wire-fed remote animates identically to a
locally-simulated one. It runs at RENDER rate (`Skater._process`,
visibility-gated) and is guarded by `not is_replaying` so reconcile replay never
over-spins the phase — which also means it can own no timer, and is why the
celebration window is aged by its callers at physics rate instead.

**It writes leg swing, the ankles' give-back, edge loads and the crouch drop directly
onto `Skater`, and never a torso or lower-body rotation.** The crouch lowers the
visible body only — it is render-rate, and the hands and blade hang from the
gameplay frame — except in the held poses (block, faceoff set, knockdown), whose
layers hand the frame their drop by their weight (`GaitPose.frame_share`)
because those hands are posed in a frame that went down with the body. Everything rotational
is *published* as a field for `SkaterPoseCoordinator` to sum into one write:
`trunk_pitch_add` / `trunk_roll_add` (torso texture), `stop_yaw_offset` (hockey
stop), `travel_align_yaw` (hip-to-travel alignment, which the pivot also drives
while engaged), `shot_hip_yaw` (shot coil and uncoil), and `pivot_hold`
(authority, which fades the generic facing-lag pump out of the sum). Two writers
tracking one rotation on different clocks is a wobble, not a pose — hence one
summing site rather than five writers. The trunk texture in particular goes onto
the cosmetic torso and helmet BONES, never onto the `UpperBody` node,
whose rotation carries the blade markers and is therefore gameplay geometry.

### The legs skate a state, and the state is the physics' decision

`SkaterLocomotion` owns the locomotion half: glide, stride, crossover, carve,
backward, shuffle, skid, tight turn and stop. Which one is not re-guessed from
how the stick happens to point; it is what the movement model is doing
(`LocomotionRules`, a pure function of velocity, move intent, brake, facing and
the measured turn — all derived from replicated state). Two quantities decide
it: whether the skater is **driving** (the stick's component along travel,
which is what the physics thrusts by; against travel it is a skid) and how much
of the edge's grip the travel's curve is **using** (centripetal acceleration
over the league's `turn_accel`, not the build's own grip, so the same curve at
the same speed reads the same on every build). How hard the legs stride is the
speed over the BODY's full pace (`gait_full_speed` × leg length), never the
build's top speed: the picture comes from height and weight, not from stats. Driving straight is a stride, driving
through a turn a crossover, coasting straight a glide, coasting round a turn a
carve. A stick held straight across travel turns the skater with no thrust, so
it is carved, never crossed over. Each state owns its legs outright while it
holds weight; nothing fades against anything else.

Things the split alone would get wrong, handled where noted:

- **Crossovers commit, corrections do not.** A steering tap at speed does curve
  the travel, but skaters correct a line on their edges and cross over only
  through a held turn. The crossover eases in slower than anything else, and
  SIGNED — taps alternating sides have to pass through zero, so they cancel —
  and the part of a turn not yet committed is skated as a carve.
  `test_body_chain.gd` holds both halves and the coasting carve.
- **The weights say whether, not how hard.** From half the thrust
  (`LocomotionRules.DRIVE_FULL`, a stick 60° off travel) the legs are pushing;
  how hard is the stroke's amplitude, which follows the measured acceleration.
  A linear split made a 45° arc half carve.
- **A turn's inside is the curve, never the stick.** `turning` is signed by
  the way the travel curves, and the classifier takes the side from it. Once
  the travel has come round to a held key the stick lands on alternate sides
  of it tick to tick, and a pose keyed to that swapped its legs every frame.
  The carve and the tight turn ease signed like the crossover, so a reversal
  slides the legs through centre. Their lead is along travel, so the legs
  carry it by travel's share of the hips' forward axis, never its sign: with
  the cursor ahead and the momentum swung behind, travel crosses the hips and
  a sign swaps the skates in a frame. `test_gait_turn_continuity.gd` holds both.
- **Backward, the crossover is the same stroke run the other way.** Driving
  backward through a turn is a crossover too, a coasted one stays in the
  C-cuts. The turn's side is the travel's, so against hips that face the
  other way the legs swap, and the pushes go ahead of the hips instead of
  behind (`strokes`, by travel's share of the hips' forward axis, which is
  zero side-on, so a pivot passes through no crossover at all). It sits to
  `backward_stance`, and the shoulders' lead (`turn_lead`) turns over with it.
  `test_backward_crossover.gd`.
- **The cadence is the stroking states' own.** The stride phase advances at the
  stroking states' rate averaged over them alone, so a crossover sharing the
  mix with a carve fades in amplitude, never in tempo.
- **Speed sets the tempo, and acceleration quickens it.** The speed law
  saturates at a cruising ceiling. Driving hard steps faster at any speed
  (`accel_cadence_rate` × `effort`), past that ceiling, because each push gives
  only so much. A start is quick short steps that lengthen into the stride as
  the acceleration tapers off. A floor that fades with speed alone cannot draw
  that: the physics reaches its fade in ~0.4 s, and the cruise tempo takes
  over while the skater is still gaining speed. `test_gait_step_events.gd`
  holds the shape.
- **The glide is the remainder.**
- **The sit goes down at once and comes up slowly**
  (`SkaterSkatingCoordinator._let_up`, `sit_let_up_omega`). Each state brings
  its own sit, and through a change of state one fades before the next has
  come on. Followed exactly, a skater pivoting from backward to forward bobs
  up mid-turn and sinks again.
- **The weights ease on springs, not lags** (`EaseRules`, critically damped,
  ω = `OMEGA_PER_RATE` × the blend speed): the mix, effort, the loaded stance
  and the stroke's intensity, and the stance layer's blend. A lag answers a
  change of state at full rate on its first frame, and every leg target is a
  blend of those weights, so the body stepped in a corner on every change of
  state: the crouch dropped at ~4 m/s from rest the tick a stop began. The
  shuffle keeps its lag: its step is laid from the base closed, where a quick
  onset costs nothing and a slow one lets the planted skate slide
  (`test_shuffle_steps.gd`). `tests/instruments/actors/test_body_smoothness.gd`
  measures the per-frame jerk of every bone through each transition.

The legs are solved from where the ankles go (`LegIK`): `GaitPose.seed_legs`
places each ankle from the stroke's joints on the stance, lays on the states
authored as where their skates go, and solves the leg to it; the layers lay
their joint offsets on that. Every state but the glide is authored that way
(`SkaterLocomotion.authored`): the stride (`_stride_path`, below), the crossover (`_crossover_path`, the stride's
phase law with its own landings: the outside skate lands crossed over and
pushes back out, the inside one pushes under the body, so they cross every
step), the carve and the tight turn (both down, the inside skate leading; the
tight turn sits to `tight_turn_stance` on a base `tight_turn_spread_m` wider), the
hockey stop (`_stop_path`, both planted wide along travel with the hips sitting
back of them, turned square across it — the body holds its facing through it, so
the cursor turns only the shoulders (`SkaterMovementRules.is_hockey_stop`); it sits to `hockey_stop_stance`, deeper
than a stride's reach asks, and once dug in is held down to
`hockey_stop_release_speed`, so he rises out of it as he comes to rest), the skid (`_skid_path`, a snowplow),
backward C-cuts (`_ccut_path`, out and ahead and back in, sat to `backward_stance` at
least, since a backward skater's hips stay low whatever he is pushing) and the side-step
(`_shuffle_path`, step-together in any direction: a side-stepping blade cannot
glide, so each skate holds its place on the ice while the hips pass over it,
and the cycle is laid over the ground, one `shuffle_step_distance` a cycle;
`_sense_step` steps only for the shuffle itself (the brake with a stick, slow:
`SkaterMovementRules.is_shuffle`) and, let go, holds the step through its
settle to rest; an unbraked push from rest, any way, is a start and never a
step, `test_shuffle_steps.gd`).

**The stride pushes out and back from under the hips, and starts from a V.**
Each push drives out and back, the toe turning out; the recovery lifts and
swings the skate back in along the same line to land ahead of the hips, the
skew making the push the fast half, and both skates shift under the body
toward the support leg in phase (the rock). From low speed the skates push
from a V: a skate's track over the ice is the leg driving it out at
`vee_push_speed` while the body carries it forward at the ground speed, and its
blade lies along that track, so the slower the body the further out it turns
(up to `vee_toe_max_deg`), held through the stroke, with the push square to
the blade; it hands back to the authored stroke by the speed its track comes
down to the stride's own toe-out. Driven out of the V the steps are run: each
push is at least `vee_drive_amplitude` of a full one, by the V's share and by
the drive (`SkaterLocomotion._drive`, the measured acceleration eased, so a
skater pushing on a man or the boards does not run in place), the recovery is
picked up (`vee_lift_m`) and lands ahead on a driven knee (`vee_land_fwd_m`),
and the tempo starts at `dig_in_cadence_rate`. The lift is as high as the
body's smoothness bounds allow (`test_body_stays_smooth.gd`): the seat follows
the lower runner, and a skate picked up higher jolts the trunk.
`.claude/hooks/render-strip.sh startsteps` draws it.

**The shuffle is a chord, and nothing about it is on the wire.** The movement
model reads the brake and the stick it already has: at or below
`SHUFFLE_MAX_SPEED` the brake with a stick drives the body toward the stick at
`shuffle_speed` (on the stop's own edges, at `stop_decel`, so a stop slows
straight into it), and above it the brake is the stop and the stick is ignored.
The local input is shaped before it is recorded (`ShuffleStepShaper`): a shuffle
let go of holds its stick until the step-together closes and brakes to rest
there, and a stick already driving along the travel when the brake goes on at
speed is held off, so W held through a stop stops. Bots shuffle only onto a
one-timer's line, wound up (`InputState.bot_shuffle`): otherwise their brake
keeps steering in the stick, so `AIController.apply_decision` drops it under
the brake below the gate (`AIBotMechanics.braked_stick`), and `AICarryRollout`
prices a BRAKE as that stop. The glide is the stance with a joint-space
edge sway and, out of a turn, a light inside knee; as it comes still it stands on
the ice like the authored states (`SkaterLocomotion.on_ice`, `1 − glide × speed`)
on soft knees (`rest_stance`), so a standing skater's lean settles over two
planted blades instead of rolling one off the ice — no knee change can put a
blade back down there (`test_blades_stand_on_the_ice.gd`, the stop from the
side). The reach sit still follows `authored`, the strokes' own share, and each
stroke's reach counts by its weight in it, so nothing switches on as a state
fades. Three things make them stand on the ice:

- **They sit as low as their pushes need.** A leg can only reach so far out at
  the hip height it is at, so the crouch moves, by the authored share, toward
  the one that lets the furthest skate reach the ice (`GaitPose.reach_hip`,
  capped at `stride_sit_max_deg`). The reach eases in near full stretch rather
  than halting the knee mid-swing, depth first so a target too deep to stand on
  never stands the leg straight under the hip. Driving hard reads deeper and
  wider than cruising for that reason, not by a separate tunable. Every one of
  those corrections moves by the authored share, so none switches on.
- **They are authored on the ice, not on the hips.** The hips pitch with the
  lower body and tip with the balance lean about the ice under the body, so
  their targets are turned through that tilt (`GaitPose.ice`, `lean`): the
  skate stays where it was put and the body goes over it, so a turn's bank
  puts both blades on their edges. The stop and skid scrape along with the
  body instead (`SkaterLocomotion.sliding`): they keep their place under the
  hips and the lean only lays them level, or a stop's lean would pull the hips
  off its front skate.
- **They aim the runner, not the ankle.** Their blades lie flat along their length
  on whatever edge the leg rolls them to (the ankle's level give-back), and an
  edge raises a runner toward its ankle, so the ankle comes down by what the
  edge takes off and the leg is solved again.

A layer that widens the base does it the same way: `GaitLayer.stance_width`
is an ankle offset the solve reaches on the ice, so the loaded stance widens a
stroke's path rather than rolling the solved legs off it.

### Overlays are layers, and the order is the priority

Everything the gait lays on the stroke — the faceoff stance, the loaded skating
stance (Shift), the shot loads and kick, the check commit and drive, the fight
stance, the press (a driver's lunge into the man, a dug-in man sat back into it, a held
man straining along his own skate),
the stick lift, the celebration bounce, the stagger, the block and the
knockdown — is a `GaitLayer`
(`Scripts/controllers/gait/`). The coordinator runs them lowest priority first
over the locomotion pose in a `GaitPose`, one stage at a time:

| Stage | Composition | Why it sits there |
|---|---|---|
| `HOLD` | max with the pivot's | how much the layer sets the feet |
| `FLOOR` | max over the floors and the width; the sit eased onto the floor (`_sat_on_floor`) | a floor, so order cannot matter; a bare max against the sit turns a corner where a fading floor crosses it |
| `LEGS` | additive on the joints | before the knee solve: the fore-aft compensation must see it |
| `TRUNK` | additive texture; sinks; `wobble` | `wobble` skips the trunk inertia filter |
| `OVERRIDE` | lerp owned channels to the layer's pose | last, so it takes everything beneath |

The override is what makes the priority real. It lerps the channels it owns
toward its own pose by its weight, so the stroke and every additive layer below
it fade with no layer knowing about another. The block owns the legs, the drop
and the ankles, and unplants its kneeling leg; the knockdown, last, owns the
legs, the drop, the plants (the blade contact seat, `Scripts/actors/CLAUDE.md`),
the mohawk yaw, the edges, the trunk and the wobble — and through the get-up
it owns the kneel too, solving each thigh so a foot pivot never goes under
the ice. A stumble is that kneel's last stage entered from standing
(`SkaterController.knockdown_getup_left` reads a stumble's timer onto it), so
it is drawn by the same layer with no branch of its own. **A layer never suppresses another with a
`(1 − other.weight)` factor** — if one must win, it is an override above the
other. `test_gait_layers.gd` holds the order and the knockdown's mask.

A layer reads replicated state only and writes only the pose and its own
published fields (`GaitFaceoffLayer.blend`, `GaitShotLayer.hip_yaw`). Its clock
lives in `advance` (render rate, so no timer gameplay reads), which also
reports whether the layer contributes this pass: an idle layer's stages are
never called, so `advance` may answer false only when every stage would leave
the pose untouched (to within the shared 0.001 blend floor).

The upper-body overlays (the shot coil, the follow-through blade, the
celebration's raised stick, the block's torso lean) are not layers: they move
the gameplay frame and the blade, so they stay in the pose coordinators at
physics rate.

### A change of who poses the stick is eased, not cut

The tracked IK, the slapper's wind-up, the follow-throughs, the shot block and
a fighter's fists (`SkaterFightHands`, the stick down and the top and bottom
fists on the hand and blade markers) each place the hand and blade from their
own geometry, and none starts where the
last left off — a change of owner moved the stick up to 1.8 m in a tick.
`SkaterPoseBridge` runs after the tick's last write: on a change of owner it
holds the stick last drawn and eases the new owner's pose in from it (0.15 s;
0.05 s into a follow-through, which is the shot's own whip; none into a fight,
whose fists ease themselves off the stick, and `FightGuardRules.EASE_S` out of
one). It advances on live
ticks only — reconcile treats the live tick as the truth, and a bridge advanced
through a replay would play its ease twice — and its effect rides the hand and
blade the wire already carries. The same rule shapes the rest of the
hand-offs: a whip's attack takes `whip_attack_time` however long its finish, the
celebration's stick and fist pump ease in and out over `CELEBRATION_EASE_S`,
and the slapper and block take their pose from the lean and twist they find
rather than zeroing them first.

**The stride's hand pump is drawn, never posed.** Both hands on, the stroke
swings the top hand across the body (`SkaterIKCoordinator._stride_pump`), the
stick pivoting about its blade. It is an offset on `Skater.drawn_top_hand()`,
which the arm, the stick and the bottom hand are drawn to; the `TopHand` marker
every claim reads never takes it. A start pumps harder than a stride: its
first steps come before the stroke has any strength, so the same swing is also
driven by the start's dig (`push_dig`, eased as `_start_pump`) at
`start_hand_pump_m`, and a let-go bottom hand swings by it too. It fades with
the dig as the stride's own pump comes on. Without the puck the start takes the
bottom hand off the stick altogether (`_start_release`), so the free arm pumps
and the top hand carries the stick alone; a carrier, a shot and a tied stick
keep both hands on.

### Where the hands hold the stick

The reach solve (`TopHandIK`) decides where the BLADE may go: the cursor's
projection onto the reach, the rim, the two-hand limits. Its own hand lies on
the line from the shoulder to the blade, raised over the shoulder when the
blade comes inside the stick's span, which at a dangle's distance stands the
shaft up past 60° with the top hand at the chest and the elbow winged level
with the shoulder. So with the puck that hand is not the one the tick writes:
the `TopHand` marker takes the hand a player holds that stick with
(`StickHoldRules`, `SkaterIKCoordinator._held_hand`), turned there about the
blade so the stick keeps the length the solve gave it. It is the marker's, so
the stick every peer draws, the wire carries and every claim reads is one
stick. The solve's hand is kept beside it (`reach_hand_local`) for the one
thing that measures how far the arm is out, the reach lean.

- **Without the puck the stick is the top hand's alone, and that is the
  solve's own hand, kept ahead of the trunk (below).** Off the puck a player carries his stick in one hand, on
  the line from its shoulder to the blade, out along it to reach: the reach
  the coaching asks of a defender, and exactly what `TopHandIK` solves. So the
  two-handed hold below is a carrier's, and how much of it is on is the
  **grip** (`SkaterHoldEase.grip`), eased on the tick toward `has_puck` in
  about a quarter second and replayed like the fold. Never put the pocket on an
  empty stick: it turns every defender's blade off the shoulder's line, and
  the bots' whole defensive shape moved with it
  (`test_five_on_five_set_shape.gd`). Never draw a lone hand back along the
  shaft for a blade in close either: the shaft then runs through the near leg,
  the clearance shoves the hand out, and the arm's line crosses the elbow's
  pole. A pickup folds the chest in one tick (`chest_fold`), so until the grip
  has come on the hand is the one the empty stick had, through the solve's
  inverse off the unfolded shoulder (`_free_hand`). `test_empty_stick_hold.gd`.
- **A blade inside the stick's span chokes the grip** (`Skater.grip_choke`,
  `TopHandIK.close_choke`). The solve's own answer to a blade in close is to
  raise the hand, which at 0.75 m stands the full stick up with the fist at
  the shoulder and the arm folded shut on it. The top hand slides down the
  shaft instead, by three quarters of what would leave it at its rest height, and the
  shaft stands up for the rest; the butt comes out above the hand
  (`SkaterStickRig`). **The choke seats the hand and never the blade**: the
  blade is solved with the whole stick (`_solve_top_hand`) and the hand
  re-seated on the choked one, so nothing a claim reads of the blade moves
  and the long stick's inner bound stays its cost. Never place the blade by
  the choked stick: a blade placed by it moves the choke that placed it, and
  the two chase each other. It is read off the `Blade` marker as the last
  tick left it, on the ice under it, the same on every peer, and stepped
  before the tick places the stick (`Skater.step_close_choke`). It is the
  tracked stick's, with the puck or without; whoever else poses the stick (a
  shot, the block, the commit, the address, a celebration, a fight) takes
  none. A blade a clamp moved (boards, net, goalie) is held to the whole
  stick too (`_arm_for_clamped_blade`). `test_top_hand_ik.gd`.
- **The hand stays ahead of the trunk** (`StickHoldRules.ahead_of_trunk`,
  `_ahead_of_trunk`). The line from a shoulder to a blade off the far hip
  runs through the belly, so the held hand, with the puck or without, is
  turned about the blade until it and the shaft where the other hand takes it
  are ahead of the trunk's front; it goes back only round its own hip. The
  trunk is as wide as the shoulders, so a hand hanging under its own is clear
  and an ordinary reach moves nothing. The butt a choked grip leaves past the
  hand is kept ahead with it. Ahead of a body square to the boards is
  through them, so the hand stops at their face. `test_stick_hold_rules.gd`.
- **The blade stays out from between his skates** (`legs_footprint_m`,
  `_out_of_the_legs`). A blade under the body has its shaft through a leg, so
  the tracked blade, with the puck or without, is held out to the footprint
  along its bearing from the body's centre, across the ice in the facing's
  frame as the carrier's floor is. The check commit, which poses its own
  blade in tight, fades it out. `test_empty_stick_hold.gd`.
- **A cursor behind him does not bring the stick in**
  (`CarryPostureRules.reached_out_behind`, `_held_out`, `behind_reach_m`). The
  blade's range stops at his side line, so a cursor close in behind him parked
  it at the legs' footprint beside his hip with the shaft stood on end. Behind
  the side line the cursor's distance is raised to the stick's span along its
  bearing, eased in over the first quarter metre back, with the puck or
  without; ahead of and beside him it is as it was.
  `test_carry_posture_rules.gd`.
- **The drawn bottom hand lets go of a shaft inside the trunk**
  (`update_bottom_hand`, `_behind_trunk`): where its grip point lies behind
  the trunk's front it comes off the stick to its rest, as it does for reach.
- **The drawn bottom hand holds where its wrist can**
  (`BottomHandIK.wrist_grip`, `update_bottom_hand`). On the backhand the
  shaft's butt points at the bottom shoulder, and a hand held at the far end
  of its reach is on a straight arm lying along the stick, the shaft 10–20°
  off the forearm. The grip slides up the shaft, to a fist's gap off the top
  glove at the nearest, until a bent elbow can square the forearm to the
  wrist's range; the slide is eased as a share of its room, so a grip the
  reach draws up the shaft takes it along. The elbow's swivel cannot do this:
  a straight arm has none. Where the slid grip still leaves the wrist far past
  its range (a carry held out wide on the top hand's side through a turn) the
  hand comes off the stick to its rest (`_wrist_lets_go`): latched between two
  angles, so it settles on the shaft or off it, and ramped, since the
  release's spring takes a step as a jolt. A shot keeps both hands on.
  `test_bottom_hand_ik.gd`, `test_bottom_hand_lets_go_for_its_wrist.gd`, and
  the audit's `bottom wrist past its range`.
- **A defender's bottom hand is off the stick** (`_defends_one_handed`, drawn
  only): the other team has the puck on a stick, and nothing he is doing asks
  for both hands (a lift, a tie, the commit, the address). A loose puck, or his
  own team's, has both hands ready for it.
- **The hand lives in a pocket off its own hip, and the stick pivots through
  it.** A stick is 1.02 m across the ice at its lie, so a blade that far off
  the pocket is held on the lie with the hand at the waist; a blade further off
  draws the hand out toward it, and one nearer draws it out to its own side
  and back, the stick across the front of the body. The hand takes half of the
  draw that would keep the lie (`draw_share`) and the shaft stands up for the
  rest: all of it moves the hand sideways twice as fast as a blade coming
  straight in. The hand's height is never chosen: it is what the rigid stick
  leaves. `test_stick_hold_rules.gd`.
- **It is closed form, and smooth by construction.** Every join is eased
  (`eased_in`, `soft_cap`), and a term that fades does so over a distance, not
  a bearing (a blade passing close by the pocket swings through any bearing in
  a few ticks). Never search for the hold and never filter it: a searched hand
  hops between answers, and a filtered one lags the blade it holds, so the
  drawn stick stops being the tick's.
- **The hand never passes over the blade** (`StickHoldRules.crowded`). The
  blade lies along the shaft from the hand, so a blade brought in under the
  pocket (pushed back by the net with the body close on it) would face about.
  As the blade's lead over the hand runs out the hand turns about the blade
  toward the reach solve's own, which is behind it on the shoulder's line. The
  net's push stops short for the same reason (`_net_push`): the least of it
  that clears the blade as the pass will leave it, the arm rebuilt for the
  pushed blade and the hand held on it (`_held_in_net`). A stick held from
  beside the cage is never pushed out of its back
  (`NetBladeCollision.reaches_from_beside`): by its hand, and by the body
  once the hand has come in over the twine after a blade in the cage.
  `test_blade_keeps_its_facing_at_the_net.gd`.
- **A carrier's blade is laid along the held shaft.** The cursor names
  mid-blade, so the target steps half a blade back along the shaft
  (`_blade_target_along`): solved once along the shoulder's aim, then laid
  again along the held shaft where that landed. The second lay holds the stick
  under the carry's settled fold and its whole grip (`_lay_fold`), never the
  eased ones, so the blade is a function of the tick's state. An empty stick's
  hand is on the shoulder's line already, and takes the one lay.
- **The pocket hangs from shoulders under the ready fold** (`ready_fold`,
  `SkaterHoldEase`): the chest folded over a tracked stick, 36° carrying and
  24° without the puck, less as the blade comes in and 8° at least. It is
  eased on the tick, stepped once a live tick on every peer
  (`Skater.tick_pose_update`), and the gait draws the same fold on the trunk
  past its own filter (`GaitReadyLayer`, `GaitPose.eased_pitch`), so a pickup
  moves the hands and the trunk together. It is tick state the blade pass
  reads, so a reconcile's replay plays back the fold each live tick left
  (`PredictedState.hold_ease`) rather than stepping it again. Deeper than
  the fold the reach solve measures its shoulders at (`chest_fold`): the reach
  the tick allows is the shallower fold's, and shoulders ahead of the solve's
  are only ever nearer the hands.
- **It is the tracked stick's, with the blade on the ice** (`_hold_share`,
  under the grip).
  The centre's address and a knockdown pose their own hands and a lifted blade
  is turned up about them, each on its own ease; a shot, the block, the check
  commit and a celebration own the stick outright, and the pose bridge eases
  the change. Out toward the rim the hand leaves its pocket for the solve's
  own, between half and nine tenths of the arm's reach (`reaching`): held in
  the pocket to the arm's end, the stick swings off the arm's line the instant
  the blade comes back.
- **The body comes down to the stick.** A top hand at the waist under
  shoulders 1.45 m up locks the bottom arm straight and bunches the hands, so
  besides the fold he sits (`carry_crouch` carrying, `ready_crouch` without
  the puck, standing; `SkaterController.ready_sit`).
- **A carrier gives up the tight range for it.** No two hands can be drawn
  holding a stick whose blade is at its skates, so a carrier's cursor is held
  out to a floor (`carry_reach_min_m`, below). An empty stick keeps the range
  down to the legs' footprint: it is more restricted with the puck than
  without.
- **A shot's stick hangs from the same shoulder.** The wrister's finish and
  the slapper's wind-up and finish place the hand themselves, off the shoulder
  the body is drawn with (`SkaterShotPoseCoordinator._drawn_shoulder`: the
  trunk's, under what the ease still has of the ready fold). Off the marker
  the hand of a shot let go from a folded chest lies in the armpit. The
  wrister's finish is posed in the same level frame as the hold, from the
  hold's pocket out along the shot and back to it: authored in UpperBody's
  frame it leans with the body, which at speed tucks the hand back under the
  chest and puts the blade at a height read for another span.
  `test_wrister_finish.gd`.
- **A shot is both hands' work.** Three things keep the bottom hand on, from
  the press to the end of the finish. The wound-up blade is held at the pass's
  own fixed point, the smoothed blade carried with the skater
  (`_frozen_blade`): never the `Blade` marker read back, which the hand solve
  lands past the blade it was given once the body leans, so a target read from
  it walks out to the one-handed rim, 0.4 m in a third of a second skating.
  The wrister's finish comes in toward the bottom shoulder as far as that hand
  needs to keep hold (`BottomHandIK.drawn_in`, eased in before the reach runs
  out). And the drawn hand does not let go for reach while a shot has the
  stick (`_shooting`): short of its grip, the arm reaches as far as it goes.
- **He stays over the stick through a finish** (`_finishing`,
  `SkaterController.ready_sit`): the ready fold and sit hold their empty-stick
  values through `FOLLOW_THROUGH`, the same on every peer. Released to nothing
  there, he stands up through the finish and sits down again after it.
- **The finish's stick leaves at speed and eases into its hold**
  (`SkaterShotPoseCoordinator.whip_envelope`): the pose bridge eases its
  start, so an attack that eases in as well goes nowhere for the bridge's
  ticks and stops dead after them. What has no bridge (the trunk's
  through-twist and lean, the legs' kick, the slapper's blade leaving contact)
  rides `finish_envelope`, eased at both ends, over the same `whip_attack_time`.
- **A wrister's finish is as high as its shot**
  (`wrister_follow_through_flat_share`): the hands' rise and the blade's lift
  are the high rung's, and a shot along the ice takes that share of them. The
  loft is latched at the release (`SkaterStateMachine.follow_through_loft`)
  and restored through a reconcile with the finish's power: read live, a
  scroll mid-finish moves the stick.
- **What is still only drawn is small.** The stride's pump and the shaft's
  clearance ride `Skater.drawn_top_hand()`, and the stroke's cup rolls the
  blade about the hosel line (`Scripts/actors/CLAUDE.md`), which curls the
  drawn toe ~12° off the marker's. The contact the claims and the deflections
  read is the marker's.

`test_carry_hold.gd` holds the carry on the live rig, and
`.claude/hooks/render-arms.sh` prints the hold per frame (hand and shoulder
heights, the shaft's angle, the hands' spacing, both elbows).

### The gait's numeric core is native

Where the extension is built, `NativeSkaterGait` runs `SkaterLocomotion`, the
alignment and pivot read, the reach sit and `GaitPose`'s stance and leg solve;
the coordinator reads the hips' tilt off the skater, runs the layers over the
pose the port loads into `GaitPose`, and publishes. The GDScript is the
reference and the fallback: change `skater_locomotion.gd`, `_align_to_travel`,
the reach sit or `GaitPose.solve_stance` / `seed_legs` / `seed_trunk` and the
port changes with it, or `test_native_gait_parity.gd` fails. A layer must read
only what `load_native_legs` / `load_native_trunk` fill — the leg solve's own
state (`GaitPose.leg_l`, `_gripping`) and `_locomotion`'s fields stay stale on
the native path, as does every alignment and pivot field but the published
ones (`travel_align_yaw`, `pivot_hold`).

### The blade pass is native

Where the extension is built, `NativeBladePass` runs the whole of
`SkaterIKCoordinator.apply_blade_toward`: everything from the cursor to the two
markers, the clamps included. The GDScript is the reference and the fallback.
Change `apply_blade_toward` or anything it calls (`_solve_top_hand` and its
reach limits, `_board_reach_limit`, `_out_of_the_legs`, `_blade_target_along`, `_held_hand` and `_ahead_of_trunk` (and
`StickHoldRules` under them), `_carry_backhand_stop`, `_commit_hand_pose`, `resolve_blade_against_goalies` (and
`GoalieGearCollision` under it),
`_net_push`, `Skater.clamp_blade_to_walls`, and the
`TopHandIK`, `NetGeometry`, `NetBladeCollision`, `ReachPurposeRules` and
rink functions under them) and the port changes with it, or
`test_native_blade_pass_parity.gd` fails. A tunable the pass newly reads goes
into `_sync_pass_config` too, and the hold's config and bands go over each
time the config is rebuilt (`_sync_hold_config`). What the pass reads live from
the controller and the skater mid-tick comes in as a scalar the GDScript
computes (`chest_fold`, `_reach_floor`, `_hand_forward`, `_hold_share`,
`_lay_fold`, `ready_fold`, the grip, `_reach_behind`, `Skater.close_choke`), so the two paths share one definition; the one the GDScript re-reads after a release — the chest's
fold, on `has_puck` — the port drops when it resumes without the puck.

### Pose the hand, not the blade

The tracked path is blade-first: the cursor names a blade position and
`TopHandIK` solves the hand as a consequence. A **held** pose that wants the
blade in tight cannot be authored that way, and the check commit is the worked
example.

`TopHandIK` has two regimes. Inside the stick's resting horizontal reach it goes
CLOSE, which pins the hand's XZ **at the shoulder marker** (or, round the
forehand, its floor out from it along the aim, `Config.hand_forward`) and
varies only its height —
the blade's authored distance stops mattering entirely, and past the
`hand_y_max` ceiling the blade overshoots along the aim line instead of landing
where it was put. Meanwhile the rendered arm roots at the shoulder the trunk
texture has MOVED (`SkaterArmRig._textured_shoulder`), which a lean and a
load-up carry ~0.16 m forward. Put together, the arm roots in FRONT of its own
hand: the shoulder→hand chord points down and back, a mostly-downward elbow pole
projects forward off such a chord, and the forearm folds behind the upper arm.

So a held pose authors the **hand** — where the player actually holds the stick
— and derives the blade one `solve_stick_length()` along the intended bearing.
Authoring both ends over-constrains a rigid stick, and `enforce_rigid_stick`
only shortens an over-long span; an under-long pair draws a visibly short stick.
`test_commit_grip_choke.gd` holds all of it, including the fold direction.

### The top hand is solved where the arm is

The tracked path's ROM (`TopHandIK`) is a disc about the shoulder with the hand
a fixed drop below it, and `SkaterIKCoordinator._solve_top_hand` solves it
where the drawn arm actually is. Five things decide "where", each found as a
hand the drawn arm could not reach or barely extended toward:

- **The shoulder is the trunk's** (`arm_shoulder`). The skeleton folds the
  trunk before it twists (`Scripts/actors/CLAUDE.md`, *One skeleton, one
  chain*) and `UpperBody` twists first, so a skating fold with a backhand twist
  carries the drawn shoulder ~5 cm off the frame's marker, and a hand solved
  off the marker stretched the arm to 1.03 of itself.
  `SkaterSpineRig.shoulder_in_frame` copies the rig's order from tick state
  alone, because the blade it places is gameplay: the hips are taken square to
  the facing (their yaw carries the render-rate gait); where it matters the
  twist is pinned at the spine's limit anyway.
- **The frame is level** (`_level_tilt`): `UpperBody`'s yaw without its pitch
  and roll. A shoulder flexes the arm forward as the trunk leans; solved in the
  leaned frame the disc tipped with the chest, and reaching ahead at a 36°
  skating lean the fully extended arm hung 82° below horizontal. Level, it
  reaches out at the upright angle (~46°) and the lean buys reach by carrying
  the shoulder forward and down. The hand heights hang off the trunk's shoulder
  before the faceoff address folds it (`_level_config`).
- **The cursor's target is projected by that same solve.** Projected at the
  upright blade height while the solve ran at the leaned one, the target sat
  inside the rim and the hand was drawn back to it: 0.24 m of a 0.39 m rim in
  every direction.
- **A carrier's chest folds over the stick** (`chest_fold`,
  `CarryPostureRules`), carrying both shoulders forward of the hips, and the
  top and bottom ones are solved from there (`arm_shoulder`, `_two_hand_reach`).
  An upright carrier's top hand hangs at his hip, the shaft runs from there,
  and the bottom hand reaches it only across his belly, so the two-hand reach
  holds the blade in close with the bottom elbow in the chest. The fold is the chest's, in its own frame after the twist, as
  the faceoff address's is: never the frame the blade hangs from (pitched, the
  carry's contact and strokes all move with it) and never through the spine's
  fold-then-twist (the bottom shoulder then swings with the twist, and the
  reach limit with it, tick to tick in a dangle). It is a pure function of the
  blade marker and the posture's own fold, which it tops up rather than adds
  to, so it needs no wire field: full while the puck is ahead and out, none
  round beside or behind him, none pulled in tight. A shot or the block,
  posing their own stick, take none. The hands are held and the body drawn
  under a deeper, eased fold, with a crouch under it standing
  (`ready_fold`, `GaitReadyLayer`; *Where the hands hold the stick*).
  `test_carry_posture_rules.gd`.
- **Round the forehand the hand comes across the body**
  (`top_hand_forward_m`, `TopHandIK.Config.hand_forward`). Held at its own
  shoulder, on the backhand side, the top hand of a stick swept round the
  forehand sits at the far hip once the two-hand stop draws the blade into
  CLOSE, and the bottom arm reaches the shaft only across the whole chest, at
  any skating fold. So CLOSE keeps the hand a floor out along the bearing to
  the blade: none from straight ahead round the backhand, where a top hand
  holds its stick at its side, all of it from ~55° round the forehand, and
  gone as the blade comes in tight, where the hand comes back to the hip. It
  follows the blade's bearing alone, so it is the same with the puck or
  without and a pickup or a lost puck moves nothing; it sits under the regime
  blend, so the FAR regime, the rim and the claim clamp are untouched. A shot,
  the block and the centre's address keep the floorless solve.
  `test_top_hand_ik.gd` holds it.

The reach lean measures the hand the same way, and the host's claim clamp
bounds the result (`TopHandIK.full_reach`, the trunk at its deepest fold).

**An empty stick reaches when it is meant to, and rests when it is not**
(`ReachPurposeRules`, `SkaterIKCoordinator.reach_purpose`). Two things mean it:
the puck is coming within reach (`purpose`), or the cursor is placed where the
stick can go (`intent`: within the rim of the build's reach, fading out by
`reach_intent_far_m` past it). A cursor far off is where the player is
looking, which it is most of the time, so there the blade rests where both
hands would hold it and the trunk keeps out of the reach lean, whatever the
bearing; nobody skates the length of the ice lunging at a far cursor. Inside
that, the whole range is the player's: the blade goes to a cursor placed
anywhere in it with no puck about.

**The same reading widens the swing behind on the top hand's side, and moves
the pivot with it** (`SkaterController.reach_behind_for`,
`rom_backhand_angle_empty_deg`). The top hand alone carries the stick back
past its own shoulder, 110° against the 90° a carrier has; the forehand side
gains nothing, the arm crosses the chest there, so the range is handed. The
hips pivot between the two skating lines where the blade stops
(`FacingRules.reach_edge`), so that edge goes out with it
(`SkaterPoseCoordinator._empty_stick_rules`): a cursor placed near, behind on
that side, reaches back without turning him, and a far one there still turns
him round at the old edge. Never widen the blade's range without the edge, or
the edge without the cursor's distance: at 177° flat, a backward skater who
flicks the cursor ahead on that side never turns. Skating backward the edge
does not go out at all, however near the cursor: behind him is where he is
going, so a cursor there turns him forward. A bot turns by a cursor
placed near its body, so its input opts out (`InputState.bot_cursor_turns`,
set by `AIController`) and its turning is unchanged.
`test_top_hand_reaches_its_rim.gd`, `test_facing_follows_travel.gd`.

**A carrier keeps both hands on the stick.** With the puck the blade stops where the bottom hand could no longer
hold the shaft (`TopHandIK.two_hand_reach`, from the bottom shoulder read the
way `arm_shoulder` reads the top one) and, on the backhand, at the angle past
which it lets go (`bh_release_angle_deg`, `_carry_backhand_stop`) — the puck
magnetises to the blade, so a one-handed carry was reach no defender could
answer. Both are tick state; the drawn bottom hand reads the render-rate trunk
and is what the limit is measured to keep on the shaft. They are laid on the
cursor's TARGET, not on the blade the speed cap draws, so a pickup at the rim
brings the stick in at the dangle's pace instead of in one tick.
`test_top_hand_reaches_its_rim.gd` holds all of it.

**A carried puck comes no closer than a floor** (`carry_reach_min_m`,
`CarryPostureRules.held_out`). Pulled in to his skates, the shaft stands up
beside him, the top hand rises into his armpit and the bottom arm reaches it
only through his belly — no arm can be drawn there — so that range is gone: the
cursor is held out to the floor along its bearing from the body's centre,
across the ice in the facing's frame (the chest's pitches with a skating lean,
and reads a cursor at his skates as one well out). Never lay the floor from the
shoulder, where `TopHandIK`'s own inner bound (`hand_y_max`) measures: the
bearing from a shoulder to a cursor near the body swings with every turn of it,
and the puck swings round with it. Skating, the floor moves out with the
chest's fold over the stride (`carry_reach_fold_m`, `carry_reach_floor`): the
fold brings the shoulder down to the hands, and held as close as standing the
top hand rises level with it, the elbow hangs below the fist and the shaft
leaves it past the little finger — a dagger, not a sword. Never answer that
with a lower hand ceiling on the carrier's target: a ceiling lands the target
past the cursor along the shoulder's aim, the shoulder twists toward the blade,
and the puck creeps on its own for seconds. An empty stick keeps the tight
range, down to the legs' footprint; reaching for a loose puck at its skates
it is the top hand's alone and nothing crosses the body. `test_carry_blade_rests_on_puck.gd` and `test_carry_posture_rules.gd`.

"Hold the shaft" means a glove's width below the top hand
(`SkaterIKCoordinator._glove_spacing`, the drawn fist's width), never on it.
The bottom arm only just reaches the top hand once the stick is held out, so
never let that floor go to zero: the grip slides up until one fist is drawn
inside the other, and the reach it buys a carrier (out to ~1.85 m) is reach
no two hands have. With it the stick comes in until both hands fit (a carry
reaches ~1.3 m ahead, ~0.95 m wide), and an empty stick past that lets the
bottom hand go. `test_gloves_never_stack.gd` measures the drawn fists.

Because the blade stops there, a skating carrier's hips pivot there too: its
`FacingRules` config (`carry_facing_rules`, also the bots' `AISkaterCaps` copy)
has the backhand stop as its backhand edge, so sweeping the puck round the
backhand turns the skater onto the other line with it on the forehand, about
113° off the new line and far inside its edge. A pivot under way commits
(`FacingRules.Config.pivot_commit_rad`): the hips' turn toward the cursor, past
where the line would hold them, eases the edge a few degrees, or a cursor held
on the stop flips the pivot on noise and the hips sit between the lines. Capped,
because a body still turning onto the line from a cursor squared beside it
reads the same way. `test_facing_follows_travel.gd` holds all of it.

On the forehand the stop is the two-hand reach, ~145° off facing on every
build, short of the 157° pivot edge. Hips held on the line through a sweep round
the forehand park the puck at the stop until the pivot whips it on (~840°/s of
hips): a release and a repush, two taps. So the carrier's hips yield: past
`carry_forehand_yield_deg` (110°) round the forehand,
`FacingRules.yield_on_forehand` turns where the body heads this tick on toward
the cursor until it is back there. It is laid on the turn, after the rule's
target and its drag (never on the target, which may lie the other way of the
facing), so it only ever turns the hips toward the puck, and the turn's wind-up
still bounds it. Yielding well inside the stop is what spreads the turn over
the sweep. The pose coordinator, `AICarryRollout._face`, the native rollout and
the duel harness all lay it on. `test_carry_hips_yield.gd` holds it.

**A pose the trunk texture cannot express does not belong in the gait.** The
texture is one pitch and one roll for the whole shell, so it is symmetric by
construction: any "drop a shoulder" written as roll raises the other shoulder by
exactly as much. The check-commit load-up is therefore split — the gait keeps the
lean and the crouch, and the per-side shoulder geometry lives in
`CheckStanceRules`, eased at PHYSICS rate on the skater
(`Skater._update_commit_stance`) because the loaded blade position reads it and
the blade goes on the wire. Anything else asymmetric belongs on that side of the
line too, not as a new trunk channel.

## The faceoff pose is two poses, and neither is a stride

`FACEOFF_PREP` is one phase but three different things happen in it, and the
bugs all came from treating it as one.

**The walk-in is skating.** While `begin_approach`'s glide is live the skater is
covering ground, so `is_faceoff_ready()` is false and the gait plays an ordinary
stride — a floored crouch and staggered feet laid over a running stride read as
a limp. The ready stance eases in as the glide hands back. It is not physical,
though: skater contact is off while movement is locked
(`Skater.contact_suspended_provider`, fed `is_movement_locked` at setup), so
a glide crossing the centre neither checks him into the drop nor shoves him off
the dot. The countdown waits for the last glide to land
(`PhaseCoordinator.last_prep_preroll`).

**Set at the dot is two stances, not one.** The players lined up behind the dot
hold a ready stance. The centre taking the draw holds an *address*: knees well
past the skating sit, a base splayed wide under him, feet split fore/aft, chest
folded down over the dot, hands apart on the shaft. `Skater.is_faceoff_center`
selects between the two, and it is *derived* on every peer from the C slot
rather than replicated — every machine already knows every player's slot, and a
cosmetic bit is not worth a wire byte.

The address is spread across the collaborators that own its parts, and the parts
are not independent:

- **The crouch, the splay and the foot split are gait channels**
  (`GaitFaceoffLayer`), floored over the speed-driven envelope. The
  splay costs each leg a cosine of vertical span, which the body pays as extra
  drop.
- **The chest fold rides the trunk TEXTURE**, not the torso lean — the lean
  rotates the `UpperBody` node the blade markers hang from, and the blade-first
  IK answers a pitched frame by standing the shaft on end. Bones are mesh only,
  so the chest reads folded while the stick keeps its address. The arm roots
  ride the texture too (`SkaterArmRig._textured_shoulder`), which is what lets
  the fold go deep without tearing the arms off the shoulders.
- **Both ankles flatten** (`SkaterLegRig.set_ankle_flatten`). A sit this deep
  folds the shin far enough back to stand the blades on their heels, and the
  splay puts them on their outside edges; the ankles give the whole chain back.
  A level boot then hangs its blade below the FOOT pivot rather than keeping its
  sole planted, so the crouch owes `GaitPose.FOOT_FWD`'s vertical share on top.
- **The hands are solved off the FOLDED shoulder**
  (`SkaterIKCoordinator.address_shoulder`), because that is where the arms are
  rooted. This is the one that bites: solved off the marker, the hands land a
  third of a metre behind the shoulder they hang from, and a two-bone IK can
  only answer that by putting the elbow in front of the wrist. The arm reads as
  bending backwards, and no amount of pole tuning fixes it.
- **The stick is choked** for the draw (`Skater.faceoff_choke_m`, sized off the
  build's own stick like the check commit's). The hand rides one stick-length up
  from a blade on the dot, so at full length a body folded this far has to hold
  it at shoulder height with the arm shut. A real centre grips well down the
  shaft, and the shaft keeps its length — `SkaterStickRig` gives back out of the
  butt whatever the grip takes.
- **The top hand's ceiling comes down** (`_address_hand_ceiling`). `TopHandIK`
  answers a puck inside the stick's reach by RAISING the hand and steepening the
  shaft; that is a carry in tight, not an address. The ceiling binds only
  through the countdown — the ease releases it at the drop, so the draw sweep
  itself is unaffected.
- **The bottom hand slides down the shaft** on the same ease
  (`_grip_fraction`) — the short lever a draw is won with.
- **The reach lean stands down** (`SkaterPoseCoordinator._address_share`). It
  measures the hand's reach off the shoulder MARKER, and the address carries the
  hands forward with the chest — so left alone it reads that carry as a reach
  and leans the torso a second time for it, deepening the fold past the authored
  one and handing the blade IK a pitched frame to solve the address in.
- **The dot is laid out from the ADDRESS, not from a standing body**
  (`faceoff_center_distance`): the fold's carry plus the shaft's span at the
  crouched hand height and the choked length. It runs at the whistle, before the
  pose exists, so every term is derived — the drop from
  `SkaterSkatingCoordinator.faceoff_address_drop`, with the live crouch netted
  out so a skater caught mid-stride doesn't get a different dot. The fraction is
  deliberately just PAST 1.0: at the shaft's natural projection the hand comes
  off the body toward the dot (`TopHandIK`'s FAR regime) and the arms open,
  while short of it the hand rides its ceiling and they fold shut.

**Nothing dispatches the state machine while movement is locked**, so no state
can clear itself there — `SHOT_BLOCKING` used to hold its planted legs and wide
block cylinder from the whistle to the drop, because its own exit lives in
`_state_shot_blocking`. The teleport at the head of every approach is where a
locked phase gets cleaned up (`_reset_to_skating_state`), and it has to publish
`skater.current_shot_state` itself for the same reason.

**Every path that poses the body publishes the lower body's yaw**
(`SkaterPoseCoordinator.apply_lower_body_yaw`). The two locked-phase paths
replace `apply_facing` wholesale, and one that skips this leaves the hips frozen
at the last yaw anyone wrote — which is how skaters spent whole countdowns still
turned down the line they skated in on.

**The gait stays on the render clock through the prep.** The locked-phase paths
pose the blade, the upper body and the hips' yaw on the tick and leave the legs,
the head and the off hand to the render hook (`_render_pose_update`), as live
play does. Run on the tick, the gait read the previous frame's animation-LOD
verdict (`Skater.on_camera`), so every skater but the local one stepped on
stale legs, and the bottom hand was placed on the post-tick shaft the stick is
not drawn at. The faceoff's frame drop is then written at render rate, as the
block's is in live play; the tick's reads of it (`_address_hand_ceiling`) take
the last frame's.

## Build once, fill scratch

A per-tick collaborator that produces a compound result should own ONE
long-lived scratch instance and fill it, rather than returning a fresh
`Dictionary` / `Array` / `RefCounted` per call. It is safe exactly when the
consumer reads the result and never stores the reference: a client's goalie
interpolation fills one `GoalieNetworkState` (`GoalieController._scratch_state`)
and poses him from it, so one instance serves every render of him.

Where two consumers can interleave, give each its own scratch instead of sharing
one — `RemoteController` keeps `_sample_bracket` separate from `_scratch_bracket`
so a reconcile-time sample cannot clobber the live render bracket. Document the
"consume before the next call" lifetime at the returning function, since that is
the one thing a caller can get wrong.

## Hot path

Everything here runs at the tick rate × actor count, and reconcile replay re-runs the
per-tick body once per replayed input. Cosmetic-only work belongs in `_process`,
not `_physics_process`. See CLAUDE.md → *Hot-path discipline*.
