extends GutTest

# Calibrates AIArrival.time_to_arrive — the universal ETA every race,
# election, lane, and chase read runs on — against ACTUAL arrival times under
# the real skating physics (SkaterMovementRules.apply_movement at the tick)
# driven by the bot's own steering (SkaterAgentSteering: the velocity-matched
# seek, the pivot brake or its stance cut, and the stance carve).
#
# The contract is two-sided: the estimator IS the arrival time, within
# tolerance, cell by cell — not an optimistic lower bound. If the movement
# tuning drifts (thrust, friction, drag, brake, turn authority, the stance's
# grip and scrape, top speed), cells here fail and the model's terms get
# re-measured — never silently absorbed.
#
# One place is a knife edge rather than a cell: a short cut at speed whose
# point the carve only just makes or only just flies past. A few tenths of a
# metre there decide whether the body arrives on its first pass or loops back
# for it, so that edge is held to a factor rather than the band.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# Pass-through tolerance: the clock's own arrival (ETAs feed contests and races,
# not parking precision).
const ARRIVE_RADIUS_M: float = AIArrival.ARRIVE_CONTACT_M
const TOL_FRAC: float = AIArrival.ERROR_FRAC
const TOL_FLOOR_S: float = AIArrival.ERROR_FLOOR_S
const PEER_ID: int = 1
# Every cell starts here and skates toward -z: open ice, clear of the boards'
# and the creases' repels for the longest cell and the widest loop.
const ORIGIN := Vector3(0.0, 0.0, 12.0)

var _cfg: SkaterMovementRules.MovementConfig
var _steering: SkaterAgentSteering
var _snapshot: WorldSnapshot
var _self_state: SkaterNetworkState
var _input: InputState


func before_each() -> void:
	var ctrl := SkaterController.new()
	_cfg = ctrl.get_movement_config()
	ctrl.free()
	_cfg.puck_carry_speed_multiplier = 1.0
	_steering = SkaterAgentSteering.new()
	_steering.setup(PEER_ID, 0, {PEER_ID: 0})
	_snapshot = WorldSnapshot.new()
	_snapshot.puck_state = PuckNetworkState.new()
	_self_state = SkaterNetworkState.new()
	_snapshot.skater_states[PEER_ID] = _self_state
	_input = InputState.new()


# Measured arrival under the real controller: the bot's steering to a station
# with the velocity match on (the carrier/station steering), its stick dropped
# under a brake as AIController drops it, facing aligned to the thrust (a bot's
# facing tracks its travel in open ice). A lone body on the ice for a clean read.
func _sim_arrival_s(v0: Vector3, target: Vector3) -> float:
	var pos: Vector3 = ORIGIN
	var vel: Vector3 = v0
	var t: float = 0.0
	var upright_lateral_accel: float = GameRules.DEFAULT_SKATER_TURN_ACCEL_M_S2 * _cfg.lateral_grip
	for _i: int in 1800:  # 20 s cap
		var to_t: Vector3 = target - pos
		to_t.y = 0.0
		if to_t.length() <= ARRIVE_RADIUS_M:
			return t
		_self_state.position = pos
		_self_state.velocity = vel
		_steering.steer(_input, _snapshot, pos, target, false,
				GameRules.DEFAULT_SKATER_MAX_SPEED_M_S, Vector3.ZERO, -1, Vector3.ZERO, 0.0,
				Vector3.ZERO, upright_lateral_accel, AIBotMechanics.BLADE_REACH_M)
		var mi: Vector2 = AIBotMechanics.braked_stick(_input.move_vector, _input.brake, vel)
		var facing_y: float = atan2(-mi.x, -mi.y) if mi.length() > 0.001 else 0.0
		vel = SkaterMovementRules.apply_movement(vel, mi, facing_y, false, _input.brake, DT, _cfg,
				SkaterMovementRules.posture_of(_input.stance_held, false))
		pos += vel * DT
		t += DT
	return INF


func _model_s(v0: Vector3, target: Vector3) -> float:
	return AIArrival.time_to_arrive(
			ORIGIN, target, v0,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S,
			GameRules.DEFAULT_SKATER_THRUST_M_S2)


