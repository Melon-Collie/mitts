class_name AIBotMechanics

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")

# League-default execution constants a bot's body runs on: the evaluators price
# them and SkaterAgentStateMachine executes them, so they live below both. A leaf
# (GameRules, the physics tick and the movement rules only).

# CARRY blade aim distance (m forward in goal direction) — the cursor ring the
# carry dangle, the pre-aim targets, and the arc-step all live on. 1.3 m is ~75%
# of the league blade orbit (stick + blade = 1.7 m), INSIDE reach, so the blade
# holds AT the cursor with slack in every direction, and the model's assumed
# carried-puck position (self + this × forward) is where the blade can really
# hold it.
#
# Anything denominated in metres ON THIS RING is really an angle: the state
# machine's stickhandle offset must be rescaled with it
# (aim errors are stored in radians on BotSkillProfile so they don't move).
const CARRY_BLADE_AIM_FORWARD_M: float = 1.3
# How far off his body a bot's blade is held when it is aimed at something off
# the puck: the facing cursor sits on the aim ring, and the blade follows it
# there. A stick play that needs the blade somewhere (the pressurer's stand, a
# lift, a tie) works inside this, whatever the arm could reach.
const STICK_HELD_M: float = CARRY_BLADE_AIM_FORWARD_M

# Blade-reach radius. Inside it the stick can reach the puck where it is, so the
# blade aims at its CURRENT position rather than the lead intercept (which rides
# the blade past a puck at our feet); steering still uses the lead. Stick + blade
# + a feel buffer so the snap kicks in just before the blade arrives.
#
# BLADE_REACH_M is the league default, for consumers that don't know whose reach
# to use (the PRESSURE role's gap geometry). A bot's own reach is the state
# machine's `_blade_reach`, scaled to its build in apply_capabilities.
const BLADE_REACH_BUFFER_M: float = 0.2
const BLADE_REACH_M: float = (
		GameRules.DEFAULT_STICK_LENGTH_M
		+ GameRules.DEFAULT_BLADE_LENGTH_M
		+ BLADE_REACH_BUFFER_M)

# A receiver parks his blade for a feed his blade span out from the body less
# this inset (the side stand), so the arm is not at its ROM clamp.
const RECEIVE_BODY_INSET_M: float = 0.2


# How far out from his body a receiver with `blade_span` (stick + blade) takes a
# feed: where the puck first comes onto his stick (SkaterAgentReception's gate).
static func reception_gate_reach(blade_span: float) -> float:
	return maxf(blade_span - RECEIVE_BODY_INSET_M, 0.4)

# The agent's SHOOT_PRESSED and charged PASS_PRESSED hold shoot_held for this many
# ticks while the blade sweeps from wind_up_start to aim_target, then release.
# Power rides input.bot_wrister_power_t, so the sweep is cosmetic, but the
# DURATION is the real commit→release delay: BOT_WRISTER_LOOKAHEAD_S is derived
# from it so the scorer's goalie prediction stays honest.
#
# ~125 ms: the keeper's reaction (~0.13 s leg / 0.18 s arm) has barely fired, so a
# set, squared goalie still covers a straight-on range shot while lateral lag and
# point-blank arm-deploy gaps stay open.
# The controller's snap (ReleaseSnap) is the end of it, so the hold is the rest.
const BOT_WRISTER_SNAP_TICKS: int = int(GameRules.WRISTER_SNAP_S * _PhysicsConstants.PHYSICS_TICK + 0.5)
const BOT_WRISTER_CHARGE_TICKS: int = maxi(
		_PhysicsConstants.PHYSICS_TICK / 8 - BOT_WRISTER_SNAP_TICKS, 1)

# Lookahead for scoring a wrister at COMMIT time — from the carrier picking SHOOT
# to the puck leaving the blade: the pre-aim's residual convergence (short, since
# the carry cursor rests the puck in the release's hold during CARRY,
# SkaterAgentCarryCursor), the charge, and the snap the puck rides out on.
# Projects both the shooter's release position and the goalie / opponents.
const BOT_PRE_AIM_BUFFER_S: float = 0.01
const BOT_WRISTER_LOOKAHEAD_S: float = (
		float(BOT_WRISTER_CHARGE_TICKS + BOT_WRISTER_SNAP_TICKS) / _PhysicsConstants.PHYSICS_TICK
		+ BOT_PRE_AIM_BUFFER_S)


