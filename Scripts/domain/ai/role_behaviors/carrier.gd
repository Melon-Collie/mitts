class_name AIRoleCarrier
extends RefCounted

const _PhysicsConstants: GDScript = preload("res://Scripts/game/constants.gd")

# CARRIER role behavior: the puck-carrying utility AI. Scores SHOOT (wrister),
# PASS (AICarrierPassSearch), the dump-in (AICarrierDumpSearch) and CARRY
# (AICarrierCarrySearch) on one scale every
# PICK_ACTION_PERIOD_TICKS ticks. The searches all read this carrier's
# AICarrierField; this file owns the compete — the shot sweep, the
# protect / evade reads, the bars, the argmax and its commitment.
# Hysteresis on the current fire intent stops flicker during pre-aim; CARRY gets
# none, because stand-still's shot branch IS the shoot-now score and fire must
# win that tie.
#
# Stateful: SkaterAgentStateMachine owns one instance per agent, calls
# decide(ctx) every CARRY-state tick, then reads the public fields below
# (intended_action and the per-intent targets) and maps intended_action onto
# its own State enum.

# ── Intent enum ──────────────────────────────────────────────────────────────
# Plain ints, not the state machine's State values (its match on
# intended_action maps them), so this file unit-tests without it.
const INTENT_CARRY: int = 0
const INTENT_SHOOT: int = 1
const INTENT_PASS: int = 3
# A release to a location rather than a receiver — the rim PASS, or the dump-in.
# The state machine maps it onto a PASS_PRESSED release aimed at `dump_target`.
const INTENT_DUMP: int = 5
# How far down the rim's bearing its aim point is placed. The charged release
# converges its blade's side offset onto this point, so a far point keeps the
# puck parallel to the searched bearing.
const RIM_AIM_STANDOFF_M: float = 20.0

# ── Giveaway floors: least value worth releasing the puck for ────────────────
# In the seam's xG currency; see Scripts/domain/ai/CLAUDE.md → "One currency
# across the carrier's compete".
#
# A SHOT hands the puck over unless it goes in, so it must out-value the
# possession. A clear-lane shot straight on reaches 0.05 at about 14 m: nothing
# from beyond the top of the circles unless a displaced keeper lifts it (the
# seam does not model screens).
const SHOT_MIN_VALUE: float = 0.05
# A carrier this fast across the net is cutting across the keeper: half the
# slowest deke the shot field measures (a metre over 0.4 s).
const CUT_ACROSS_M_S: float = 1.25
# A PASS that connects keeps possession, and its odds of not connecting are
# already priced by the lane term, so it is held only to rejecting a release
# into nothing — a numerical residual on a dead lane — by a carrier with the
# puck worth keeping. One who would lose it where he stands has that loss off
# the bar (_pick_commit_phase).
const PASS_MIN_VALUE: float = 0.02

# ── Settle doubt ─────────────────────────────────────────────────────────────
# The fraction by which a fresh carrier raises every ACTIVE option's giveaway
# bar (ctx.settle_penalty_frac = 0.5 doubles it), decaying as exp(-t/τ) over the
# possession. See Scripts/domain/ai/CLAUDE.md → "Hesitation is a raised bar".
# The decay never reaches exactly zero: harmless against an absolute bar, but it
# would not be inside the fire-vs-carry compete, where stand-still ties fire
# exactly and any residual penalty would suppress firing forever.
func _settle_penalty(ctx: RoleContext) -> float:
	if ctx.settle_penalty_frac <= 0.0:
		return 0.0
	return ctx.settle_penalty_frac * exp(
			-_settle_elapsed_s / maxf(ctx.settle_penalty_tau_s, 0.001))


# The play this shooter's keeper last saw (AIShotOdds.History), each until he
# has had time to set on the shooter again (AIGoalieModel.goalie_reset_s): come
# out from behind the net, he is sealed on the post the carrier came round; a
# pass just taken leaves him set on the passer, across the royal road or on the
# shooter's side of it; otherwise, and held longer, he has tracked the carry,
# straight in unless the carrier has cut across him since.
func _shot_history() -> int:
	var reset_s: float = AIGoalieModel.goalie_reset_s()
	if _since_behind_s < reset_s:
		return AIShotOdds.History.WRAPPED
	if _settle_elapsed_s >= reset_s or not _fed_from.is_finite():
		return AIShotOdds.History.CARRIED if _since_cut_s < reset_s else AIShotOdds.History.STRAIGHT
	return AIShotOdds.History.FED_ACROSS if AIShotOdds.crosses_royal_road(_fed_from.x, _self_x) \
			else AIShotOdds.History.FED_SAME


# Move `value` away from being chosen by `penalty` of its own magnitude: a
# positive score shrinks toward zero, a negative one deepens. Higher is better
# everywhere this is read, so the one form handicaps both signs.
static func _settle_handicap(value: float, penalty: float) -> float:
	return value - penalty * absf(value)



# What the shot now competes at under a planned release (`due`: _plan_release).
# A carry worth its best shot on the way is a plan to release there: the shot
# goes when the carrier reaches it, at the carry's worth, and not before unless
# the shot now beats the carry by `keep_margin`. The plan says when, never
# whether: a shot the read from here puts under the giveaway bar stays under it.
static func planned_shot_score(due: int, shoot_score: float, carry_score: float,
		keep_margin: float, settle_penalty: float, shot_bar: float = SHOT_MIN_VALUE) -> float:
	if due > 0 and _settle_handicap(shoot_score, settle_penalty) > shot_bar:
		return maxf(shoot_score, carry_score)
	if due == 0 and shoot_score <= carry_score * keep_margin:
		return -INF
	return shoot_score

const SHOT_MIN_FORWARD_OF_LINE_M: float = AICarrierField.SHOT_MIN_FORWARD_OF_LINE_M


# ── Where the shot is held (shoot-now eval) ──────────────────────────────────
# The share of pace the winning hold's load gives the committed shot.
var _shot_sample_share: float = 1.0
# True when the winning shoot read is the rip for a net-front teammate to tip
# (_tip_read): the commit fires it flat at full pace at the net's middle, the
# line his reactive tip steps onto.
var _shot_sample_is_tip: bool = false
# The puck's spot off the body (world XZ) the last shoot-now sweep's winner
# fires from. Fresh every eval, so the state machine's fire-tracking carry
# holds the puck there while a shot look is live; ZERO until a sweep scores.
var shoot_now_hold: Vector3 = Vector3.ZERO
# Whether that spot is the puck where it sits (AIShotHolds.sits) rather than a
# hold to carry it to.
var shoot_now_sits: bool = false
# The same for the best pass this eval (AICarrierPassSearch.best_hold_offset;
# ZERO: none), and the odds the puck is kept through the pull there and the
# charge, so the carry can rest the puck there while a pass is near the lead.
var pass_now_hold: Vector3 = Vector3.ZERO
var pass_now_keep: float = 1.0
# The odds the puck is kept carried as it is (the evadability read the hold's
# keep-probability uses), for comparing a rest in the pass's hold against.
var carry_keep: float = 1.0
# The commit phase's best value of any option (shot, pass, dump, carry, the
# hold for a developing feed), and whether that hold is what is keeping the
# puck.
var lead_score: float = 0.0
var holding_for_feed: bool = false
# ── Smart-ping obedience ─────────────────────────────────────────────────────
# EV multipliers a live human ping applies inside the normal compete — a
# tactical ORDER, not an evaluation curve. A bias rather than a force: the
# giveaway floors still veto a hopeless order (a zero shot stays zero, a dead
# lane stays dead), but any reasonable read wins, so the bot visibly obeys.
const PING_SHOOT_EV_MULT: float = 3.0
# ── Scoring constants ────────────────────────────────────────────────────────
# Re-evaluation cadence. CARRY runs every physics tick, but the compete is far
# too costly to run that often; ~30 Hz is plenty — pre-aim convergence gates the
# actual transition, and humans react in 250 ms+.
const PICK_ACTION_PERIOD_TICKS: int = _PhysicsConstants.PHYSICS_TICK / 30   # ~30 Hz re-eval
# Open-ice LOD (see _arm_pick_cooldown): with no opponent inside this radius and
# the committed answer CARRY, the compete re-arms at PERIOD × MULT (~10 Hz). The
# radius is a closing-speed margin: two skaters closing head-on cover ~18 m/s,
# so a threat first appearing here is ~0.36 s from a stick on the puck —
# several extended periods away.
const OPEN_ICE_LOD_RADIUS_M: float = 8.0
const OPEN_ICE_LOD_PERIOD_MULT: int = 3



