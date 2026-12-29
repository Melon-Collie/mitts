extends GutTest

# A skater crashing into the boards on his own (Skater.boards_slammed →
# SkaterController._on_boards_slammed): past his brace (BoardWallRules) the
# boards react and he staggers, a full crash jars the puck off his stick, and a
# body a check drove there, or one sliding along the glass, has not crashed.
# A real Skater and controller, one live tick each.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION


class StubGameState extends Node:
	var host: bool = true

	func is_host() -> bool:
		return host

	func is_movement_locked() -> bool:
		return false


var _skater: Skater = null
var _controller: SkaterController = null
var _puck: Puck = null
var _crashes: Array[float] = []


func _build(host: bool = true) -> void:
	_puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_puck.set_process(false)
	_puck._is_server = host
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	var state := StubGameState.new()
	state.host = host
	add_child_autofree(state)
	_controller = SkaterController.new()
	add_child_autofree(_controller)
	_controller.setup(_skater, _puck, state)
	_controller.set_process(false)
	_controller.set_physics_process(false)
	_crashes.clear()
	_controller.crashed_into_boards.connect(
			func(_at: Vector3, force: float, _out: Vector2) -> void: _crashes.append(force))


# His disc's edge a centimetre off the +X side boards, moving at `vel`; one tick
# of the move step and its clamps.
func _skate_into_the_side_boards(vel: Vector3) -> void:
	var x: float = GameRules.INNER_HALF_WIDTH - _skater.collision_radius() - 0.01
	_skater.global_position = Vector3(x, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	_skater.velocity = vel
	_skater._physics_process(DT)


func test_a_crash_past_his_brace_staggers_him_and_the_boards_react() -> void:
	_build()
	var speed: float = 6.0
	_skate_into_the_side_boards(Vector3(speed, 0.0, 0.0))
	assert_eq(_crashes.size(), 1, "the boards react")
	assert_almost_eq(_crashes[0], _skater.weight * speed, 1e-3,
			"on the check scale: his weight times his speed into them")
	assert_almost_eq(_controller.stagger_timer,
			BoardWallRules.slam_stagger_seconds(speed, _controller.stagger_max_seconds), 1e-4)
	assert_almost_eq(_skater.velocity.x, 0.0, 1e-4, "the wall stops him")


func test_skating_in_under_his_brace_is_free() -> void:
	_build()
	_skate_into_the_side_boards(Vector3(BoardWallRules.SLAM_BRACE_M_S - 0.5, 0.0, 0.0))
	assert_eq(_crashes.size(), 0)
	assert_eq(_controller.stagger_timer, 0.0)


func test_sliding_along_the_glass_is_not_a_crash() -> void:
	_build()
	_skate_into_the_side_boards(Vector3(1.0, 0.0, 9.0))
	assert_eq(_crashes.size(), 0, "fast along the wall, gently into it")
	assert_eq(_controller.stagger_timer, 0.0)


func test_a_full_crash_jars_the_puck_loose_and_a_lesser_one_keeps_it() -> void:
	_build()
	_puck.set_carrier(_skater)
	_skate_into_the_side_boards(Vector3(BoardWallRules.SLAM_FULL_M_S - 0.5, 0.0, 0.0))
	assert_eq(_puck.carrier, _skater, "staggered, but he keeps it")
	_skate_into_the_side_boards(Vector3(BoardWallRules.SLAM_FULL_M_S + 0.5, 0.0, 0.0))
	assert_null(_puck.carrier, "a full crash takes it off his stick")
	assert_gt(_puck.linear_velocity.x, 0.0, "it carries on the way he was going")


# A hit that staggers him already played the boards he is driven into.
func test_the_boards_a_check_drove_him_into_are_the_checks() -> void:
	_build()
	_controller._on_body_check_received(Vector3(_controller.stagger_ref_impulse, 0.0, 0.0))
	assert_false(_skater.is_knocked_down, "staggered by it, on his skates")
	_skate_into_the_side_boards(Vector3(6.0, 0.0, 0.0))
	assert_eq(_crashes.size(), 0)


# A client draws another player's crash from the host's word and his stagger
# from the wire.
func test_a_client_leaves_a_remote_players_crash_to_the_host() -> void:
	_build(false)
	_skater.is_local_skater = false
	_skate_into_the_side_boards(Vector3(6.0, 0.0, 0.0))
	assert_eq(_crashes.size(), 0)
	assert_eq(_controller.stagger_timer, 0.0)