func _cell(speed: float, angle_deg: float, dist: float) -> Array:
	var ang: float = deg_to_rad(angle_deg)
	var v0 := Vector3(sin(ang), 0.0, -cos(ang)) * speed
	var target: Vector3 = ORIGIN + Vector3(0.0, 0.0, -dist)
	var real: float = _sim_arrival_s(v0, target)
	var model: float = _model_s(v0, target)
	gut.p("  v=%.1f  %3.0f°  d=%4.1f:  model %.2fs  real %.2fs" % [
			speed, angle_deg, dist, model, real])
	return [model, real]


func _check_cell(speed: float, angle_deg: float, dist: float) -> void:
	var pair: Array = _cell(speed, angle_deg, dist)
	var tol: float = maxf(pair[1] * TOL_FRAC, TOL_FLOOR_S)
	assert_almost_eq(pair[0], pair[1], tol,
			"v0=%.1f m/s at %.0f° over %.1f m: model %.2fs vs real %.2fs"
			% [speed, angle_deg, dist, pair[0], pair[1]])


func test_standing_starts() -> void:
	# The ramp: a standing start genuinely pays ~0.5 s over dist/top_speed.
	for dist: float in [2.0, 4.0, 8.0, 16.0, 25.0]:
		_check_cell(0.0, 0.0, dist)


func test_full_speed_head_on() -> void:
	# No double-credit: a full-speed closer arrives at dist/top_speed.
	for dist: float in [2.0, 4.0, 8.0, 16.0, 25.0]:
		_check_cell(9.0, 0.0, dist)


func test_half_speed_head_on() -> void:
	for dist: float in [4.0, 8.0, 16.0]:
		_check_cell(4.5, 0.0, dist)


func test_perpendicular_cuts() -> void:
	# The 90° family — the wing-curl read: carved round on the stance's edges,
	# the seek's skid tightening the turn as it bleeds the speed.
	for speed: float in [4.5, 9.0]:
		for dist: float in [4.0, 8.0, 16.0, 25.0]:
			_check_cell(speed, 90.0, dist)


func test_cuts_past_square() -> void:
	# Either side of where the steering stops for a turn instead of cutting it in
	# the stance (AISteering.STANCE_CUT_MAX_ANGLE_DEG off the seek's stick): the
	# clock carves where the bot carves and stops where it stops.
	for cell: Array in [[9.0, 91.0, 6.0], [9.0, 91.0, 14.0], [9.0, 110.0, 14.0],
			[6.0, 91.0, 6.0], [6.0, 100.0, 6.0], [6.0, 100.0, 14.0], [6.0, 120.0, 14.0]]:
		_check_cell(cell[0], cell[1], cell[2])


func test_curl_back() -> void:
	# 135° — part reversal, part cut.
	for dist: float in [4.0, 8.0, 16.0]:
		_check_cell(9.0, 135.0, dist)
	_check_cell(4.5, 135.0, 4.0)


func test_full_reversal() -> void:
	# 180° — the pivot brake: brake out the retreat (giving back the ground
	# lost while braking), then a standing-start pursuit.
	for speed: float in [4.5, 9.0]:
		for dist: float in [4.0, 8.0, 16.0]:
			_check_cell(speed, 180.0, dist)


func test_long_diagonals() -> void:
	# 45° at range.
	_check_cell(4.5, 45.0, 4.0)
	_check_cell(4.5, 45.0, 8.0)
	_check_cell(4.5, 45.0, 16.0)
	_check_cell(9.0, 45.0, 16.0)
	_check_cell(9.0, 45.0, 25.0)


func test_short_fast_diagonal_cuts() -> void:
	# Short cuts at speed, both sides of the carve's reach: the cells the carve
	# makes on its first pass, and those whose point it flies past and loops
	# back for (9 m/s at 45° inside ~4 m, 10 m/s inside ~5 m).
	for cell: Array in [[9.0, 45.0, 3.0], [9.0, 45.0, 3.5], [9.0, 45.0, 6.0],
			[9.0, 45.0, 8.0], [9.0, 30.0, 4.5], [9.0, 30.0, 6.0], [9.0, 60.0, 3.0],
			[9.0, 60.0, 6.0], [7.5, 45.0, 4.0], [7.5, 60.0, 4.0], [6.0, 45.0, 3.0],
			[10.0, 45.0, 3.5], [10.0, 45.0, 6.0]]:
		_check_cell(cell[0], cell[1], cell[2])


