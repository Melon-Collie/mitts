extends RefCounted

# ── THE MISSING INSTRUMENT: a real bot shooting at the real goalie ───────────
# Nothing else in the suite measures this. The two halves each exist and have
# never been joined:
#
#   duel_harness            real bot decisions + real movement, but every
#                           release fires FLAT at a fixed 15 m/s along the mouse
#                           aim — the corner and the elevation the bot actually
#                           chose are discarded, so no shot it fires can be
#                           scored against a goalie.
#   real_goalie_shot_harness  the real goalie and the real collision (the
#                           GoalieContactDetector / GoalieSaveRules pair the
#                           host runs), but driven by a SCRIPTED shooter — there
#                           is no bot in it.
#
# So the sweeps say the keeper is a wall while the logged games say 61.4%, and
# nothing can reconcile them: the bot decides against `AIActionScoring`'s model
# of the goalie, the goalie plays as `KeeperController`, and no instrument
# compares their OUTCOMES. The balance is set by the gap between the two models
# rather than by either, and the gap is invisible.
#
# This joins them. The bot picks the shot; the real keeper tries to stop it.
#
# ── WHAT IS REAL ────────────────────────────────────────────────────────────
#   * the bot's decision to shoot, and WHICH shot — the aim, loft and hands'
#     error the agent has latched, and the carrier's release speed, read at the
#     moment it fires
#   * its steering and pace into the release (duel_harness movement)
#   * the goalie: the real keeper (KeeperController) on the real Goalie.tscn, ticked once per
#     frame against the bot's actual puck position, so his depth, tracking,
#     stance and read pipeline all run
#   * THE WIND-UP the goalie reads: while the bot holds its charge the shooter
#     publishes `predicted_shot_velocity` for the aim it has chosen, so the
#     pre-lean, the quiet-eye prearm and the stale-sample read all engage. The
#     existing rush sims never publish one, so their keeper is always cold.
#   * the save itself: swept-OBB against his posed collision boxes, resolved
#     through GoalieSaveRules, with the rebound marched afterwards
#
# ── APPROXIMATION SCOPE, and it matters ─────────────────────────────────────
#   * `carrier_peer` seeds the hands' draws (the release hold and the aim
#     error). An instrument that averages over shots varies it from shot to
#     shot, or every one of them draws the same hold and the same error.
#   * ONE shot per run. The bot rushes, fires, the puck resolves, done. Nothing
#     here models the next possession.
#   * The release is RECONSTRUCTED, not executed: the shot's launch velocity is
#     built from the bot's own aim/loft/speed through the same ShotMechanics
#     path the live release uses, rather than driven through SkaterController's
#     shot state machine. So there is no blade sweep and no release pose — the
#     goalie sees an honest wind-up and an honest launch, but not an animated
#     one.
#   * No teammates and no traffic unless the caller adds them, so screens are
#     absent by default and this reads CLEAN-SIGHT conversion.
#
# Read the CONVERSION RATE per zone as the measurement, and compare it against
# tools/goalie_shot_events_audit.sql — the bands are deliberately the same, so
# the harness and the logged games are directly comparable for the first time.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const Harness := preload("res://tests/unit/ai/real_goalie_shot_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CARRIER: int = 1
const GOAL_Z: float = -GameRules.GOAL_LINE_Z   # the bot (team 0) attacks -Z

# Outcomes mirror the shot harness so callers can pool the two.
enum { GOAL, SAVE, POST, WIDE, NO_SHOT }

# Owned by the caller's test (add_child_autofree), handed in via setup().
var _goalie: Node = null
var _puck: Node = null
var _shooter: Skater = null
var _ctrl: GoalieController = null
var _h: RefCounted = null
# The bot carrier's peer id, which seeds his hands' draws (the release hold).
var carrier_peer: int = CARRIER


func setup(goalie: Node, puck: Node, ctrl: GoalieController, shooter: Skater) -> void:
	_goalie = goalie
	_puck = puck
	_ctrl = ctrl
	_shooter = shooter
	_h = Harness.new()
	_h.setup(goalie, puck, ctrl, shooter)


# Distance and bearing of a release, in the bands the SQL audit uses so the two
# instruments line up. Angle is 0 dead centre, 90 on the goal line.
static func zone_of(release: Vector3) -> Dictionary:
	var dz: float = absf(release.z - GOAL_Z)
	var dist: float = sqrt(release.x * release.x + dz * dz)
	var angle: float = rad_to_deg(atan2(absf(release.x), maxf(dz, 0.0001)))
	var dband: String = "f. 15+ m"
	if dist < 3.0: dband = "a. 0-3 m"
	elif dist < 5.0: dband = "b. 3-5 m"
	elif dist < 7.0: dband = "c. 5-7 m"
	elif dist < 10.0: dband = "d. 7-10 m"
	elif dist < 15.0: dband = "e. 10-15 m"
	var aband: String = "d. 60-90 deg"
	if angle < 20.0: aband = "a. 0-20 deg"
	elif angle < 40.0: aband = "b. 20-40 deg"
	elif angle < 60.0: aband = "c. 40-60 deg"
	return {"dist": dist, "angle": angle, "dist_band": dband, "angle_band": aband}


