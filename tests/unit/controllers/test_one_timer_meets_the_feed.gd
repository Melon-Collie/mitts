extends GutTest

# A whole one-timer on the host's own machine: a real skater, puck and puck
# drive, the button let go early, on the beat and late against a hard feed. The
# puck is struck where it is — it never moves further in a tick than it was
# flying — and by a blade that is there.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const State = SkaterStateMachine.State
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const FEED_M_S: float = 20.0
# Ticks from the feed leaving to its reaching the strike spot.
const FLIGHT: int = 30


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


class Outcome:
	var fired: bool = false
	var caught: bool = false
	# The furthest the puck went in a tick, up to and through the tick it was shot.
	var worst_jump: float = 0.0
	var blade_gap: float = INF
	var shot_speed: float = 0.0


var _skater: Skater = null
var _puck: Puck = null
var _controller: SkaterController = null
var _drive: PuckController = null
var _input: InputState = null
var _out: Outcome = null


func before_each() -> void:
	_puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(_skater)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 10.0)
	var state := StubGameState.new()
	add_child_autofree(state)
	_controller = SkaterController.new()
	add_child_autofree(_controller)
	_controller.setup(_skater, _puck, state)
	_controller.set_process(false)
	_controller.set_physics_process(false)
	_drive = PuckController.new()
	add_child_autofree(_drive)
	_drive.setup(_puck, true)
	_drive.set_process(false)
	_drive.set_physics_process(false)
	_drive.set_team_id_by_skater({_skater: 0})
	_drive.set_skater_getter(func() -> Array[Skater]: return [_skater])
	_drive.set_peer_id_resolver(func(_s: Skater) -> int: return 2)
	_drive.puck_picked_up_by.connect(
			func(_p: int, _s: int, feed: Vector2) -> void:
				_out.caught = true
				_controller.on_puck_picked_up_network(0, feed))
	_controller.one_timer_trap_requested.connect(
			func(position: Vector3) -> void:
				_puck.set_puck_position(position)
				_puck.set_puck_velocity(_skater.velocity))
	_controller.one_timer_release_requested.connect(_on_shot)
	_input = InputState.new()
	_out = Outcome.new()
	_stage_puck(Vector3(20.0, _puck.ice_height, 20.0), Vector3.ZERO)


func _on_shot(direction: Vector3, power: float) -> void:
	_out.fired = true
	_out.shot_speed = power
	var from: Vector3 = _puck.global_position
	_puck.set_carrier(_skater)
	_puck.release(direction, power)
	_out.worst_jump = maxf(_out.worst_jump, _flat(_puck.global_position, from))


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _stage_puck(at: Vector3, velocity: Vector3) -> void:
	_puck.set_puck_position(at)
	_puck.set_puck_velocity(velocity)
	_drive._prev_puck_pos = at


func _tick(held: bool, pressed: bool = false) -> void:
	_input.delta = DT
	_input.host_timestamp += DT
	_input.mouse_world_pos = _skater.global_position + Vector3(0.0, 0.0, -22.0)
	_input.slap_held = held
	_input.slap_pressed = pressed
	_controller._process_input(_input, DT)
	_skater._physics_process(DT)
	_puck._physics_process(DT)
	_drive._physics_process(DT)


# Wound up and set, the button let go `beat` ticks after the feed reaches a spot
# `wide` metres off the strike spot's centre.
func _one_time(beat: int, wide: float = 0.0) -> Outcome:
	before_each()
	_tick(true, true)
	for _i: int in 70:
		_tick(true)
	var spot: Vector3 = _skater.get_slapper_zone_global_position()
	var facing: Vector2 = _controller._pose.facing
	var dir := Vector3(-facing.x * 0.7, 0.0, 0.7).normalized()
	var aside := Vector3(-dir.z, 0.0, dir.x) * wide
	_stage_puck(Vector3(spot.x, _puck.ice_height, spot.z) + aside
			- dir * FEED_M_S * DT * FLIGHT, dir * FEED_M_S)
	for i: int in FLIGHT + beat + 30:
		var before: Vector3 = _puck.global_position
		var shot_before: bool = _out.fired
		_tick(i < FLIGHT + beat)
		if _out.fired:
			if not shot_before:
				var pin: Vector3 = _skater.get_carry_target_global()
				pin.y = _puck.ice_height
				_out.blade_gap = pin.distance_to(_skater.get_blade_contact_global())
			break
		_out.worst_jump = maxf(_out.worst_jump, _flat(_puck.global_position, before))
	return _out


func test_the_puck_is_struck_where_it_is() -> void:
	var a_tick: float = FEED_M_S * DT
	for beat: int in [-16, -10, -6, -2, 0, 3]:
		var o: Outcome = _one_time(beat)
		assert_true(o.fired, "%+d ticks: fired" % beat)
		assert_false(o.caught, "%+d ticks: the swing takes it, not a catch" % beat)
		assert_lt(o.worst_jump, a_tick * 1.1, "%+d ticks: the puck never jumps" % beat)