# ── Puck-protect directionality (see _fill_protect_opponents) ────────────────
# A defender projected (at the evasion horizon) more than this far behind the
# carrier along the netward line is already screened by the carrier's body and
# drops out of the protect read, so the carrier squares to the net the instant it
# beats its man instead of shielding a trailing checker. Body-scale slack: a
# defender even with or beside the carrier still earns the shield.
const PROTECT_SCREEN_BEHIND_M: float = 0.75


# ── Persistent decision state ────────────────────────────────────────────────
# What the carrier currently wants to do. CARRY = no fire intent;
# fire intents persist across cooldown ticks so pre-aim keeps
# driving toward the chosen action.
var intended_action: int = INTENT_CARRY

# Seconds we've been HOLDING the puck for a developing feed (see
# _pick_commit_phase). Feeds the delay discount so a wait that never pays off
# self-extinguishes, with no fixed timeout.
var _hold_elapsed_s: float = 0.0

# Seconds since this possession began — the clock the settle doubt decays on
# (see _settle_penalty). Armed to 0 on the first decide() after reset(), which
# marks a possession loss (or spawn). clear_intent() does NOT re-arm it: a
# press-state bail back to CARRY is the same possession.
var _settle_arm_pending: bool = true
var _settle_elapsed_s: float = 0.0
# Seconds since he was last behind the goal line he attacks, this possession
# (INF: not yet): a shot out of a wrap (_shot_history).
var _since_behind_s: float = INF
# Seconds since he was last cutting across the net at CUT_ACROSS_M_S, this
# possession (INF: not yet): a deke the keeper is still answering (_shot_history).
var _since_cut_s: float = INF
# Where the pass he took this possession left from (RoleContext.fed_from; INF:
# none), and where he is (_shot_history).
var _fed_from: Vector3 = Vector3.INF
var _self_x: float = 0.0

# Set when intent commits to PASS (or to a rim, released as a DUMP). Consumed by
# the state machine entering PASS_PRESSED. -1 = no current pass target.
var pass_target_peer_id: int = -1

# LAUNCH speed for the chosen PASS (AIPuckLane.pass_launch_speed): set so
# the puck arrives on the teammate's tape at the magnet pace, friction-compensated
# by distance. The state machine maps this to the wrister charge fraction it winds
# up to, and leads the pass at this speed.
var pass_target_speed: float = AIPuckLane.PASS_SPEED_M_S

# Set alongside pass_target_peer_id when the chosen PASS is the LOW-loft saucer
# variant (see AICarrierPassSearch). The state machine reads it entering
# PASS_PRESSED to set the release loft; pass_target_speed carries the saucer's
# (possibly reduced) launch pace.
var pass_should_saucer: bool = false

# Set when intent commits to SHOOT: the loft rung (ShotMechanics.ELEVATION_*) of
# the shot the field picked (AIShotOdds.pick_shot_now).
# Read by the state machine's press-state handlers to drive the release loft.
var shot_loft_level: int = ShotMechanics.ELEVATION_FLAT

# Set alongside shot_loft_level: the world aim POINT of that same shot (on the
# net plane). INF until a SHOOT commit picks one.
var shot_aim_point: Vector3 = Vector3.INF

# Set alongside shot_loft_level: the release power fraction (0..1 over this
# bot's wrister band). Always full power — the contact-point solve adapts the
# launch angle, not the pace, and the load caps what full power carries.
var shot_power_t: float = 1.0

# Set alongside shot_loft_level: where the puck sits off the body (world XZ) at
# the press of the winning hold, and the share of pace the load gives it there.
# The state machine carries the puck to it and presses once the load is there.
var shot_hold_offset: Vector3 = Vector3.ZERO
var shot_hold_share: float = 1.0
# Whether that hold is the puck where it sat as the shot was priced
# (shoot_now_sits): there is nowhere to carry it, the press fires from there.
var shot_hold_sits: bool = false
# Where the body presses a committed shot: the planned release (_plan_release),
# committed before the carrier gets there so the press waits for the spot rather
# than for the next re-plan, which at a lower tier's cadence comes a couple of
# metres on. INF: press as soon as the load is ready.
var shot_press_point: Vector3 = Vector3.INF
# The pull to shoot_now_hold (AIShotHolds.pull_s).
var _shoot_now_pull_s: float = 0.0
# The same for a committed pass, rim or dump-in: where the press holds it (a
# pocket, or where the puck sits when it already carries the pace) and the
# share it waits for there (0: no hold, aim the ring).
var pass_hold_offset: Vector3 = Vector3.ZERO
var pass_hold_share: float = 0.0

# Cached carry destination from the most recent re-eval. Read by the
# state machine to drive steering during CARRY.
var last_carry_anchor: Vector3 = Vector3.ZERO
# The rolled near move that carry is (AICarryRollout.Move; -1 when the carry is
# steered to last_carry_anchor instead): the stick and the brake to hold until
# the next re-eval.
var carry_move: int = -1
var carry_stick: Vector2 = Vector2.ZERO
var carry_brake: bool = false

# Set when intent commits to DUMP: the world spot to fire the rim PASS
# (AIRimPass) at. A rim is chosen as a pass and released as a dump, because its
# aim is a bearing into the boards rather than the receiver. Read by the state
# machine's dump release.
var dump_target: Vector3 = Vector3.INF
# Launch pace (m/s) the rim fires at: its searched pace.
var dump_launch_speed: float = AIPuckLane.PASS_SPEED_M_S
# Whether the dump is chipped over the sticks: every dump-in is, a rim never.
var dump_lofted: bool = false

# ── Puck-protect mirror (read by the state machine's carry blade aim) ────────
# Where in the blade's handling envelope the puck is safest right now, as an
# OFFSET from the body (the state machine re-applies it to the live body
# position each tick), and the shield WEIGHT — how far the blade should swing
# from the presented-forward carry toward that seam (0 = keep the forward carry;
# 1 = pull the puck fully to the seam). The weight is the safety the shield
# buys: the seam's clearance less the forward spot's, so it is nonzero only when
# the forward puck is covered AND a safer seam exists. Zeroed while
# ctx.protects_the_puck is false and on possession loss. A carry move won on its
# shielded keep odds sets both to that hold, whole. Refreshed every re-eval;
# staleness between re-evals is absorbed by the body-relative offset and the
# mouse motion smoothing.
var protect_offset: Vector3 = Vector3.ZERO
var protect_gain: float = 0.0
# Metres of room the PRESENTED-FORWARD puck has from every un-beaten defender's
# momentum-projected stick over the evasion horizon — negative when somebody can
# get a blade on it. Published because it is also the state machine's
# square-to-net facing read (is there still a man to beat?), so unlike the
# shield it is NOT gated on ctx.protects_the_puck: facing is a posture every
# tier holds. EVADE_SAFE_MARGIN_M (what reach_clearance reports against nobody)
# until first computed, so a fresh carrier squares up.
var forward_puck_clearance: float = AICarrySpace.EVADE_SAFE_MARGIN_M

# ── Throttle ─────────────────────────────────────────────────────────────────
var _pick_action_cooldown: int = 0
# Physics ticks elapsed since the last re-eval (accumulated per decide() call by
# ctx.dispatch_period_ticks), so the hold clock advances in real time at every
# dispatch cadence. Reset when a commit runs.
var _ticks_since_pick: int = 0

