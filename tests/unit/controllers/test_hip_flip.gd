extends GutTest

# The hip flip (FacingRules.step_flip) driven through the live controller:
# travel is up-ice (AHEAD), held at a set speed.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const AHEAD := Vector3(0.0, 0.0, -1.0)
const LEFT := Vector3(-1.0, 0.0, 0.0)
const T0: float = 10.0
const BEHIND := Vector3(0.0, 0.0, 1.0)


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


var _skater: Skater = null
var _controller: SkaterController = null
var _puck: Puck = null


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.global_position = Vector3(40.0, 0.0, 40.0)
	_puck = puck
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	_controller = SkaterController.new()
	add_child_autofree(_controller)
	_controller.setup(_skater, puck, state)
	_controller.set_process(false)
	_controller.set_physics_process(false)
	_controller._pose.facing = Vector2(0.0, -1.0)
	_skater.set_facing(Vector2(0.0, -1.0))


# Runs `ticks` ticks skating along `travel` at `speed` with the cursor 6 m out
# along `cursor`, holding the velocity so friction doesn't bleed it.
func _skate(travel: Vector3, speed: float, cursor: Vector3, ticks: int,
		move: Vector2 = Vector2.ZERO, stance: bool = false) -> void:
	for _i: int in ticks:
		_skater.velocity = travel * speed
		var input := InputState.new()
		input.move_vector = move
		input.stance_held = stance
		input.mouse_world_pos = _skater.global_position + cursor * 6.0
		input.mouse_world_pos.y = 0.0
		input.delta = DT
		_controller._process_input(input, DT)


func _facing_off(dir: Vector3) -> float:
	return rad_to_deg(absf(_skater.get_facing().angle_to(Vector2(dir.x, dir.z))))


func _face(dir: Vector3) -> void:
	_controller._pose.facing = Vector2(dir.x, dir.z)
	_skater.set_facing(Vector2(dir.x, dir.z))


# `deg` round from `from`, + toward the forehand of a skater facing it.
func _round(from: Vector3, deg: float) -> Vector3:
	var d: Vector2 = Vector2(from.x, from.z).rotated(
			deg_to_rad(deg) * FacingRules.forehand_sign(_skater.is_left_handed))
	return Vector3(d.x, 0.0, d.y)


func _press(speed: float, cursor: Vector3, brake: bool = false) -> void:
	_skater.velocity = AHEAD * speed
	var input := InputState.new()
	input.hip_flip_pressed = true
	input.brake = brake
	input.mouse_world_pos = _skater.global_position + cursor * 6.0
	input.mouse_world_pos.y = 0.0
	input.delta = DT
	_controller._process_input(input, DT)


func _carry() -> void:
	_puck.set_carrier(_skater)
	_controller.on_puck_picked_up_network()


func test_a_press_turns_him_onto_the_other_line_and_he_stays() -> void:
	for lefty: bool in [true, false]:
		_skater.is_left_handed = lefty
		for from: Vector3 in [AHEAD, BEHIND]:
			for deg: float in [-150.0, -90.0, -35.0, 35.0, 90.0, 150.0]:
				# Near and far cursors: a blade placed, and a look.
				for near: float in [0.22, 1.0]:
					for speed: float in [2.0, 6.0]:
						_face(from)
						var cursor: Vector3 = _round(from, deg) * near
						_skate(AHEAD, speed, cursor, 60)
						var label: String = "lefty %s, %s, %.0f° round at %.1f m, %.0f m/s" % [
								lefty, "forward" if from == AHEAD else "backward", deg, near * 6.0, speed]
						assert_gt(_facing_off(-from), 90.0, "the control: " + label)
						_press(speed, cursor)
						_skate(AHEAD, speed, cursor, 180)
						assert_lt(_facing_off(-from), 25.0, label)
						assert_eq(_controller._pose.hip_flip, FacingRules.Flip.NONE, "over: " + label)


func test_he_turns_toward_the_cursor() -> void:
	_skate(AHEAD, 6.0, LEFT, 30)
	_press(6.0, LEFT)
	var widest_right: float = -INF
	for _i: int in 120:
		_skate(AHEAD, 6.0, LEFT, 1)
		widest_right = maxf(widest_right, _skater.get_facing().x)
	assert_lt(_facing_off(BEHIND), 5.0)
	assert_lt(widest_right, 0.2, "round the left, where he is looking")


func test_a_flip_his_blade_could_not_follow_does_nothing() -> void:
	for deg: float in [-15.0, 0.0, 15.0]:
		_face(AHEAD)
		_skate(AHEAD, 6.0, _round(AHEAD, deg), 30)
		_press(6.0, _round(AHEAD, deg))
		assert_eq(_controller._pose.hip_flip, FacingRules.Flip.NONE)
		_skate(AHEAD, 6.0, _round(AHEAD, deg), 60)
		assert_lt(_facing_off(AHEAD), 3.0, "%.0f°: still on the line" % deg)