func test_the_blade_is_on_the_puck_as_it_leaves() -> void:
	for beat: int in [-16, -10, -2, 0]:
		var o: Outcome = _one_time(beat)
		assert_lt(o.blade_gap, _skater.blade_length + GameRules.PUCK_COLLISION_RADIUS,
				"%+d ticks: %.2f m off" % [beat, o.blade_gap])


func test_a_swing_on_time_hits_harder_than_a_late_one() -> void:
	var on_time: float = _one_time(-10).shot_speed
	assert_gt(on_time, _one_time(3).shot_speed)


func test_a_feed_missed_by_the_circle_goes_by() -> void:
	var o: Outcome = _one_time(-8, _controller.slapper_zone_radius * 1.4)
	assert_false(o.fired)
	assert_lt(o.worst_jump, FEED_M_S * DT * 1.1)


# ── Waiting on it: turning and walking ────────────────────────────────────────

func _wait_set() -> void:
	_tick(true, true)
	for _i: int in 70:
		_tick(true)


func test_an_aim_past_the_arc_brings_the_feet_round_slowly() -> void:
	_wait_set()
	var line: Vector2 = _controller._aiming.slapper_stance_line
	_input.bot_slapper_aim_dir = Vector3(line.x, 0.0, line.y).rotated(Vector3.UP, deg_to_rad(80.0))
	var ticks: int = 45
	for _i: int in ticks:
		_tick(true)
	var turned: float = rad_to_deg(absf(line.angle_to(_controller._aiming.slapper_stance_line)))
	assert_almost_eq(turned, _controller.one_timer_stance_turn_deg_s * ticks * DT, 0.5)


func test_an_aim_inside_the_arc_leaves_the_feet_alone() -> void:
	_wait_set()
	var line: Vector2 = _controller._aiming.slapper_stance_line
	_input.bot_slapper_aim_dir = Vector3(line.x, 0.0, line.y).rotated(
			Vector3.UP, deg_to_rad(_controller.slapper_aim_arc_deg * 0.8))
	for _i: int in 45:
		_tick(true)
	assert_almost_eq(line.angle_to(_controller._aiming.slapper_stance_line), 0.0, 0.001)


# The stick as LocalController shapes it for a player waiting on a feed.
func _walk(stick: Vector2, ticks: int) -> void:
	var shaper := ShuffleStepShaper.new()
	for _i: int in ticks:
		_input.move_vector = stick
		_input.brake = false
		shaper.shape(_input, _skater.velocity, _controller.shuffle_step_distance,
				_controller.stop_decel, true)
		_tick(true)


func test_he_walks_from_a_stand_with_only_the_stick() -> void:
	_wait_set()
	_walk(Vector2(1.0, 0.0), 45)
	assert_almost_eq(_skater.velocity.x, _controller._movement_config().shuffle_speed, 0.1)


func test_a_glide_eases_round_into_the_walk() -> void:
	_wait_set()
	_skater.velocity = Vector3(0.0, 0.0, -6.0)
	_walk(Vector2(1.0, 0.0), 5)
	assert_lt(_skater.velocity.z, -4.0, "no full stop first")
	_walk(Vector2(1.0, 0.0), 160)
	assert_almost_eq(_skater.velocity.x, _controller._movement_config().shuffle_speed, 0.1)
	assert_almost_eq(_skater.velocity.z, 0.0, 0.2)


func test_a_stick_along_the_glide_keeps_it() -> void:
	_wait_set()
	_skater.velocity = Vector3(0.0, 0.0, -6.0)
	_walk(Vector2.ZERO, 30)
	var coasted: float = _skater.velocity.length()
	_skater.velocity = Vector3(0.0, 0.0, -6.0)
	_walk(Vector2(0.0, -1.0), 30)
	assert_almost_eq(_skater.velocity.length(), coasted, 0.05)


# A puck held up on its way (a hop, a board, a client's picture of it catching
# up) is not where the button read it going: the stick waits for it.
func test_the_swing_waits_for_a_feed_that_slows() -> void:
	_one_time_slowed()
	assert_true(_out.fired, "the blade still meets it")
	assert_lt(_out.worst_jump, FEED_M_S * DT + 0.05, "where it is")


func _one_time_slowed() -> void:
	before_each()
	_tick(true, true)
	for _i: int in 70:
		_tick(true)
	var spot: Vector3 = _skater.get_slapper_zone_global_position()
	var facing: Vector2 = _controller._pose.facing
	var dir := Vector3(-facing.x * 0.7, 0.0, 0.7).normalized()
	_stage_puck(Vector3(spot.x, _puck.ice_height, spot.z) - dir * FEED_M_S * DT * FLIGHT,
			dir * FEED_M_S)
	for i: int in FLIGHT + 40:
		var before: Vector3 = _puck.global_position
		_tick(i < FLIGHT - 9)
		if i == FLIGHT - 8:
			_puck.set_puck_velocity(dir * FEED_M_S * 0.5)
		if _out.fired:
			break
		_out.worst_jump = maxf(_out.worst_jump, _flat(_puck.global_position, before))