# ── Compete time-slice ───────────────────────────────────────────────────────
# The full re-eval is the host's worst per-tick AI spike, so steady-state
# re-evals split across two consecutive dispatches: the FIRE phase
# (_pick_fire_phase) at cooldown expiry, the COMMIT phase (_pick_commit_phase)
# on the NEXT dispatch against a fresh snapshot. The cost is staleness, not
# cadence: at commit the fire scores are one dispatch old — well inside the
# ~135 ms windup the fired-puck lanes are already priced across — and the
# post-commit cooldown is shortened by the dispatch the commit consumed.
# Single-call full evals still run for:
#   - the first eval of a possession (reset()) and the first after a
#     press-state bail (clear_intent()): no plan exists yet, and that contested
#     moment is where a dispatch of commit latency would show;
#   - tiers whose dispatch span already covers the eval period (slicing
#     would halve their decision cadence).
var _commit_phase_pending: bool = false
var _full_eval_pending: bool = true
# Which plan the carry's stick is on (the rolled move or the drive-in floor),
# NONE until the possession's first eval.
enum CarryPlan { NONE, ROLLED, DRIVE_IN }
var _carry_plan: CarryPlan = CarryPlan.NONE
# The release point the rolled carry plans to shoot from, and its worth when it
# was planned: kept until a re-plan finds one better by the hysteresis margin or
# the carrier is past it (_plan_release). INF while no shot is planned.
var _planned_release: Vector3 = Vector3.INF
var _planned_release_value: float = 0.0
# Speed squared under which _plan_release's clock to the point has no heading to
# read ((m/s)^2).
const _PLAN_CLOCK_MIN_SPEED_SQ: float = 0.0001
# Where the drive-in floor lets its shot go and what it is worth
# (AICarrierField.drive_in_release), as of the last commit phase.
var _drive_release: Vector3 = Vector3.INF
var _drive_release_value: float = 0.0
# Fire-phase products consumed by the commit phase (instance fields so a
# sliced eval hands them across the dispatch boundary):
var _phase_current_safety: float = 0.0
var _phase_shoot_score: float = -1.0
var _phase_best_pass_peer: int = -1
var _phase_best_pass_score: float = -1.0
var _phase_best_pass_saucer: bool = false
var _phase_best_pass_frac: float = 1.0
# The winning pass's rim launch bearing, ZERO when it is a straight feed.
var _phase_best_pass_rim_dir: Vector3 = Vector3.ZERO
# The winning pass's rim pace, carried to the release with its bearing.
var _phase_best_pass_rim_pace: float = 0.0
# The best dump-in's value (−INF: none), bearing and pace.
var _phase_dump_score: float = -INF
var _phase_dump_dir: Vector3 = Vector3.ZERO
var _phase_dump_pace: float = 0.0
# A man down without the numbers, or told to by a ping: the clear (AICarrierDumpSearch.search_clear),
# ZERO when none gets out, and whether a stick is on us.
var _phase_killing: bool = false
var _phase_clear_dir: Vector3 = Vector3.ZERO
var _phase_clear_pace: float = 0.0
var _phase_pressured: bool = false
# A pull within this of the keeper's leg read is one he reads. The pull's time
# is a float quotient, and one equal to the read would land either side of it.
const _READ_SLACK_S: float = 0.0001

# The field's shot from this eval's base release (_pick_fire_phase): the holds
# are solved toward its aim, and a committed SHOOT fires it.
var _shot_pick := AIShotOdds.Pick.new()

# What the carrier sees this phase (AICarrierField), refilled at each phase's
# head, and the searches that read it.
var _field := AICarrierField.new()
var _pass := AICarrierPassSearch.new(_field)
var _carry := AICarrierCarrySearch.new(_field)
var _dump := AICarrierDumpSearch.new(_field)
# The committed INTENT_DUMP is the dump-in, not a rim (the hysteresis's incumbent).
var _dumping_in: bool = false

# Directional-filtered opponents for the puck-protect read: the full opponent
# set minus defenders the carrier's body already screens (see
# PROTECT_SCREEN_BEHIND_M). Kept separate from _field.opponents so the shot /
# pass / carry lanes still see every defender. Index-matched triple, refilled
# every re-eval by _fill_protect_opponents.
var _scratch_protect_opponents: Array[Vector3] = []
var _scratch_protect_vels: Array[Vector3] = []
var _scratch_protect_caps: Array[AISkaterCaps] = []
# Reused decision object returned by decide(), so the per-dispatch call doesn't
# allocate a RefCounted.
var _decision: RoleDecision = RoleDecision.new()

# ── Debug readout ────────────────────────────────────────────────────────────
# Populated every re-eval; the state machine forwards these to its own debug_*
# fields for the floating label.
var debug_shoot_score: float = 0.0
var debug_pass_score: float = 0.0
var debug_pass_peer_id: int = 0
var debug_carry_score: float = 0.0
var debug_carry_pos: Vector3 = Vector3.ZERO


# ── Public API ───────────────────────────────────────────────────────────────

# Top-level entry, called once per AI dispatch and re-evaluating at most once per
# PICK_ACTION_PERIOD_TICKS. Updates the public fields the state machine reads.
# The return is the reused `_decision` with only target_position
# (= last_carry_anchor) filled; the state machine's live path discards it.
func decide(ctx: RoleContext) -> RoleDecision:
	# Each call spans this many physics ticks; draining the cooldown by the real
	# span keeps the re-eval cadence in wall time at every difficulty tier.
	var step_ticks: int = maxi(1, ctx.dispatch_period_ticks)
	var step_s: float = float(step_ticks) / float(_PhysicsConstants.PHYSICS_TICK)
	if _settle_arm_pending:
		_settle_arm_pending = false
		_settle_elapsed_s = 0.0
	else:
		_settle_elapsed_s += step_s
	_since_behind_s += step_s
	if (ctx.self_pos.z - ctx.attacking_goal_pos.z) * signf(ctx.attacking_goal_pos.z) > 0.0:
		_since_behind_s = 0.0
	_since_cut_s += step_s
	if absf(ctx.self_velocity.x) >= CUT_ACROSS_M_S:
		_since_cut_s = 0.0
	_fed_from = ctx.fed_from
	_self_x = ctx.self_pos.x - ctx.attacking_goal_pos.x
	_ticks_since_pick += step_ticks
	if _commit_phase_pending:
		# Second dispatch of a sliced re-eval (see _commit_phase_pending). The
		# cooldown is shortened by the dispatch this phase consumed, so commits
		# land at the single-call cadence.
		_commit_phase_pending = false
		_pick_commit_phase(ctx, true)
		_arm_pick_cooldown(ctx, maxi(PICK_ACTION_PERIOD_TICKS - step_ticks, 0))
		_ticks_since_pick = 0
	elif _pick_action_cooldown <= 0:
		if _full_eval_pending or step_ticks >= PICK_ACTION_PERIOD_TICKS:
			# reads _ticks_since_pick for the hold-clock advance
			_full_eval_pending = false
			_pick_action(ctx)
			_arm_pick_cooldown(ctx, PICK_ACTION_PERIOD_TICKS)
			_ticks_since_pick = 0
		else:
			_pick_fire_phase(ctx)
			_commit_phase_pending = true
	else:
		_pick_action_cooldown -= step_ticks

	_decision.target_position = last_carry_anchor
	return _decision


# Keeps the planned release (_planned_release) against this re-plan's and says
# whether it is due: 1 when the carrier reaches it before the next re-plan, the
# last re-eval's period on, could have the puck pulled to its hold
# (_shoot_now_pull_s; the press then waits for the point: shot_press_point), 0
# when it is still further on, -1 when nothing is planned. Never re-pick it
# afresh each re-plan: on a grid that moves with the carrier the best read sits
# a step ahead every time, and the release is carried past the keeper's window.
func _plan_release(ctx: RoleContext) -> int:
	var vel := Vector3(ctx.self_velocity.x, 0.0, ctx.self_velocity.z)
	var speed: float = vel.length()
	if _planned_release.is_finite() and (_planned_release - ctx.self_pos).dot(vel) <= 0.0:
		_planned_release = Vector3.INF
	var fresh: Vector3 = _carry.plan_release_pos
	var fresh_value: float = _carry.plan_release_value
	if _carry_plan == CarryPlan.DRIVE_IN:
		# A drive he has not started has no release planned: the clock below is
		# his velocity's, and reads a standing carrier as already at the point.
		fresh = _drive_release if speed * speed > _PLAN_CLOCK_MIN_SPEED_SQ \
				else Vector3.INF
		fresh_value = _drive_release_value
	if not fresh.is_finite():
		_planned_release = Vector3.INF
		return -1
	if not _planned_release.is_finite() or fresh_value \
			> _planned_release_value * (1.0 + AIActionScoring.ACTION_HYSTERESIS_MARGIN_FRAC):
		_planned_release = fresh
		_planned_release_value = fresh_value
	var to_point: float = maxf((_planned_release - ctx.self_pos).dot(vel), 0.0) \
			/ maxf(speed * speed, _PLAN_CLOCK_MIN_SPEED_SQ)
	# The longest a steady re-eval takes: the open-ice period, rounded up to whole
	# dispatches either side. Longer is the possession's first.
	var longest: int = PICK_ACTION_PERIOD_TICKS * OPEN_ICE_LOD_PERIOD_MULT \
			+ 2 * ctx.dispatch_period_ticks
	var period_ticks: int = _ticks_since_pick \
			if _ticks_since_pick > 0 and _ticks_since_pick <= longest \
			else PICK_ACTION_PERIOD_TICKS
	var period_s: float = float(maxi(period_ticks, ctx.dispatch_period_ticks)) \
			/ float(_PhysicsConstants.PHYSICS_TICK)
	return 1 if to_point <= period_s + _shoot_now_pull_s else 0


