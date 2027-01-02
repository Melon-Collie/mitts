extends GutTest

# Letting a wrister go, or pressing the quick pass, settles the shot; the blade
# then drives the puck down that line for the snap before it leaves
# (ReleaseSnap).

const DT: float = Constants.TICK_DURATION
const State = SkaterStateMachine.State


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


var _skater: Skater = null
var _controller: SkaterController = null
var _input := InputState.new()
var _released: Array[Vector3] = []
var _left_from := Vector3.ZERO
# Cursor in the skater's frame.
var _aim := Vector3(0.0, 0.0, -6.0)


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.global_position = Vector3(20.0, 0.0, 20.0)
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 10.0)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	_controller = SkaterController.new()
	add_child_autofree(_controller)
	_controller.setup(_skater, puck, state)
	_controller.set_process(false)
	_controller.set_physics_process(false)
	_controller.puck_release_requested.connect(_on_release)
	_input = InputState.new()
	_input.host_timestamp = 10.0
	_released.clear()
	_aim = Vector3(0.0, 0.0, -6.0)
	_controller.on_puck_picked_up_network(0)


func _on_release(direction: Vector3, power: float, _is_slapper: bool) -> void:
	_released.append(direction * power)
	_left_from = _skater.get_blade_contact_global()


func _tick(count: int, move: Vector2 = Vector2.ZERO) -> void:
	for i: int in count:
		_input.delta = DT
		_input.host_timestamp += DT
		_input.move_vector = move
		_input.mouse_world_pos = _skater.global_position + _aim
		_controller._process_input(_input, DT)
		_skater._physics_process(DT)
		_input.quick_pass_pressed = false
		_input.shoot_pressed = false
		_input.slap_pressed = false
		_input.stick_lift_pressed = false


func _wind_up(move: Vector2 = Vector2.ZERO) -> void:
	_tick(60, move)
	_input.shoot_pressed = true
	_input.shoot_held = true
	_tick(12, move)
	_input.shoot_held = false


# Ticks from the one that lets go to the one the puck leaves on.
func _ticks_to_leave(move: Vector2 = Vector2.ZERO) -> int:
	for i: int in 30:
		_tick(1, move)
		if not _released.is_empty():
			return i
	return -1


func test_a_wrister_leaves_a_snap_after_it_is_let_go() -> void:
	_wind_up()
	assert_eq(_ticks_to_leave(), ReleaseSnap.ticks_for(GameRules.WRISTER_SNAP_S))
	assert_eq(_controller.get_shot_state(), State.FOLLOW_THROUGH)


func test_a_quick_pass_leaves_a_snap_after_the_press() -> void:
	_tick(60)
	_input.quick_pass_pressed = true
	assert_eq(_ticks_to_leave(), ReleaseSnap.ticks_for(GameRules.QUICK_PASS_SNAP_S))
	assert_false(_controller.last_release_was_shot)


func test_no_snap_releases_on_the_press() -> void:
	_controller.wrister_snap_time = 0.0
	_controller.quick_pass_snap_time = 0.0
	_wind_up()
	assert_eq(_ticks_to_leave(), 0)
	_released.clear()
	_tick(120)
	_controller.on_puck_picked_up_network(0)
	_tick(30)
	_input.quick_pass_pressed = true
	assert_eq(_ticks_to_leave(), 0)


func test_the_shot_is_settled_when_it_is_let_go() -> void:
	_wind_up()
	_tick(1)
	_aim = Vector3(6.0, 0.0, 0.0)
	_input.shoot_pressed = true
	_input.slap_pressed = true
	_input.stick_lift_pressed = true
	assert_ne(_ticks_to_leave(), -1)
	assert_eq(_released.size(), 1)
	assert_lt(absf(_released[0].x), 0.2 * absf(_released[0].z), "where it was aimed, not since")


func test_the_blade_drives_the_puck_down_its_line() -> void:
	# Skating across the line it is shot on.
	var across := Vector2(1.0, 0.0)
	_wind_up(across)
	_tick(1, across)
	var from: Vector3 = _skater.get_blade_contact_global()
	var line: Vector3 = _controller._sm.shot_dir
	line = Vector3(line.x, 0.0, line.z).normalized()
	_ticks_to_leave(across)
	var moved: Vector3 = _left_from - from
	moved.y = 0.0
	assert_gt(_skater.velocity.x, 2.0, "skating across it")
	assert_gt(moved.dot(line), 0.8 * _controller.release_snap_push_m, "driven on")
	assert_lt((moved - line * moved.dot(line)).length(), 0.1, "down the line")


func test_a_puck_lost_in_the_snap_is_no_shot() -> void:
	_wind_up()
	_tick(3)
	assert_eq(_controller._sm.get_state(), SkaterStateMachine.State.RELEASE_SNAP)
	_controller.on_puck_released_network()
	_tick(20)
	assert_eq(_released.size(), 0)
	assert_eq(_controller.get_shot_state(), State.SKATING_WITHOUT_PUCK)


func test_the_finish_runs_on_from_the_snap() -> void:
	_wind_up()
	_tick(1)
	var at_commit: float = _controller._sm.follow_through_timer
	_ticks_to_leave()
	assert_almost_eq(_controller._sm.follow_through_timer,
			at_commit - DT * ReleaseSnap.ticks_for(GameRules.WRISTER_SNAP_S), 0.001)
	assert_ne(_controller._sm.shot_dir, Vector3.ZERO)


# What the host announces each tick of the snap is the release that follows.
func _announced_matches(move: Vector2) -> void:
	var out := PuckNetworkState.new()
	var told: int = 0
	for i: int in 30:
		_tick(1, move)
		if not _released.is_empty():
			break
		assert_true(_controller.fill_committed_release(out), "announced all through the snap")
		told += 1
	assert_gt(told, 2)
	assert_eq(out.release_ticks_left, 1, "the last word is a tick before it leaves")
	assert_almost_eq(out.release_velocity, _released[0], Vector3.ONE * 0.5)
	assert_almost_eq(out.release_position, Vector2(_left_from.x, _left_from.z), Vector2.ONE * 0.06)
	assert_false(_controller.fill_committed_release(out), "nothing left to announce")


func test_a_wrister_is_announced_as_it_will_leave() -> void:
	_wind_up(Vector2(1.0, 0.0))
	_announced_matches(Vector2(1.0, 0.0))


func test_a_quick_pass_is_announced_as_it_will_leave() -> void:
	_tick(60)
	_input.quick_pass_pressed = true
	_announced_matches(Vector2.ZERO)


func test_a_wind_up_announces_nothing() -> void:
	_tick(60)
	_input.shoot_pressed = true
	_input.shoot_held = true
	_tick(12)
	assert_false(_controller.fill_committed_release(PuckNetworkState.new()))