func test_miss_loop_edge_stays_within_a_factor_of_two() -> void:
	# The knife edge between a cut the carve makes and one it loops back for
	# (see header): either side may be read as the other, by no more than the
	# loop costs over the catch.
	for cell: Array in [[9.0, 45.0, 4.0], [9.0, 45.0, 4.5]]:
		var pair: Array = _cell(cell[0], cell[1], cell[2])
		assert_between(pair[0], pair[1] * 0.5, pair[1] * 2.0,
				"v0=%.1f m/s at %.0f° over %.1f m: model %.2fs vs real %.2fs"
				% [cell[0], cell[1], cell[2], pair[0], pair[1]])


func test_a_point_the_carve_flies_past_costs_the_loop() -> void:
	# Not monotone in distance: at speed, a point inside the carve's curl is
	# reached later than one further out on the same bearing.
	var v0 := Vector3(sin(PI / 4.0), 0.0, -cos(PI / 4.0)) * 9.0
	var near: float = _model_s(v0, ORIGIN + Vector3(0.0, 0.0, -3.0))
	var far: float = _model_s(v0, ORIGIN + Vector3(0.0, 0.0, -8.0))
	assert_gt(near, far, "the point flown past is the slower one")


func test_a_point_the_travel_passes_within_contact_of_needs_no_loop() -> void:
	# A metre ahead at 20° off 9 m/s the travel line passes within contact: the
	# body is on it at once (the sim) and the clock must not price the loop a
	# point it flies wide of costs.
	var v0 := Vector3(sin(PI / 9.0), 0.0, -cos(PI / 9.0)) * 9.0
	var passed: float = _model_s(v0, ORIGIN + Vector3(0.0, 0.0, -1.0))
	var looped: float = _model_s(Vector3(sin(PI / 4.0), 0.0, -cos(PI / 4.0)) * 9.0,
			ORIGIN + Vector3(0.0, 0.0, -1.0))
	assert_lt(passed * 2.0, looped, "passed within contact %.2fs vs looped for %.2fs"
			% [passed, looped])
	assert_lt(_sim_arrival_s(v0, ORIGIN + Vector3(0.0, 0.0, -1.0)) * 2.0,
			_sim_arrival_s(Vector3(sin(PI / 4.0), 0.0, -cos(PI / 4.0)) * 9.0,
					ORIGIN + Vector3(0.0, 0.0, -1.0)),
			"and the body agrees")


func test_momentum_direction_ordering() -> void:
	# Direction is priced correctly whatever the calibration details.
	var dest: Vector3 = ORIGIN + Vector3(0.0, 0.0, -8.0)
	var aligned: float = _model_s(Vector3(0, 0, -6), dest)
	var rest: float = _model_s(Vector3.ZERO, dest)
	var perp: float = _model_s(Vector3(6, 0, 0), dest)
	var away: float = _model_s(Vector3(0, 0, 6), dest)
	assert_lt(aligned, rest, "momentum toward the target beats rest")
	assert_lt(rest, away, "rest beats momentum pointed away")
	assert_lt(perp, away, "a cut beats a full reversal")


# ── Net-aware routing (breakout plan Phase D iteration 2) ────────────────────
# A route whose straight line crosses a cage prices the real detour; open ice
# is bit-identical to the direct model.

func test_open_ice_route_is_exactly_the_direct_model() -> void:
	var t_pub: float = AIArrival.time_to_arrive(
			Vector3(-5, 0, 3), Vector3(6, 0, -8), Vector3(2, 0, 1))
	var t_dir: float = AIArrival._time_to_arrive_direct(
			Vector3(-5, 0, 3), Vector3(6, 0, -8), Vector3(2, 0, 1))
	assert_eq(t_pub, t_dir, "open ice never pays the net gate")


func test_cross_cage_route_costs_more_than_the_straight_fiction() -> void:
	# Front of the net to behind it, straight through the cage: the honest
	# route rounds a post and must cost strictly more than the fiction.
	var from := Vector3(2.0, 0, GameRules.GOAL_LINE_Z - 2.15)
	var dest := Vector3(-1.5, 0, GameRules.GOAL_LINE_Z + 1.75)
	var t: float = AIArrival.time_to_arrive(from, dest, Vector3.ZERO)
	var fiction: float = AIArrival._time_to_arrive_direct(
			from, dest, Vector3.ZERO)
	assert_gt(t, fiction, "you cannot skate through the cage")
	# ...but by a detour, not a catastrophe (the corner waypoint is near).
	assert_lt(t, fiction + 1.5, "the detour is the post corner, not a lap")