# Post-commit cooldown from `base_ticks` (the eval period, less any dispatch a
# sliced eval's commit phase already consumed), extended by the open-ice LOD
# (see OPEN_ICE_LOD_RADIUS_M) when the argmax answered CARRY with nobody near.
# Fire/pass intents keep the full cadence — their follow-through is
# timing-critical.
func _arm_pick_cooldown(ctx: RoleContext, base_ticks: int) -> void:
	_pick_action_cooldown = base_ticks
	if intended_action != INTENT_CARRY:
		return
	var lod_sq: float = OPEN_ICE_LOD_RADIUS_M * OPEN_ICE_LOD_RADIUS_M
	for opp: Vector3 in _field.opponents:
		if opp.distance_squared_to(ctx.self_pos) < lod_sq:
			return
	_pick_action_cooldown = base_ticks \
			+ PICK_ACTION_PERIOD_TICKS * (OPEN_ICE_LOD_PERIOD_MULT - 1)


# Clear all carrier state. Called by the state machine when leaving
# CARRY for OFF_PUCK / CHASE_PUCK (puck lost). Forces a fresh re-eval
# next time the bot enters CARRY.
func reset() -> void:
	intended_action = INTENT_CARRY
	pass_target_peer_id = -1
	pass_target_speed = AIPuckLane.PASS_SPEED_M_S
	pass_should_saucer = false
	shot_loft_level = ShotMechanics.ELEVATION_FLAT
	shot_aim_point = Vector3.INF
	shot_power_t = 1.0
	shot_hold_offset = Vector3.ZERO
	shot_hold_share = 1.0
	shot_hold_sits = false
	shot_press_point = Vector3.INF
	shoot_now_hold = Vector3.ZERO
	shoot_now_sits = false
	_shoot_now_pull_s = 0.0
	pass_now_hold = Vector3.ZERO
	pass_now_keep = 1.0
	carry_keep = 1.0
	lead_score = 0.0
	holding_for_feed = false
	pass_hold_offset = Vector3.ZERO
	pass_hold_share = 0.0
	last_carry_anchor = Vector3.ZERO
	carry_move = -1
	_carry_plan = CarryPlan.NONE
	_planned_release = Vector3.INF
	dump_target = Vector3.INF
	dump_launch_speed = AIPuckLane.PASS_SPEED_M_S
	dump_lofted = false
	_dumping_in = false
	protect_offset = Vector3.ZERO
	protect_gain = 0.0
	forward_puck_clearance = AICarrySpace.EVADE_SAFE_MARGIN_M
	_hold_elapsed_s = 0.0
	_pick_action_cooldown = 0
	_ticks_since_pick = 0
	# A half-finished sliced eval priced a puck we no longer hold.
	_commit_phase_pending = false
	_full_eval_pending = true
	_settle_arm_pending = true
	_settle_elapsed_s = 0.0
	_since_behind_s = INF
	_since_cut_s = INF
	_fed_from = Vector3.INF
	_carry.reset()


# Clear just the persistent intent (not last_carry_anchor / debug). Called by
# the state machine when committing to a press state, so the next CARRY entry
# re-evaluates from scratch. Does NOT re-arm the settle clock — a press bail
# back to CARRY is the same possession.
func clear_intent() -> void:
	intended_action = INTENT_CARRY
	pass_target_peer_id = -1
	pass_target_speed = AIPuckLane.PASS_SPEED_M_S
	pass_should_saucer = false
	dump_target = Vector3.INF
	dump_launch_speed = AIPuckLane.PASS_SPEED_M_S
	dump_lofted = false
	_dumping_in = false
	_pick_action_cooldown = 0
	_ticks_since_pick = 0
	# The next decide() answers in one call: a press bail is a timing-critical
	# seam with no live intent.
	_commit_phase_pending = false
	_full_eval_pending = true


# ── Implementation ──────────────────────────────────────────────────────────

# The whole compete in one call: both phases back-to-back (see
# _commit_phase_pending for when decide() slices them instead).
func _pick_action(ctx: RoleContext) -> void:
	_pick_fire_phase(ctx)
	_pick_commit_phase(ctx, false)