# Run one rush and resolve the first SHOT the bot takes.
#
# Returns a record: `outcome` is the enum (NO_SHOT when it never fired), plus
# the release geometry, the shot the bot chose, the goalie's state at the
# release, and where the rebound ended up. `track_rebound` marches the real save
# response afterwards — the logged games say the 0-3 m band is largely second
# chances, so a conversion instrument that stops at first contact cannot see the
# thing that actually scores there.
func run_rush(start: Vector3, vel: Vector3, profile: BotSkillProfile,
		secs: float = 3.5, track_rebound: bool = true) -> Dictionary:
	var duel := Duel.new()
	duel.add_skater(carrier_peer, 0, start, profile, vel)
	duel.start(carrier_peer)
	# NO _ctrl.setup() here — setup() already wired it, and calling it again per
	# rush re-connects every signal it subscribes to. He starts each rush reset,
	# the puck restaged, so a rush does not depend on the one before it.
	_puck.stage_at(start)
	_ctrl.reset_to_crease()
	_shooter.global_position = start
	_shooter.velocity = vel
	_puck.set_carrier(_shooter)
	_puck.global_position = start
	_puck.pickup_locked = false
	_puck.motion_pinned = false
	# Drive the REAL goalie off the bot's live puck position, once per frame.
	# The shooter node stands where the carrier's body is, the puck held off it
	# as his hands have it, so the keeper reads a carrier's puck as in a match.
	duel.goalie_provider = func(team_id: int, puck_pos: Vector3) -> Variant:
		if team_id != 1:
			return null
		var body: Object = duel._skater(carrier_peer)
		_shooter.global_position = body.pos if body != null else puck_pos
		_shooter.velocity = body.vel if body != null else Vector3.ZERO
		_puck.global_position = puck_pos
		_publish_windup(duel)
		_h.step_keeper()
		return _goalie.global_position

	var rec := {"outcome": NO_SHOT, "release": Vector3.INF, "aim": Vector3.INF,
			"loft": -1, "speed": 0.0, "intent": -1,
			"stance": -1, "unset": 0.0, "radius": 0.0,
			"rebound_goal": false, "rebound_held": false, "part": -1,
			"decision": "", "goalie_x": 0.0, "lat_speed": 0.0, "shoot_ev": 0.0,
			"body": Vector3.INF, "goalie_pos": Vector3.INF,
			"release_offset": Vector3.ZERO, "priced": -1.0, "keeper_stance": -1,
			"shooter_speed": 0.0}
	# LATCH THE DECISION, because `duel.step()` consumes the release inside the
	# same call: by the time a new entry appears in `releases` the bot has
	# already stopped carrying, its carrier role has moved on, and
	# `intended_action` reads CARRY again. What fired the shot is the decision
	# standing on the last tick it still had the puck.
	var l_intent: int = -1
	var l_aim: Vector3 = Vector3.INF
	var l_loft: int = -1
	# The hands' error on this release (BotSkillProfile.shot_aim_error_rad).
	var l_err: float = 0.0
	var l_speed: float = 0.0
	var l_pos: Vector3 = start
	var l_stance: int = -1
	var l_unset: float = 0.0
	var l_radius: float = 0.0
	# The three the mode split needs. `l_gx` is where the keeper actually was;
	# `l_lat` is how fast the carrier was crossing (a drive-in has almost none, a
	# flyby is mostly lateral); `l_ev` is what the bot's OWN model said the shot
	# was worth, so predicted and actual conversion can be compared directly.
	var l_gx: float = 0.0
	var l_lat: float = 0.0
	var l_ev: float = 0.0
	# What the compete priced the shot at, raw (the value seam at the winning hold,
	# before any hysteresis or ping), the keeper's stance as the carrier read it,
	# and the shooter's pace: what a calibration of the priced odds needs.
	var l_priced: float = -1.0
	var l_kstance: int = -1
	var l_pace: float = 0.0
	# FIRE FROM THE POINT THE BOT SCORED, NOT FROM ITS BODY.
	# The carrier prices the holds the blade can put the puck in before the
	# press (AIRoleCarrier "Where the shot is held") — the loaded pocket, a reach
	# to either side of the shot line, the snapshot out front — and fires from
	# the best.
	# At point-blank the two flanking holds sit on OPPOSITE sides of a down
	# keeper, so one of them is routinely outside his butterfly coverage while
	# the body is still square in front of him. Firing from the body erases the
	# entire mechanism.
	#
	# The body plus `shoot_now_hold` is that winning point, and the winning hold less
	# the puck's own spot (`_field.holds.origin`) is the pull it represents; the pull
	# being non-zero is what marks a FLANK release as opposed to a straight one.
	var l_blade: Vector3 = start
	var l_gpos: Vector3 = Vector3.INF
	var l_offset: Vector3 = Vector3.ZERO
	for _t: int in int(secs / DT):
		var before: int = duel.releases.size()
		duel.step()
		if duel.releases.size() <= before:
			var s0: Object = duel._skater(carrier_peer)
			var c0: Object = s0.agent._carrier if s0 != null and s0.agent != null else null
			if duel.carrier_id == carrier_peer and c0 != null:
				l_intent = c0.intended_action
				# The latched shot is what fires; the carrier's own pick moves on
				# under it with every re-eval.
				l_aim = _latched_aim(s0.agent, c0)
				l_loft = s0.agent._shot_loft_level
				l_err = s0.agent._committed_aim_error_rad
				l_speed = _committed_pace(s0.agent, c0)
				l_pos = s0.pos
				l_stance = _ctrl.stance()
				l_unset = _ctrl.unset_fraction()
				l_radius = _ctrl.challenge_radius()
				l_gx = _goalie.global_position.x
				l_lat = s0.vel.x   # SIGNED — the mode split needs the direction
				l_ev = s0.agent.debug_shoot_score
				l_priced = c0._phase_shoot_score
				l_kstance = c0._field.keeper_stance
				l_pace = Vector2(s0.vel.x, s0.vel.z).length()
				l_blade = s0.pos + c0.shoot_now_hold
				l_gpos = _goalie.global_position
				l_offset = c0.shoot_now_hold \
						- Vector3(c0._field.holds.origin.x, 0.0, c0._field.holds.origin.y)
			continue
		# GATE ON THE DECISION, NOT ON `intended_action`. The carrier role's
		# `intended_action` still reads CARRY on the tick it fires a shot — the
		# thing that says "I am shooting" is the dispatched decision, which the
		# duel already publishes on the release record. `shot_aim_point` and
		# `shot_loft_level` ARE populated correctly alongside it.
		var decision: String = str(duel.releases[-1].get("decision", ""))
		rec["decision"] = decision
		rec["intent"] = l_intent
		if decision != "SHOOT" or l_aim == Vector3.INF:
			return rec                               # a pass or a dump, not a shot
		rec["release"] = l_pos
		rec["aim"] = l_aim
		rec["loft"] = l_loft
		rec["speed"] = l_speed
		# The keeper's state belongs to the same instant as the release position,
		# so these are the latched ones too — reading them after the step samples
		# a goalie who has already ticked past the shot.
		rec["stance"] = l_stance
		rec["unset"] = l_unset
		rec["radius"] = l_radius
		rec["goalie_x"] = l_gx
		rec["lat_speed"] = l_lat
		rec["shoot_ev"] = l_ev
		rec["body"] = l_pos
		rec["goalie_pos"] = l_gpos
		rec["release_offset"] = l_offset
		rec["priced"] = l_priced
		rec["keeper_stance"] = l_kstance
		rec["shooter_speed"] = l_pace
		rec["release"] = l_blade
		# Fire it through the real release path so the keeper's read resolves
		# off the true shot, then march it against his posed collision.
		var o: int
		if track_rebound:
			o = _h.release_tracking_rebound(l_blade, l_aim, l_loft, l_speed, l_err)
			rec["rebound_goal"] = _h.rebound_goal
			rec["rebound_held"] = _h.rebound_held or _h.rebound_caught
		else:
			o = _h.fire_release_at(l_blade, l_aim, l_loft, l_speed, l_err)
		rec["outcome"] = o
		rec["part"] = _h.last_part
		return rec
	return rec