func test_behind_net_traverse_prices_the_alley() -> void:
	# Both endpoints in the behind-net alley: the honest route is the tiny
	# dip through the alley's center, not a trip around a post.
	var from := Vector3(2.0, 0, GameRules.GOAL_LINE_Z + 1.35)
	var dest := Vector3(-2.0, 0, GameRules.GOAL_LINE_Z + 1.35)
	var t: float = AIArrival.time_to_arrive(from, dest, Vector3.ZERO)
	var fiction: float = AIArrival._time_to_arrive_direct(
			from, dest, Vector3.ZERO)
	assert_lt(t, fiction + 0.6,
			"a 4 m behind-net skate routes through the alley, not around the world")


const _LEAGUE_SPEED: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
const _LEAGUE_ACCEL: float = GameRules.DEFAULT_SKATER_THRUST_M_S2


# The points a skater steering by cage_waypoint goes through from `from` to
# `dest`, as the carry search and the chase use it: the waypoint while the
# straight line is blocked, then `dest`.
func _skated_route(from: Vector3, dest: Vector3) -> Array[Vector3]:
	var route: Array[Vector3] = [from]
	for _hop: int in 4:
		var at: Vector3 = route[-1]
		var next: Vector3 = dest
		if AINetObstacle.carry_path_blocked_by_net(at, dest):
			next = AIArrival.cage_waypoint(at, dest, Vector3.ZERO, _LEAGUE_SPEED, _LEAGUE_ACCEL)
			if next.distance_to(at) < 0.01:
				next = dest
		route.append(next)
		if next == dest:
			break
	return route


func test_no_leg_of_a_route_round_the_cage_runs_through_it() -> void:
	# The front lip is the shortest waypoint on paper, and from behind the cage
	# the leg to it is through the net; square behind it, close in, so is the
	# straight leg to either post.
	for end: float in [-1.0, 1.0]:
		for x: float in [-3.0, -1.0, 0.0, 0.4, 2.5]:
			for behind_m: float in [0.6, 0.9, 1.4, 2.4]:
				var back := Vector3(x, 0, end * (GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH
						+ behind_m))
				for front_x: float in [-2.0, 0.0, 2.0]:
					var front := Vector3(front_x, 0, end * (GameRules.GOAL_LINE_Z - 1.6))
					for ends: Array in [[back, front], [front, back]]:
						var route: Array[Vector3] = _skated_route(ends[0], ends[1])
						assert_eq(route[-1], ends[1], "%s never gets there" % [route])
						for i: int in route.size() - 1:
							assert_false(
									AINetObstacle.pass_lane_blocked_by_net(route[i], route[i + 1]),
									"%s: leg %d is through the frame" % [route, i])


func test_square_behind_the_cage_the_way_out_is_the_post_on_that_side() -> void:
	# Half a metre right of centre and a stride behind the frame, to the left
	# post's front: the straight leg to the left post clips the back corner by
	# centimetres, and the right post is the long way round.
	var from := Vector3(0.4, 0, GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH + 0.9)
	var dest := Vector3(-1.8, 0, GameRules.GOAL_LINE_Z - 0.7)
	var wp: Vector3 = AIArrival.cage_waypoint(from, dest, Vector3.ZERO, _LEAGUE_SPEED,
			_LEAGUE_ACCEL)
	assert_lt(wp.x, -GameRules.NET_BACK_HALF_WIDTH, "round the left of the cage")
	assert_gt(wp.z, GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH, "by its back corner first")


func test_from_behind_the_cage_the_way_to_its_front_is_round_a_post() -> void:
	var from := Vector3(-1.0, 0, GameRules.GOAL_LINE_Z + GameRules.NET_DEPTH + 1.4)
	var dest := Vector3(0.0, 0, GameRules.GOAL_LINE_Z - 1.6)
	var t: float = AIArrival.time_to_arrive(from, dest, Vector3.ZERO)
	var by_the_post: float = AIArrival._time_via(from, AIArrival.post_waypoint(-1.0, 1.0),
			dest, Vector3.ZERO, AIArrival.SKATER_REF_SPEED_M_S,
			AIArrival.SHED_ACCEL_DEFAULT_M_S2, 1.0)
	assert_almost_eq(t, by_the_post, 0.001, "the near post is the quickest way there is")