# FIRE phase of the compete: opponent lists, the evasion / protect reads, the pass-option cache, and the SHOOT + PASS scoring. Leaves
# its products in the _phase_* / _shot_sample_* fields (plus the
# _scratch_* buffers) for _pick_commit_phase.
func _pick_fire_phase(ctx: RoleContext) -> void:
	var snapshot: WorldSnapshot = ctx.snapshot
	var self_pos: Vector3 = ctx.self_pos
	var attacking_goal: Vector3 = ctx.attacking_goal_pos

	_field.fill(ctx)

	# Our current possession safety, read as EVADABILITY — the best odds of the
	# cuts we could handle the puck through (AIEvadeRead) — so pressure we can
	# dance out of doesn't read as danger while a stick on the puck does. Feeds the
	# hold's keep-probability in the commit phase.
	var cur_puck_pos: Vector3 = AICarrierField.puck_pos_at(self_pos, attacking_goal)
	_phase_current_safety = AIEvadeRead.evade_safety(
			cur_puck_pos, ctx.self_velocity, _field.opponents, _field.opponent_vels,
			ctx.self_handle_reach, _field.opponent_caps)
	carry_keep = _phase_current_safety

	# Puck-protect read (see protect_offset / protect_gain) against the
	# directional opponent set (see PROTECT_SCREEN_BEHIND_M). Pure stick work:
	# steering and the carry destination are untouched. The forward-puck
	# clearance runs for EVERY tier (see forward_puck_clearance); only the seam
	# work below is gated.
	_fill_protect_opponents(ctx)
	var horizon: float = AICarrySpace.EVADE_HORIZON_S
	var fwd_spot: Vector3 = AICarrierField.puck_pos_at(
			self_pos + ctx.self_velocity * horizon, attacking_goal)
	forward_puck_clearance = AICarrySpace.reach_clearance(fwd_spot, horizon,
			_scratch_protect_opponents, _scratch_protect_vels,
			_scratch_protect_caps)
	if ctx.protects_the_puck:
		var fwd_safety: float = AICarrySpace.clearance_to_safety(
				forward_puck_clearance)
		# HOW MUCH to shield and WHERE to put the puck are answered by two seams
		# (see best_handle_protect_point). The WEIGHT reads the MAX-clearance
		# seam — the safety the best available shield buys.
		var max_seam: Vector3 = AICarrySpace.best_handle_protect_point(
				self_pos, ctx.self_velocity, _scratch_protect_opponents,
				_scratch_protect_vels, ctx.self_handle_reach, _scratch_protect_caps)
		# best_handle_protect_point projects the body to the same horizon, so
		# proj + offset is the seam's world point.
		var seam_world: Vector3 = self_pos + ctx.self_velocity * horizon + max_seam
		var seam_safety: float = AICarrySpace.clearance_to_safety(
				AICarrySpace.reach_clearance(seam_world, horizon,
						_scratch_protect_opponents, _scratch_protect_vels,
						_scratch_protect_caps))
		protect_gain = clampf(seam_safety - fwd_safety, 0.0, 1.0)
		# …and the DIRECTION is the least-committal seam that is still safe,
		# directed at the presented-forward spot, so the blade goes no further off
		# the play line than the safety requires.
		protect_offset = AICarrySpace.best_handle_protect_point(
				self_pos, ctx.self_velocity, _scratch_protect_opponents,
				_scratch_protect_vels, ctx.self_handle_reach,
				_scratch_protect_caps, fwd_spot)
	else:
		protect_gain = 0.0
		protect_offset = Vector3.ZERO

	_field.fill_receivers(ctx, cur_puck_pos)

	# SHOOT is scored at the projected RELEASE: the puck leaves the blade a
	# wind-up after the intent commits, so a bot rushing into the slot scores
	# the spot it will release from — which also lets it start the wind-up early.
	var self_velocity: Vector3 = ctx.self_velocity
	var horizontal_velocity: Vector3 = Vector3(self_velocity.x, 0.0, self_velocity.z)
	# Where the goalie actually is: a body the release can't cross.
	var goalie_now: Vector3 = AICarrierField.goalie_now(ctx)
	# The release ref is the PUCK's current spot (up to a stick's reach off the
	# body) led by our body velocity — in tight, a real angle change around the
	# goalie. Using it as the keeper's tracking target too is slightly generous
	# to him (his smoothing rides the body line), the safe side of that asymmetry.
	var puck_now: Vector3 = self_pos
	if ctx.snapshot.puck_state != null:
		puck_now = Vector3(
				ctx.snapshot.puck_state.position.x, 0.0,
				ctx.snapshot.puck_state.position.z)
	var wrister_base_release: Vector3 = puck_now \
			+ horizontal_velocity * ctx.self_shot_lookahead_s
	# No shot when the PUCK ITSELF is on/behind the goal line. Gate on the real
	# puck, not the projection: score_shoot clamps a behind-the-goalie release to
	# a jam point in FRONT of him, so a projected blade landing a hair in front
	# scores a phantom point-blank open net.
	var puck_forward_of_line: float = (puck_now.z - attacking_goal.z) \
			* -signf(attacking_goal.z)
	var shot_from_behind_line: bool = puck_forward_of_line <= SHOT_MIN_FORWARD_OF_LINE_M

	# ...and no shot at all from OUTSIDE the attacking zone while the keeper is
	# HOME: at that range he is square long before the puck arrives, so the shot
	# is dead by score_shoot's own coverage math (the same proof
	# AIPossessionValue.threat_of_carrier and value_at run). Gating it, rather than leaving it
	# to SHOT_MIN_VALUE, guarantees the fire hysteresis and the ping SHOOT bias
	# have no score to lift. A DISPLACED or PULLED keeper voids the proof — an
	# empty net genuinely scores from centre ice — so this is not a blanket zone
	# gate.
	var shot_unavailable: bool = shot_from_behind_line \
			or (not AIActionScoring.in_offensive_zone(self_pos, attacking_goal)
					and AIGoalieModel.is_home(goalie_now, attacking_goal))

	# Top-level SHOOT: the hold sweep over AIShotHolds' listed spots (the loaded
	# pocket, a reach to either side of the shot line, the snapshot out front).
	# Each hold
	# prices its release at the pace its load allows, its pull's time in the
	# goalie's budget, at the odds the puck survives the pull and the charge
	# (price_keep). The compare is strictly greater, so a tie keeps the first
	# listed: the pocket.
	# The shot is the field's pick (AIShotOdds) from the base release, so the
	# hold, its load share, the aim and the loft all describe one shot: a hold
	# solved toward the net centre for an aim elsewhere prices a load the press
	# then waits on and never sees.
	_shot_pick.aim = Vector3.INF
	var opp_keeper: GoalieNetworkState = snapshot.goalie_states.get(1 - ctx.team_id)
	var keeper_now: Vector3 = Vector3.INF
	var keeper_vel_x: float = 0.0
	var keeper_stance: int = AIShotOdds.Stance.UPRIGHT
	var keeper_yaw: float = NAN
	if opp_keeper != null:
		keeper_now = Vector3(opp_keeper.position_x, 0.0, opp_keeper.position_z)
		keeper_vel_x = opp_keeper.velocity_x if ctx.reads_goalie_motion else 0.0
		keeper_stance = AIShotOdds.stance_of(opp_keeper, attacking_goal)
		keeper_yaw = opp_keeper.rotation_y
		if not shot_unavailable:
			AIShotOdds.pick_shot_now(wrister_base_release, attacking_goal, keeper_now,
					keeper_vel_x, _stance_met(keeper_stance, wrister_base_release, attacking_goal, horizontal_velocity),
					_shot_pick, keeper_yaw, null, _shot_history(), ctx.self_wrister_shot_speed)
	var shot_target: Vector3 = _shot_pick.aim if _shot_pick.aim.is_finite() else attacking_goal
	var shot_dir: Vector3 = shot_target - wrister_base_release
	shot_dir.y = 0.0
	shot_dir = shot_dir.normalized() if shot_dir.length_squared() > 0.0001 \
			else Vector3(0.0, 0.0, -signf(attacking_goal.z))
	if not shot_unavailable:
		_field.holds.configure_from(ctx)
		_field.holds.solve_shot(Vector2(shot_dir.x, shot_dir.z),
				Vector2(puck_now.x - self_pos.x, puck_now.z - self_pos.z),
				Vector2(horizontal_velocity.x, horizontal_velocity.z),
				snapshot.skater_states[ctx.peer_id].facing)
		_field.holds.price_keep(self_pos, Vector2(horizontal_velocity.x, horizontal_velocity.z),
				snapshot.skater_states[ctx.peer_id].facing,
				ctx.self_shot_lookahead_s, _field.opponents,
				_field.opponent_vels, _field.opponent_caps)
	_phase_shoot_score = -1.0
	var hold_samples: int = AIBotMechanics.shot_hold_samples(ctx.self_shot_timing_error_s)
	for k: int in _field.holds.count:
		if shot_unavailable:
			break
		var hold := Vector3(_field.holds.offset[k].x, 0.0, _field.holds.offset[k].y)
		var share: float = _field.holds.share[k]
		var pull_s: float = _field.holds.pull_s[k]
		var sample_speed: float = ctx.self_wrister_shot_speed * share
		# The field reads the keeper as the charge starts, so a pull before it is
		# time he has: one he reads (longer than his leg read) he tracks, and that
		# hold is priced against him as the pull leaves him, squared toward the
		# puck where the charge starts and still moving onto it
		# (AIGoalieModel.predict_goalie_pos). Read as he stands now, a pull across
		# the body at a breakaway's pace priced a keeper the carry had beaten, and
		# the press waited on the load until the puck was on the goal line.
		var keeper_at: Vector3 = keeper_now
		var keeper_vel_at: float = keeper_vel_x
		var keeper_yaw_at: float = keeper_yaw
		if keeper_now.is_finite() \
				and pull_s - AIGoalieModel.goalie_leg_delay_s > -_READ_SLACK_S:
			var charged_at: Vector3 = self_pos + hold + horizontal_velocity * pull_s
			var to_net: Vector3 = attacking_goal - charged_at
			to_net.y = 0.0
			var closing: float = horizontal_velocity.dot(to_net.normalized()) \
					if to_net.length_squared() > 0.0001 else 0.0
			keeper_at = AIGoalieModel.predict_goalie_pos(keeper_now, attacking_goal, pull_s,
					charged_at, closing)
			if ctx.reads_goalie_motion:
				var across: float = AIGoalieModel.goalie_arc_match_x(keeper_at, attacking_goal,
						charged_at) - keeper_at.x
				keeper_vel_at = signf(across) * AIGoalieModel.GOALIE_MAX_LATERAL_SPEED_MPS \
						* AIGoalieModel.goalie_unsettled(keeper_now, attacking_goal, pull_s,
								charged_at, closing)
			if not is_nan(keeper_yaw):
				keeper_yaw_at = atan2(-(charged_at.x - keeper_at.x), -(charged_at.z - keeper_at.z))
		# Priced through the seam like the carry and pass legs: the field prices
		# what he does over the wind-up and flight. With no keeper replicated he is
		# taken square and set. Over where the hands can let it go
		# (AIBotMechanics.shot_hold_sample_s): a release on the line is no shot, and
		# a hold with none left is none.
		var sum: float = 0.0
		var shootable: bool = false
		for j: int in hold_samples:
			var released_at: Vector3 = self_pos + hold + horizontal_velocity \
					* (AIBotMechanics.shot_hold_sample_s(ctx.self_shot_timing_error_s, j,
							hold_samples) + pull_s)
			if not _shootable_from(released_at, attacking_goal, goalie_now):
				continue
			shootable = true
			sum += AIActionScoring.score_shoot_value(
					AIGoalieModel.release_ahead_of_goalie(released_at, attacking_goal,
							keeper_at if keeper_at.is_finite() else goalie_now),
					attacking_goal, keeper_at, _field.opponents_release,
					keeper_vel_at, _stance_met(keeper_stance, released_at, attacking_goal, horizontal_velocity),
					sample_speed,
					_field.opponent_caps, -1.0, keeper_yaw_at,
					AIActionScoring.FLAT_REBOUND_CREDIT, _shot_history(),
					AIScreenField.best_uplift(released_at, attacking_goal, keeper_at,
							_field.screens_release, _field.screen_cfg) if keeper_at.is_finite() else 0.0)
		if not shootable:
			continue
		var s: float = sum / hold_samples * _field.holds.keep[k]
		if s > _phase_shoot_score:
			_phase_shoot_score = s
			_shot_sample_share = share
			shoot_now_hold = hold
			shoot_now_sits = k == 0 and _field.holds.sits
			_shoot_now_pull_s = _field.holds.pull_s[k]

	_shot_sample_is_tip = false
	if not shot_unavailable and ctx.team_size >= 5:
		_tip_read(ctx, self_pos, horizontal_velocity, attacking_goal, goalie_now)

	var self_state: SkaterNetworkState = snapshot.skater_states[ctx.peer_id]
	_pass.search(ctx, self_state.facing, _field.teammate_ids)
	_phase_best_pass_peer = _pass.best_peer
	_phase_best_pass_score = _pass.best_score
	_phase_best_pass_saucer = _pass.best_is_saucer
	_phase_best_pass_rim_dir = _pass.best_rim_dir
	_phase_best_pass_rim_pace = _pass.best_rim_pace
	_phase_best_pass_frac = _pass.best_pace_frac
	pass_now_hold = _pass.best_hold_offset
	pass_now_keep = _pass.best_hold_keep
	# A numbers advantage is not dumped away: a tactical rule, as the one-way
	# valve is, standing in for the pass option the possession read cannot
	# price yet (#892).
	if ctx.numbers_up:
		_phase_dump_score = -INF
		_phase_dump_dir = Vector3.ZERO
		_phase_dump_pace = 0.0
	else:
		_dump.search(ctx)
		_phase_dump_score = _dump.best_score
		_phase_dump_dir = _dump.best_dir
		_phase_dump_pace = _dump.best_pace
	_phase_killing = (ctx.man_down and not ctx.numbers_up) or ctx.ping_dump_active
	_phase_clear_dir = Vector3.ZERO
	if _phase_killing:
		_dump.search_clear(ctx)
		_phase_clear_dir = _dump.clear_dir
		_phase_clear_pace = _dump.clear_pace
		_phase_pressured = _dump.clear_pressured