# Publish the wind-up the goalie is supposed to be able to READ. While the bot
# holds its charge with a shot already chosen, the shooter advertises the shot
# that would fire right now — which is what feeds the pre-lean, the quiet-eye
# prearm and the stale-sample read. Without it the keeper meets every bot shot
# cold, which is the state the existing rush sims leave him in.
func _publish_windup(duel: RefCounted) -> void:
	var sk: Object = duel._skater(carrier_peer)
	if sk == null or sk.agent == null:
		return
	var car: Object = sk.agent._carrier
	var holding: bool = sk.input.shoot_held or sk.input.slap_held
	if not holding or car == null or sk.agent.debug_last_decision != "SHOOT" \
			or not _latched_aim(sk.agent, car).is_finite():
		_shooter.current_shot_state = SkaterStateMachine.State.SKATING_WITH_PUCK
		_shooter.predicted_shot_velocity = Vector3.ZERO
		return
	_shooter.current_shot_state = SkaterStateMachine.State.SLAPPER_CHARGE_WITH_PUCK \
			if sk.input.slap_held else SkaterStateMachine.State.WRISTER_AIM
	_shooter.predicted_shot_velocity = _h.shot_velocity_at(
			sk.blade, _latched_aim(sk.agent, car), sk.agent._shot_loft_level,
			_committed_pace(sk.agent, car), 0.0)


# Where the shot the agent has latched is aimed; the carrier's pick before then.
func _latched_aim(agent: Object, car: Object) -> Vector3:
	return agent._shot_aim_locked if agent._shot_aim_locked.is_finite() \
			else car.shot_aim_point


# The pace the winning shot leaves at: the shooter's wrister top end times the
# share of it the winning hold's load gives.
func _committed_pace(agent: Object, car: Object) -> float:
	return agent._self_wrister_shot_speed * car._shot_sample_share
