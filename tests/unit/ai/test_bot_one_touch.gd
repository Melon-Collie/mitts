extends GutTest

# The bot's one-touch (SkaterAgentOneTouch) through the real controller and the
# host's touch detection: with a forechecker on the puck he swings through a
# feed and sends it up the wall, and with nobody near he catches it.

const DT: float = 1.0 / 90.0
const SELF_ID := 1
const OPP_ID := 11
const BLADE_SPEED: float = AISkaterCaps.LEAGUE_BLADE_SPEED_M_S
# Team 0 defends +z: the skater stands in his own end.
const OWN_DIR: float = 1.0
const STAND := Vector3(3.0, 0.0, 18.0)
# A forechecker a stride off, on the middle's side of him.
const PRESSER := STAND + Vector3(-1.5, 0.0, -1.0)


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func allows_blade_aim_during_lock() -> bool:
		return false

	func is_in_goal_celebration() -> bool:
		return false


var _puck: Puck = null
var _skater: Skater = null
var _ctrl: AIController = null
var _pc: PuckController = null
var _input := InputState.new()
var _touch := SkaterAgentOneTouch.new()
var _team_map := {SELF_ID: 0, OPP_ID: 1}
var _cursor: Vector3 = Vector3.ZERO
var _struck: bool = false


func before_each() -> void:
	_puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_puck.set_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = STAND
	_skater.set_physics_process(false)
	_skater.set_process(false)
	_ctrl = AIController.new()
	add_child_autofree(_ctrl)
	_ctrl.setup(_skater, _puck, state)
	_skater.capture_prev_blade_contact()
	_pc = PuckController.new()
	add_child_autofree(_pc)
	_pc.set_physics_process(false)
	_pc.set_process(false)
	_pc.setup(_puck, true)
	_pc.set_team_id_by_skater({_skater: 0})
	_pc.set_skater_getter(func() -> Array: return [_skater])
	_pc.set_peer_id_resolver(func(_s: Skater) -> int: return SELF_ID)
	_touch = SkaterAgentOneTouch.new()
	_touch.setup(SELF_ID, 0, _team_map, {})
	_input = InputState.new()
	_input.delta = DT
	_cursor = _skater.get_blade_contact_global()
	_struck = false


func _snapshot(opp_at: Vector3) -> WorldSnapshot:
	var s := WorldSnapshot.new()
	s.puck_state = PuckNetworkState.new()
	s.puck_state.position = _puck.get_puck_position()
	s.puck_state.velocity = _puck.get_puck_velocity()
	s.puck_state.carrier_peer_id = -1
	s.real_puck_carrier_peer_id = -1 if _puck.carrier == null else SELF_ID
	var me := SkaterNetworkState.new()
	me.position = _skater.global_position
	me.velocity = _skater.velocity
	s.skater_states[SELF_ID] = me
	var opp := SkaterNetworkState.new()
	opp.position = opp_at
	s.skater_states[OPP_ID] = opp
	return s


# A feed slid at his blade from up the ice with `opp_at` where the forechecker
# stands; plays until the puck is caught, struck or gone by.
func _play_a_feed(opp_at: Vector3) -> void:
	var blade: Vector3 = _skater.get_blade_contact_global()
	var from := Vector3(blade.x, _puck.ice_height, blade.z - 5.0)
	_puck.set_puck_position(from)
	_puck.set_puck_velocity(Vector3(0.0, 0.0, 8.0))
	var reach: float = Vector2(blade.x - STAND.x, blade.z - STAND.z).length() + 0.2
	for i: int in 120:
		_touch.update(_snapshot(opp_at), true, OWN_DIR, reach, BLADE_SPEED, 0.05, DT)
		var want: Vector3 = _touch.blade_target if _touch.swinging else _cursor
		_cursor = _cursor.move_toward(Vector3(want.x, _cursor.y, want.z), BLADE_SPEED * DT)
		_input.mouse_world_pos = _cursor
		_input.shoot_held = false
		_input.shoot_pressed = false
		_touch.apply(_input)
		_skater.capture_prev_blade_contact()
		var blade_was: Vector3 = _skater.get_blade_contact_global()
		_ctrl._process_input(_input, DT)
		# Skater._physics_process is off: the swing's smoothing is done here.
		var blade_vel: Vector3 = (_skater.get_blade_contact_global() - blade_was) / DT
		_skater.swing_velocity = _skater.swing_velocity.lerp(
				Vector3(blade_vel.x, 0.0, blade_vel.z), 1.0 - exp(-DT / Skater.SWING_SMOOTH_S))
		var before: Vector3 = _puck.get_puck_position()
		_puck.set_puck_position(before + _puck.get_puck_velocity() * DT)
		_pc._prev_puck_pos = before
		_pc._check_interactions()
		if _puck.carrier != null or _puck.is_on_cooldown(_skater):
			_struck = _puck.carrier == null
			return


func test_with_a_forechecker_on_it_he_strikes_it_up_the_wall() -> void:
	_play_a_feed(PRESSER)
	assert_true(_struck, "the blade met the puck")
	assert_null(_puck.carrier, "struck, not caught")
	var out: Vector3 = _puck.get_puck_velocity()
	assert_lt(out.z, -2.0, "up the ice, away from his own net")
	assert_gt(out.x, 0.0, "toward the wall on his side")
	assert_gt(out.length(), 8.0, "harder than it came")