# The stance a shot released at `released_at` meets the keeper in, he being in
# `read` now: down when the puck leaves in tight, since he goes down for a carrier
# there as it comes (AIGoalieModel.down_in_tight), within the charge he reads
# the shot over, and the sooner the faster the carrier, skating at
# `carried_at`, comes at the net. Never read him as he stands at the decision:
# a release a metre further in meets him dropped.
static func _stance_met(read: int, released_at: Vector3, attacking_goal: Vector3, carried_at: Vector3) -> int:
	var to_goal: Vector3 = attacking_goal - released_at
	to_goal.y = 0.0
	var closing: float = carried_at.dot(to_goal.normalized()) if to_goal.length_squared() > 0.0001 else 0.0
	if AIGoalieModel.down_in_tight(released_at, attacking_goal, closing):
		return AIShotOdds.Stance.DOWN
	return read


# Whether a shot released at `released_at` can score at all, by the proofs the
# fire phase gates the puck where it is on: in front of the goal line, and inside
# the zone unless their keeper has left his net. The release is where the shot
# leaves from, so a point man backing over the line or a carrier skating behind
# the goal line through his pull and wind-up has no shot to price.
static func _shootable_from(released_at: Vector3, attacking_goal: Vector3,
		goalie_now: Vector3) -> bool:
	if not AICarrierField.leaves_ahead_of_line(released_at, attacking_goal):
		return false
	return AIActionScoring.in_offensive_zone(released_at, attacking_goal) \
			or not AIGoalieModel.is_home(goalie_now, attacking_goal)


