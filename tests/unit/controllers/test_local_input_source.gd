extends GutTest

# LocalController.input_source: a script's input in place of the devices', run
# through the tick the devices' input runs through.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION


class StubGameState extends Node:
	func is_host() -> bool:
		return false

	func is_movement_locked() -> bool:
		return false


var _c: LocalController = null


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.global_position = Vector3(8.0, 0.0, -8.0)
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	skater.set_facing(Vector2(0.0, -1.0))
	skater.set_process(false)
	skater.set_physics_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	_c = load("res://Scenes/LocalController.tscn").instantiate() as LocalController
	add_child_autofree(_c)
	_c.setup(skater, puck, state)
	_c.set_process(false)
	_c.set_physics_process(false)


func test_the_tick_runs_the_scripts_input() -> void:
	_c.input_source = func() -> InputState:
		var input := InputState.new()
		input.move_vector = Vector2(0.0, -1.0)
		input.mouse_world_pos = _c.skater.global_position + Vector3(0.0, 0.0, -3.0)
		return input
	for i: int in 10:
		_c._step_tick(DT)
	assert_eq(_c._input_history.size(), 10, "each tick's input is kept for the replay")
	assert_eq(_c._current_input.move_vector, Vector2(0.0, -1.0))
	assert_almost_eq(_c._current_input.delta, DT, 0.000001, "stamped by the tick, as a device's is")
	assert_ne(_c._input_history[0], _c._input_history[1], "one InputState a tick")
	assert_lt(_c.skater.velocity.z, -0.1, "and skated")


func test_without_one_the_devices_drive() -> void:
	_c._step_tick(DT)
	assert_eq(_c._current_input.move_vector, Vector2.ZERO, "no device held: neutral")