# A generator whose first draw of ±1 is at least `least` (signed as `least` is),
# rewound to it.
func _rng_drawing(least: float) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	for seed_value: int in range(1, 200):
		rng.seed = seed_value
		var before: int = rng.state
		var draw: float = rng.randf_range(-1.0, 1.0)
		if (least > 0.0 and draw >= least) or (least < 0.0 and draw <= least):
			rng.state = before
			return rng
	return rng


# A feed sliding at his blade, read by `touch` tick by tick with nothing
# played: the tick its sweep starts on, -1 if it never does.
func _sweep_starts_on(touch: SkaterAgentOneTouch) -> int:
	var blade: Vector3 = _skater.get_blade_contact_global()
	var reach: float = Vector2(blade.x - STAND.x, blade.z - STAND.z).length() + 0.2
	for i: int in 120:
		_puck.set_puck_position(Vector3(blade.x, _puck.ice_height, blade.z - 5.0 + 8.0 * DT * i))
		_puck.set_puck_velocity(Vector3(0.0, 0.0, 8.0))
		touch.update(_snapshot(PRESSER), true, OWN_DIR, reach, BLADE_SPEED, 0.05, DT)
		if touch._sweeping:
			return i
	return -1


func test_his_aim_error_turns_the_swings_line() -> void:
	var budget: float = 0.4
	var rng: RandomNumberGenerator = _rng_drawing(0.6)
	var before: int = rng.state
	var turn: float = rng.randf_range(-1.0, 1.0) * budget
	rng.state = before
	var rough := SkaterAgentOneTouch.new()
	rough.setup(SELF_ID, 0, _team_map, {})
	rough.set_hands(rng, budget, 0.0)
	assert_gt(_sweep_starts_on(_touch), -1)
	assert_gt(_sweep_starts_on(rough), -1)
	assert_almost_eq(rough._line.signed_angle_to(_touch._line, Vector3.DOWN), turn, 0.001)
	assert_almost_eq(rough._line.length(), 1.0, 0.001)


func test_his_timing_error_starts_the_sweep_late() -> void:
	var budget: float = 0.05
	var rng: RandomNumberGenerator = _rng_drawing(0.8)
	var before: int = rng.state
	var late_s: float = rng.randf_range(-1.0, 1.0) * budget
	rng.state = before
	var rough := SkaterAgentOneTouch.new()
	rough.setup(SELF_ID, 0, _team_map, {})
	rough.set_hands(rng, 0.0, budget)
	var on_time: int = _sweep_starts_on(_touch)
	var late: int = _sweep_starts_on(rough)
	assert_gt(on_time, -1)
	assert_almost_eq(float(late - on_time), late_s / DT, 1.5,
			"the feed is that much farther on when the blade comes through")


func test_no_error_draws_nothing() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	var state: int = rng.state
	_touch.set_hands(rng, 0.0, 0.0)
	_play_a_feed(PRESSER)
	assert_true(_struck)
	assert_eq(rng.state, state)


func test_the_swing_is_timed_on_the_touch_the_host_judges() -> void:
	assert_eq(SkaterAgentOneTouch.TOUCH_M, PuckController.PICKUP_RADIUS)
	assert_eq(SkaterAgentOneTouch.REACH_UP_M, PuckController.HIT_REACH_UP_M)


# A puck hopping at `up` m/s, sliding at his blade from up the ice.
func _hopping_at_him(up: float) -> void:
	var blade: Vector3 = _skater.get_blade_contact_global()
	_puck.set_puck_position(Vector3(blade.x, _puck.ice_height, blade.z - 2.0))
	_puck.set_puck_velocity(Vector3(0.0, up, 8.0))


func _commits_on(opp_at: Vector3) -> bool:
	_touch.update(_snapshot(opp_at), true, OWN_DIR, 1.6, BLADE_SPEED, 0.05, DT)
	return _touch.swinging


func test_he_swings_at_a_puck_hopping_over_his_blade() -> void:
	_hopping_at_him(1.6)
	assert_true(_commits_on(PRESSER))


func test_he_does_not_swing_under_one_past_his_reach() -> void:
	_hopping_at_him(3.5)
	assert_false(_commits_on(PRESSER))


func test_a_man_late_to_a_flat_puck_is_in_time_for_one_he_would_fumble() -> void:
	# Close enough to get there while he waits for it to settle, not before he
	# could catch a flat one and move it.
	var opp: Vector3 = Vector3.INF
	for off: float in range(20, 90):
		var at: Vector3 = STAND + Vector3(-0.1 * off, 0.0, -1.0)
		_touch.reset()
		_hopping_at_him(0.0)
		if not _commits_on(at):
			opp = at
			break
	assert_true(opp.is_finite())
	_touch.reset()
	_hopping_at_him(1.6)
	assert_true(_commits_on(opp))


func test_with_nobody_near_he_catches_it() -> void:
	_play_a_feed(STAND + Vector3(-9.0, 0.0, -14.0))
	assert_eq(_puck.carrier, _skater)
	assert_false(_touch.swinging)


func test_the_button_comes_up_after_the_swing() -> void:
	_play_a_feed(PRESSER)
	var away: WorldSnapshot = _snapshot(PRESSER)
	for i: int in 30:
		_touch.update(away, true, OWN_DIR, 1.6, BLADE_SPEED, 0.05, DT)
	assert_false(_touch.swinging)
	_input.shoot_held = false
	_touch.apply(_input)
	assert_false(_input.shoot_held)