# COMMIT phase of the compete: the CARRY candidate argmax, and the
# fire-vs-carry-vs-hold compete that commits the intent. Consumes the fire
# phase's _phase_* / _shot_sample_* products. `rebuild_lists` is
# true on the second dispatch of a SLICED eval, where the opponent lists are one
# dispatch old: the carry scoring rebuilds them, while the fire SCORES stay
# the older reads.
func _pick_commit_phase(ctx: RoleContext, rebuild_lists: bool) -> void:
	var snapshot: WorldSnapshot = ctx.snapshot
	var self_pos: Vector3 = ctx.self_pos
	var attacking_goal: Vector3 = ctx.attacking_goal_pos
	if rebuild_lists:
		_field.fill(ctx)
	var puck_now: Vector3 = self_pos
	if snapshot.puck_state != null:
		puck_now = Vector3(
				snapshot.puck_state.position.x, 0.0,
				snapshot.puck_state.position.z)
	var current_safety: float = _phase_current_safety
	var shoot_score: float = _phase_shoot_score
	var best_pass_peer: int = _phase_best_pass_peer
	var best_pass_score: float = _phase_best_pass_score
	var best_pass_saucer: bool = _phase_best_pass_saucer
	var best_pass_rim_dir: Vector3 = _phase_best_pass_rim_dir

	# Stand-still's shot branch shares the raw shoot-now score (see AICarrierCarrySearch.search),
	# captured before the ping bias: an ordered "shoot!" must not make holding
	# look better too.
	var raw_shoot_score: float = shoot_score
	if ctx.ping_shoot_active and shoot_score > 0.0:
		shoot_score *= PING_SHOOT_EV_MULT

	_carry.search(ctx, raw_shoot_score)
	var carry_score: float = _carry.value
	last_carry_anchor = _carry.anchor
	carry_move = _carry.move
	if carry_move >= 0:
		carry_stick = _carry.rollout.stick[carry_move]
		carry_brake = _carry.rollout.brake[carry_move]
	var raw_carry_score: float = _carry.raw_value
	# The carry is floored by the same drive-in credit the pass search gives a
	# receiver, at our own velocity as his is at his, so neither of two
	# equally-covered wingers rates the other's drive above his own. When the
	# floor wins, the carry is that drive.
	var drive_in_value: float = _field.receiver_drive_in_value(
			ctx, self_pos, ctx.caps_by_peer.get(ctx.peer_id), ctx.self_velocity,
			Vector3.INF, 0.0, true)
	_drive_release = _field.drive_in_release
	_drive_release_value = drive_in_value
	# The rolled carry and the drive-in are two plans for the same stick: the one
	# being skated keeps it unless the other beats it by the hysteresis margin, or
	# near-equal reads trade the stick every re-eval and the turns between them
	# spend the speed. The compete below still sees the winner's honest value.
	var carry_key: float = carry_score
	var drive_key: float = drive_in_value
	var keep_margin: float = 1.0 + AIActionScoring.ACTION_HYSTERESIS_MARGIN_FRAC
	if _carry_plan == CarryPlan.DRIVE_IN and drive_key > 0.0:
		drive_key *= keep_margin
	elif _carry_plan == CarryPlan.ROLLED and carry_key > 0.0:
		carry_key *= keep_margin
	_carry_plan = CarryPlan.DRIVE_IN if drive_key > carry_key else CarryPlan.ROLLED
	if _carry_plan == CarryPlan.DRIVE_IN:
		carry_score = drive_in_value
		last_carry_anchor = _field.drive_in_reached
		carry_move = -1

	# Everything that keeps the puck is worth the share of it the period has
	# left to pay out, and the bars, which are what the puck is worth, with it:
	# what is left once a shot's own time is taken off, since whatever it is kept
	# for must still cross the line. The shot now is worth all of itself or, too
	# late to cross, nothing.
	var spare_s: float = ctx.period_left_s - _shot_time(ctx, puck_now)
	var paid_share: float = AIGameSituation.payout_share(spare_s)
	var dump_score: float = _phase_dump_score
	if paid_share < 1.0:
		carry_score *= paid_share
		raw_carry_score *= paid_share
		drive_in_value *= paid_share
		best_pass_score *= paid_share
		dump_score *= paid_share
		if spare_s < 0.0:
			shoot_score = minf(shoot_score, 0.0)
	var shot_bar: float = SHOT_MIN_VALUE * paid_share
	var pass_min: float = PASS_MIN_VALUE * paid_share

	# Hysteresis on FIRE intents only, proportional (positive scores only) so
	# stickiness scales with the score instead of swamping the small-score
	# defensive-zone regime. Never give CARRY a bonus: stand-still's shot branch
	# IS the raw shoot-now score, so a bonus would lift it above fire on every
	# re-eval and the bot would never fire.
	if intended_action == INTENT_SHOOT and shoot_score > 0.0:
		shoot_score *= 1.0 + AIActionScoring.ACTION_HYSTERESIS_MARGIN_FRAC
	elif intended_action == INTENT_DUMP and _dumping_in:
		if dump_score > 0.0:
			dump_score *= 1.0 + AIActionScoring.ACTION_HYSTERESIS_MARGIN_FRAC
	elif (intended_action == INTENT_PASS or intended_action == INTENT_DUMP) \
			and best_pass_score > 0.0:
		best_pass_score *= 1.0 + AIActionScoring.ACTION_HYSTERESIS_MARGIN_FRAC

	debug_shoot_score = shoot_score
	debug_pass_score = best_pass_score
	debug_pass_peer_id = best_pass_peer
	debug_carry_score = carry_score
	debug_carry_pos = last_carry_anchor

	# The wrister is the only shot type: a paced release covers everything from a
	# soft in-tight roof to a full-power rip.
	var best_shot_score: float = shoot_score
	var best_shot_intent: int = INTENT_SHOOT
	var settle_penalty: float = _settle_penalty(ctx)
	var due: int = _plan_release(ctx)
	if due >= 0 and paid_share < 1.0 and not _reaches_before_the_horn(ctx, _planned_release):
		due = -1
	best_shot_score = planned_shot_score(due, shoot_score, carry_score, keep_margin,
			settle_penalty, shot_bar)

	# Retention is hopeless only when BOTH reads of keeping the puck fail, because each is blind
	# where the other sees: the raw carry is one beat ahead and cannot see the
	# entry a carrier skates into by beating his man; the drive-in sees that but
	# is one straight line, blind to the carry's other routes. In our own zone the
	# drive-in gets no vote: it is positive for any carrier with a sliver of a lane,
	# and would keep a doomed carrier from moving the puck in front of his own net.
	var in_own_zone: bool = AIActionScoring.in_offensive_zone(
			self_pos, ctx.defending_goal_pos)
	var keep_value: float = raw_carry_score if in_own_zone \
			else maxf(raw_carry_score, drive_in_value)
	var retention_hopeless: bool = keep_value <= 0.0

	# Best fire option — the best of those that clear their OWN giveaway bar.
	# Qualify each option before the max, never after: taking the max first lets
	# a mediocre shot mask a legal outlet pass, so raising the shot's bar would
	# silently suppress passing too. Nothing qualifying leaves fire at -INF, which
	# loses every compete below.
	#
	# The bar is cleared by the DOUBTED value (the pass's bar raised by the same
	# doubt instead), the compete is entered at the HONEST one: the doubt says
	# whether this option is worth the puck yet, not what it is worth (see
	# _settle_penalty).
	var fire_score: float = -INF
	var fire_intent: int = best_shot_intent
	if _settle_handicap(best_shot_score, settle_penalty) > shot_bar:
		fire_score = best_shot_score
	# A pass is weighed against keeping the puck, so a carrier who would lose it
	# where he stands has that loss off the bar, up to the whole bar: what is left
	# is his settle doubt's raise, or nothing, which is what a search that found
	# no pass returns.
	var pass_bar: float = pass_min / maxf(1.0 - settle_penalty, 0.001) \
			- clampf(-keep_value, 0.0, pass_min)
	if best_pass_score > pass_bar and best_pass_score > fire_score:
		fire_score = best_pass_score
		fire_intent = INTENT_PASS
	# A dump-in gives the puck up unless we win it back, and that loss is priced
	# in its value, so it is held to the pass's bar.
	var dump_in: bool = false
	if dump_score > pass_bar and dump_score > fire_score:
		fire_score = dump_score
		fire_intent = INTENT_DUMP
		dump_in = true

	# Fire vs carry: FIRE WINS TIES (stand-still's shot branch is the shoot-now
	# score itself), so carry wins only on a STRICTLY better future-action value.
	# A staggered or still-settling bot does not START a fire — a stagger flails
	# the release, a settle only queues the press — but carry computes normally.
	var staggered: bool = ctx.self_stagger_timer > 0.0 or ctx.self_settle_s > 0.0

	# Opportunity cost of firing NOW: the value of keeping the puck for a feed a
	# teammate is still creating (AICarrierPassSearch.developing_feed_value), × the odds we keep the
	# puck that long (our current evadability), × the delay discount on how long
	# we've already held — so a wait that never materialises self-extinguishes.
	# When the play arrives the live pass scoring converges on it and fire wins
	# the tie.
	var keep_prob: float = current_safety
	var hold_value: float = (_pass.developing_feed_value(ctx) * paid_share
			* keep_prob * AIActionScoring.delay_discount(_hold_elapsed_s))

	lead_score = maxf(maxf(maxf(fire_score, carry_score), hold_value),
			maxf(best_pass_score, dump_score))
	holding_for_feed = hold_value > carry_score and hold_value > 0.0
	var new_intent: int
	# Killing a penalty, the puck goes down the ice: a tactical rule, as the
	# one-way valve is. From our own zone at the first clear that gets out; past
	# it, skated to centre while nobody is on him, then dumped in. With no clear
	# to make, a pressured carrier plays the compete below, and a free one carries.
	var puck_up_ice_m: float = puck_now.z * signf(attacking_goal.z)
	var kill_out_of_their_zone: bool = _phase_killing and puck_up_ice_m < GameRules.BLUE_LINE_Z
	if kill_out_of_their_zone and not staggered and _phase_clear_dir != Vector3.ZERO \
			and (in_own_zone or _phase_pressured or puck_up_ice_m >= 0.0
					or ctx.ping_dump_active):
		_hold_elapsed_s = 0.0
		intended_action = INTENT_DUMP
		_dumping_in = true
		pass_target_peer_id = -1
		dump_target = puck_now + _phase_clear_dir * RIM_AIM_STANDOFF_M
		dump_launch_speed = _phase_clear_pace
		dump_lofted = true
		_lock_dump_hold(ctx, _phase_clear_dir, dump_launch_speed)
		return
	if kill_out_of_their_zone and not _phase_pressured and not retention_hopeless \
			and not ctx.ping_dump_active:
		_hold_elapsed_s = 0.0
		intended_action = INTENT_CARRY
		_dumping_in = false
		return
	# Fire if it beats retention (carrying, or holding for the developing play) —
	# or, when retention is hopeless, at all: there is nothing to compare it with,
	# and an unqualified fire arrives as -INF and loses both.
	if ((fire_score >= carry_score and fire_score >= hold_value)
			or (retention_hopeless and fire_score > -INF)) \
			and not staggered:
		_hold_elapsed_s = 0.0
		new_intent = fire_intent
		_dumping_in = dump_in
		if dump_in:
			# Released as a FLAT charged dump along its bearing at its searched pace,
			# like a rim; nobody's tape to lead.
			pass_target_peer_id = -1
			dump_target = puck_now + _phase_dump_dir * RIM_AIM_STANDOFF_M
			dump_launch_speed = _phase_dump_pace
			dump_lofted = true
			_lock_dump_hold(ctx, _phase_dump_dir, dump_launch_speed)
		elif new_intent == INTENT_PASS and best_pass_rim_dir != Vector3.ZERO:
			# The rim: chosen as a pass, released as a FLAT charged dump along
			# its bearing at its searched pace (the aim is the boards, not the
			# receiver).
			new_intent = INTENT_DUMP
			pass_target_peer_id = best_pass_peer
			dump_target = puck_now + best_pass_rim_dir * RIM_AIM_STANDOFF_M
			dump_launch_speed = _phase_best_pass_rim_pace
			dump_lofted = false
			_lock_pass_hold(ctx, dump_launch_speed)
		elif new_intent == INTENT_PASS:
			pass_target_peer_id = best_pass_peer
			# Every pass is a paced wrister: distance-adaptive launch speed, soft for
			# a close feed and harder (still catchable) for a long one, capped at
			# what its load can carry from the pocket the search priced it from.
			var receiver: SkaterNetworkState = ctx.snapshot.skater_states.get(best_pass_peer)
			if receiver != null:
				# Receiver-relative launch at the pace the search priced: harder onto
				# a streaking receiver, softer to one curling back. Distance and
				# direction from the PUCK (the real release point).
				var to_receiver: Vector3 = receiver.position - puck_now
				to_receiver.y = 0.0
				var pass_dir: Vector3 = to_receiver.normalized()
				pass_target_speed = AIPuckLane.pass_launch_speed(
						puck_now.distance_to(receiver.position),
						ctx.self_wrister_shot_speed * _pass.best_hold_cap,
						ctx.pass_speed_scale * _phase_best_pass_frac, receiver.velocity, pass_dir,
						AIFeedReception.receiver_ceiling_mult(ctx.caps_by_peer.get(best_pass_peer)))
			else:
				pass_target_speed = AIPuckLane.PASS_SPEED_M_S * ctx.pass_speed_scale
			# A saucer's launch is capped at the receivability bound for the
			# distance to where his stick takes it — a flip still airborne at the
			# tape flies over the receiver's grounded blade — even after the
			# receiver-relative solve.
			pass_should_saucer = best_pass_saucer
			if best_pass_saucer and receiver != null:
				pass_target_speed = clampf(
						AIPuckLane.saucer_max_launch_speed(
								puck_now.distance_to(receiver.position)
								- AICarrierPassSearch.receiver_gate_m(
										ctx.caps_by_peer.get(best_pass_peer))),
						AIPuckLane.SOFTEST_FEED_M_S,
						pass_target_speed)
			_lock_pass_hold(ctx, pass_target_speed)
		elif new_intent == INTENT_SHOOT and _shot_sample_is_tip:
			# At the middle of the net, flat and at full pace: the line the tipper's
			# reactive tip steps onto, on the ice, too fast for him to hold.
			shot_aim_point = Vector3(attacking_goal.x, 0.0, attacking_goal.z)
			shot_loft_level = ShotMechanics.ELEVATION_FLAT
			shot_power_t = 1.0
			shot_hold_offset = shoot_now_hold
			shot_hold_share = _shot_sample_share
			shot_hold_sits = shoot_now_sits
			shot_press_point = _planned_release if due > 0 else Vector3.INF
		elif new_intent == INTENT_SHOOT:
			# Aim and loft are the shot field's pick the holds were solved toward
			# (_pick_fire_phase); at a net with no keeper replicated, flat at the
			# middle.
			shot_aim_point = _shot_pick.aim if _shot_pick.aim.is_finite() \
					else Vector3(attacking_goal.x, 0.0, attacking_goal.z)
			shot_loft_level = _shot_pick.loft if _shot_pick.aim.is_finite() \
					else ShotMechanics.ELEVATION_FLAT
			# Full power (see shot_power_t).
			shot_power_t = 1.0
			shot_hold_offset = shoot_now_hold
			shot_hold_share = _shot_sample_share
			shot_hold_sits = shoot_now_sits
			shot_press_point = _planned_release if due > 0 else Vector3.INF
	elif retention_hopeless and not staggered:
		# Nothing to fire and nothing worth holding for: keep the puck, and the next
		# re-eval looks again.
		_hold_elapsed_s = 0.0
		new_intent = INTENT_CARRY
	else:
		# Not firing. Advance the hold clock only while the developing play is the
		# reason (it out-scores plain carrying); a normal carry resets it so the
		# next genuine hold starts fresh at full value.
		if hold_value > carry_score and hold_value > 0.0:
			_hold_elapsed_s += float(_ticks_since_pick) / float(_PhysicsConstants.PHYSICS_TICK)
		else:
			_hold_elapsed_s = 0.0
		new_intent = INTENT_CARRY

	intended_action = new_intent
	if new_intent == INTENT_CARRY and carry_move >= 0 and _carry.shield_offset != Vector3.ZERO:
		protect_gain = 1.0
		protect_offset = _carry.shield_offset
	if new_intent != INTENT_DUMP:
		_dumping_in = false