func test_a_flip_to_his_backhand_waits_for_the_carry_stop() -> void:
	_carry()
	_skate(AHEAD, 6.0, _round(AHEAD, 90.0), 60)
	_press(6.0, _round(AHEAD, 90.0))
	_skate(AHEAD, 6.0, _round(AHEAD, 90.0), 120)
	assert_lt(_facing_off(AHEAD), 5.0, "the puck would be past his two-hand backhand")
	_skate(AHEAD, 6.0, _round(AHEAD, 125.0), 60)
	_press(6.0, _round(AHEAD, 125.0))
	_skate(AHEAD, 6.0, _round(AHEAD, 125.0), 180)
	assert_lt(_facing_off(BEHIND), 5.0, "round his forehand it comes out in reach")


func test_a_second_press_takes_it_back() -> void:
	_skate(AHEAD, 6.0, LEFT, 30)
	_press(6.0, LEFT)
	_skate(AHEAD, 6.0, LEFT, 12)
	assert_gt(_facing_off(AHEAD), 20.0, "the control: he is turning")
	_press(6.0, LEFT)
	_skate(AHEAD, 6.0, LEFT, 120)
	assert_lt(_facing_off(AHEAD), 5.0)


func test_a_press_costs_no_speed() -> void:
	var gliding: Array[float] = []
	for press: bool in [false, true]:
		_face(AHEAD)
		_skate(AHEAD, 6.0, LEFT, 30)
		if press:
			_press(6.0, LEFT)
		else:
			_skate(AHEAD, 6.0, LEFT, 1)
		gliding.append(_skater.velocity.length())
	assert_almost_eq(gliding[1], gliding[0], 0.0001)


func test_standing_or_stopping_a_press_does_nothing() -> void:
	_skate(AHEAD, 0.0, LEFT, 120)
	_press(0.0, LEFT)
	_skate(AHEAD, 0.0, LEFT, 60)
	assert_lt(_facing_off(LEFT), 5.0, "standing he squares to the cursor")
	_face(AHEAD)
	_skate(AHEAD, 6.0, LEFT, 30)
	_press(6.0, LEFT, true)
	_skate(AHEAD, 6.0, LEFT, 60)
	assert_lt(_facing_off(AHEAD), 5.0, "a stop has the hips, and keeps no press for after")


# The host acks the press, so the replay's inputs no longer hold it: the flip
# under way has to come from the snapshot.
func test_a_reconcile_mid_flip_carries_the_turn_on() -> void:
	var c := load("res://Scenes/LocalController.tscn").instantiate() as LocalController
	add_child_autofree(c)
	var state := StubGameState.new()
	add_child_autofree(state)
	c.setup(_skater, _puck, state)
	c.set_process(false)
	c.set_physics_process(false)
	c._pose.facing = Vector2(AHEAD.x, AHEAD.z)
	_skater.set_facing(c._pose.facing)
	_skater.velocity = AHEAD * 6.0
	var server := SkaterNetworkState.new()
	var ack_at: int = 14
	for i: int in 30:
		var input := InputState.new()
		input.delta = DT
		input.host_timestamp = T0 + float(i) * DT
		input.move_vector = Vector2(0.0, -1.0)
		input.hip_flip_pressed = i == 8
		input.mouse_world_pos = _skater.global_position + LEFT * 6.0
		c._current_input = input
		c._snapshot_pending = true
		c._process_input(input, DT)
		_skater._physics_process(DT)
		c._input_history.append(input)
		if i == ack_at:
			c.fill_network_state(server)
	var live: Vector2 = c._pose.facing
	var off: float = rad_to_deg(absf(live.angle_to(Vector2(AHEAD.x, AHEAD.z))))
	assert_between(off, 30.0, 150.0, "the control: mid-turn")
	server = WorldStateCodec._decode_skater_quantized(WorldStateCodec._encode_skater_quantized(server))
	assert_eq(server.hip_flip, FacingRules.Flip.BACKWARD, "the control: the ack is mid-flip")
	server.last_processed_host_timestamp = T0 + float(ack_at) * DT
	server.position += Vector3(0.0, 0.06, 0.0)
	c._pose.hip_flip = FacingRules.Flip.NONE
	c.reconcile(server)
	assert_lt(rad_to_deg(absf(c._pose.facing.angle_to(live))), 2.0, "the replay turned as the live ticks did")
	assert_eq(c._pose.hip_flip, FacingRules.Flip.BACKWARD)