func test_retrieval_race_read_is_now_net_honest() -> void:
	# The harness-caught bug: a defender in FRONT of his net racing an
	# attacker to a puck BEHIND it. Straight-line the defender is much
	# closer; net-aware, his route rounds the cage. The race read must
	# price the real routes (the attacker's line from the side is clean).
	var states: Dictionary = {}
	var d := SkaterNetworkState.new()
	d.position = Vector3(0.0, 0, 24.0)      # net-front, 4.4 m from the puck
	states[1] = d
	var a := SkaterNetworkState.new()
	a.position = Vector3(9.0, 0, 28.2)      # side wall, 7 m, clean line
	a.velocity = Vector3(-6.0, 0, 0)
	states[2] = a
	var puck := Vector3(2.0, 0, 28.3)
	var t_defender: float = AILoosePuckChase.best_intercept_time(
			states, [1], puck, Vector3.ZERO)
	var t_attacker: float = AILoosePuckChase.best_intercept_time(
			states, [2], puck, Vector3.ZERO)
	assert_gt(t_defender, t_attacker,
			"the cage-rounding defender honestly loses this race")


# ── Lateral grip: planning matches the gripped body ──────────────────────────
# The movement core turns on edge grip (MovementConfig.lateral_grip) and the
# ETA's carve reads the same quantity. This pins the match: for a hard 90° redirect
# at speed, the LOW-grip body genuinely arrives later in the real sim, and
# the grip-aware model tracks the gripped sim within the suite's band.

func test_low_grip_redirect_model_tracks_gripped_sim() -> void:
	var v0 := Vector3(8.0, 0.0, 0.0)                          # flying +X
	var target: Vector3 = ORIGIN + Vector3(0.0, 0.0, -14.0)   # hard 90° redirect
	_cfg.lateral_grip = 0.85
	var sim_gripped: float = _sim_arrival_s(v0, target)
	_cfg.lateral_grip = 1.0
	var sim_neutral: float = _sim_arrival_s(v0, target)
	assert_gt(sim_gripped, sim_neutral,
			"the low-grip body really does arrive later on a redirect")
	var model_gripped: float = AIArrival.time_to_arrive(
			ORIGIN, target, v0,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S,
			GameRules.DEFAULT_SKATER_THRUST_M_S2, 0.85)
	var model_neutral: float = AIArrival.time_to_arrive(
			ORIGIN, target, v0,
			GameRules.DEFAULT_SKATER_MAX_SPEED_M_S,
			GameRules.DEFAULT_SKATER_THRUST_M_S2, 1.0)
	assert_gt(model_gripped, model_neutral,
			"the model prices the same redirect penalty")
	var tol: float = maxf(sim_gripped * TOL_FRAC, TOL_FLOOR_S)
	assert_almost_eq(model_gripped, sim_gripped, tol,
			"grip-aware model tracks the gripped sim within the band")


# ── The first carve as a query ────────────────────────────────────────────────
# AIArrival.first_carve hands a reader the carve the clock prices. Skated on from
# its exit at its velocity, the clock adds up to its own read of the whole trip.

func test_the_first_carve_is_the_clocks_own() -> void:
	var carve := AIArrival.Carve.new()
	var carved: int = 0
	for speed: float in [4.5, 7.5, 9.0]:
		for angle_deg: float in [30.0, 45.0, 60.0, 90.0]:
			for dist: float in [10.0, 16.0, 25.0]:
				var ang: float = deg_to_rad(angle_deg)
				var v0 := Vector3(sin(ang), 0.0, -cos(ang)) * speed
				var target: Vector3 = ORIGIN + Vector3(0.0, 0.0, -dist)
				var whole: float = AIArrival._time_to_arrive_direct(ORIGIN, target, v0)
				if not AIArrival.first_carve(carve, ORIGIN, target, v0):
					assert_eq(carve.exit_pos, ORIGIN, "no carve leaves him where he is")
					assert_eq(carve.time, 0.0, "at no time")
					continue
				carved += 1
				var on: float = carve.time + AIArrival._time_to_arrive_direct(carve.exit_pos,
						target, carve.exit_vel)
				assert_almost_eq(on, whole, 0.0005,
						"v0=%.1f at %.0f° over %.0f m: carve then on %.4fs, whole %.4fs" % [
						speed, angle_deg, dist, on, whole])
	assert_gt(carved, 20, "the sweep carves")