# A shot's lookahead for a shooter whose hands hold the charged release on by a
# whole number of ticks drawn evenly from none to `timing_error_s` (the tier's
# shot_timing_error_s, SkaterAgentStateMachine._sample_release_hold_ticks): the
# wrister's, plus that hold's mean. Where the shot is priced from is where it
# leaves on average — at breakaway pace an unpriced 0.12 s hold is a metre
# further in. Shots only: a pass is never held on.
static func shot_lookahead_s(timing_error_s: float) -> float:
	var max_ticks: int = int(round(timing_error_s * _PhysicsConstants.PHYSICS_TICK))
	return BOT_WRISTER_LOOKAHEAD_S + 0.5 * float(max_ticks) / _PhysicsConstants.PHYSICS_TICK


# Where in that hold a shot is priced: the midpoints of SHOT_HOLD_SAMPLES equal
# slices of it, whose mean is shot_lookahead_s. In tight the odds fall off a
# cliff within a metre (the keeper down at 1.5 m, open at 2.5 m), and a hold
# carries a breakaway further than that, so a shot is worth its odds over where
# the hands can let it go, not at the mean's spot alone. One sample for hands
# with no hold.
const SHOT_HOLD_SAMPLES: int = 3


static func shot_hold_samples(timing_error_s: float) -> int:
	return 1 if int(round(timing_error_s * _PhysicsConstants.PHYSICS_TICK)) == 0 \
			else SHOT_HOLD_SAMPLES


static func shot_hold_sample_s(timing_error_s: float, j: int, samples: int) -> float:
	var max_ticks: int = int(round(timing_error_s * _PhysicsConstants.PHYSICS_TICK))
	return BOT_WRISTER_LOOKAHEAD_S \
			+ (float(j) + 0.5) / float(samples) * float(max_ticks) / _PhysicsConstants.PHYSICS_TICK

# Base puck-protect reach: how far a carrier holds the puck off his body while
# handling. The blade lever scales it (a longer reach protects it further out /
# threads a tighter seam) — callers pass the scaled value; this is the league
# default.
const EVADE_CARRY_HANDLE_M: float = 0.9

# The league wrister's release speed (m/s; Puck.release consumes `direction ×
# power` as linear velocity) — the shot speed a read assumes for a shooter whose
# build it doesn't know.
const WRISTER_SHOT_SPEED_M_S: float = GameRules.DEFAULT_WRISTER_POWER_MAX_M_S


# How far inside the boards the carry mouse target is clamped
# (GameRules.clamp_to_rink_inner). The blade IK chases the mouse, and a target at
# the kickplate slams the stick into the wall and knocks the carried puck loose;
# one blade length keeps the whole blade off the wall while still working the
# puck tight along the boards.
const CARRY_BLADE_WALL_MARGIN_M: float = GameRules.DEFAULT_BLADE_LENGTH_M

# How far off the play line the protect aim may swing the body. Facing chases
# the carry cursor, so aiming straight at a seam on the far hip spins the carrier
# out of the play; capped at side-on, the body turns just enough to interpose and
# the blade's ~157° reach cone extends to the seam from there. Feel tunable.
const CARRY_PROTECT_MAX_TURN_DEG: float = 90.0

# The stick a bot's input skates. A bot's brake means stop, while its stick still
# names where it is steering; slow, under the brake, that stick would make the
# stop a shuffle (SkaterMovementRules.is_shuffle), which a bot decides on only
# with `shuffle` (a wound-up one-timer stepping onto the feed's line).
static func braked_stick(stick: Vector2, brake: bool, velocity: Vector3,
		shuffle: bool = false) -> Vector2:
	if shuffle:
		return stick
	if brake and Vector2(velocity.x, velocity.z).length() <= SkaterMovementRules.SHUFFLE_MAX_SPEED:
		return Vector2.ZERO
	return stick


# Where `s` has his blade on the ice. A state that publishes none is read with
# the stick held out in front of him, not at the origin.
static func blade_on_ice(s: SkaterNetworkState) -> Vector3:
	if s.blade_contact_world != Vector3.ZERO:
		return Vector3(s.blade_contact_world.x, 0.0, s.blade_contact_world.z)
	return Vector3(s.position.x + s.facing.x * STICK_HELD_M, 0.0,
			s.position.z + s.facing.y * STICK_HELD_M)