# How long a shot pressed now takes to cross the goal line: the pull to its
# hold, the release, and the flight from `puck_now` at full pace.
func _shot_time(ctx: RoleContext, puck_now: Vector3) -> float:
	return _shoot_now_pull_s + ctx.self_shot_lookahead_s \
			+ puck_now.distance_to(ctx.attacking_goal_pos) \
					/ maxf(ctx.self_wrister_shot_speed, 0.001)


# Whether the carrier, at the pace he has, is at `point` with a shot's time
# still on the period's clock.
func _reaches_before_the_horn(ctx: RoleContext, point: Vector3) -> bool:
	var vel := Vector3(ctx.self_velocity.x, 0.0, ctx.self_velocity.z)
	var to_point: float = maxf((point - ctx.self_pos).dot(vel), 0.0) \
			/ maxf(vel.length_squared(), _PLAN_CLOCK_MIN_SPEED_SQ)
	return to_point + ctx.self_shot_lookahead_s \
			+ point.distance_to(ctx.attacking_goal_pos) \
					/ maxf(ctx.self_wrister_shot_speed, 0.001) <= ctx.period_left_s


# The rip for a net-front teammate to tip: an alternative aim of the same fire
# action, so it competes with the direct read by max(), never additively. Each
# teammate who tips a shot coming at him (FINISHER, NET_FRONT) is priced by
# AIActionScoring.tip_ev from the faster hold, at the keeper as he reads now.
# 5v5 only, a tactical choice: in 3v3 the rip traded slot shots for tips at no
# gain (docs/bot-net-front-offense-plan.md, 3v3 and step 6).
func _tip_read(ctx: RoleContext, self_pos: Vector3, horizontal_velocity: Vector3,
		attacking_goal: Vector3, goalie_now: Vector3) -> void:
	if ctx.team_brain == null or _field.holds.count < 2:
		return
	var k: int = 1 if _field.holds.share[1] > _field.holds.share[0] else 0
	var hold := Vector3(_field.holds.offset[k].x, 0.0, _field.holds.offset[k].y)
	var released_at: Vector3 = self_pos + hold + horizontal_velocity \
			* (AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S + _field.holds.pull_s[k])
	if not _shootable_from(released_at, attacking_goal, goalie_now):
		return
	var release: Vector3 = AIGoalieModel.release_ahead_of_goalie(released_at, attacking_goal,
			goalie_now)
	var speed: float = ctx.self_wrister_shot_speed * _field.holds.share[k]
	for pid: int in _field.teammate_ids:
		var slot: int = ctx.team_brain.get_slot(pid)
		if (slot != AIRoleSlots.Slot.FINISHER and slot != AIRoleSlots.Slot.NET_FRONT) \
				or ctx.snapshot.is_out_of_play(pid):
			continue
		var mate: SkaterNetworkState = ctx.snapshot.skater_states[pid]
		var s: float = AIActionScoring.tip_ev(release, mate.position, attacking_goal, goalie_now,
				_field.opponents_release, speed, _field.opponent_caps, ctx.caps_by_peer.get(pid),
				mate.velocity, _field.opponent_vels, _field.opponent_blades_release,
				mate.blade_contact_world if mate.blade_contact_world != Vector3.ZERO
				else Vector3.INF) * _field.holds.keep[k]
		if s > _phase_shoot_score:
			_phase_shoot_score = s
			_shot_sample_share = _field.holds.share[k]
			shoot_now_hold = hold
			shoot_now_sits = k == 0 and _field.holds.sits
			_shoot_now_pull_s = _field.holds.pull_s[k]
			_shot_sample_is_tip = true


# The committed pass's hold: the pocket the search priced it from (so the carry
# resting the puck there for it is where the press holds it), and the share of
# `pace` it waits for, no more than the pocket carries.
func _lock_pass_hold(ctx: RoleContext, pace: float) -> void:
	pass_hold_offset = pass_now_hold
	pass_hold_share = 0.0 if pass_now_hold == Vector3.ZERO else minf(
			pace / maxf(ctx.self_wrister_shot_speed, 0.001), _pass.best_hold_cap)


# The committed dump-in's hold: where it leaves from for its bearing `dir` and
# pace, as its search priced it (AICarrierDumpSearch).
func _lock_dump_hold(ctx: RoleContext, dir: Vector3, pace: float) -> void:
	var self_state: SkaterNetworkState = ctx.snapshot.skater_states[ctx.peer_id]
	var puck: Vector3 = ctx.self_pos if ctx.snapshot.puck_state == null \
			else ctx.snapshot.puck_state.position
	_field.holds.configure_from(ctx)
	_field.holds.solve_pass(Vector2(dir.x, dir.z),
			Vector2(puck.x - ctx.self_pos.x, puck.z - ctx.self_pos.z),
			Vector2(ctx.self_velocity.x, ctx.self_velocity.z), self_state.facing,
			pace / maxf(ctx.self_wrister_shot_speed, 0.001))
	pass_hold_offset = Vector3(_field.holds.pass_from.x, 0.0, _field.holds.pass_from.y)
	pass_hold_share = _field.holds.pass_share


# Refills the directional protect-opponent triple from the full opponent lists,
# dropping every defender projected more than PROTECT_SCREEN_BEHIND_M behind the
# carrier along the body→attacking-goal line. Both bodies are projected to the
# SAME instant (the evasion horizon) so a fast back-checker who'll pull even by
# then still counts. With no netward direction (carrier on the goal), no
# defender is dropped.
func _fill_protect_opponents(ctx: RoleContext) -> void:
	_scratch_protect_opponents.clear()
	_scratch_protect_vels.clear()
	_scratch_protect_caps.clear()
	var horizon: float = AICarrySpace.EVADE_HORIZON_S
	var to_goal: Vector3 = ctx.attacking_goal_pos - ctx.self_pos
	var len_sq: float = to_goal.x * to_goal.x + to_goal.z * to_goal.z
	var have_dir: bool = len_sq > 0.0001
	var nx: float = 0.0
	var nz: float = 0.0
	if have_dir:
		var inv: float = 1.0 / sqrt(len_sq)
		nx = to_goal.x * inv
		nz = to_goal.z * inv
	var self_proj_x: float = ctx.self_pos.x + ctx.self_velocity.x * horizon
	var self_proj_z: float = ctx.self_pos.z + ctx.self_velocity.z * horizon
	for i: int in _field.opponents.size():
		if have_dir:
			var opp_proj_x: float = _field.opponents[i].x \
					+ _field.opponent_vels[i].x * horizon
			var opp_proj_z: float = _field.opponents[i].z \
					+ _field.opponent_vels[i].z * horizon
			var ahead: float = (opp_proj_x - self_proj_x) * nx \
					+ (opp_proj_z - self_proj_z) * nz
			if ahead < -PROTECT_SCREEN_BEHIND_M:
				continue   # beaten — the body screens the forward puck for free
		_scratch_protect_opponents.append(_field.opponents[i])
		_scratch_protect_vels.append(_field.opponent_vels[i])
		_scratch_protect_caps.append(_field.opponent_caps[i])

