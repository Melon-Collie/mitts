extends GutTest

# The hit: the shoot button held without the puck strikes a loose puck the
# blade meets instead of catching it. Through the real controller input path
# and the host's present-time detection (PuckController._check_interactions).

const DT: float = 1.0 / 90.0
const State = SkaterStateMachine.State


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


func before_each() -> void:
	_puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_puck.set_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = Vector3(0.0, 0.0, -8.0)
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
	_pc.set_peer_id_resolver(func(_s: Skater) -> int: return 2)
	_input = InputState.new()
	_input.delta = DT
	_input.mouse_world_pos = _skater.get_blade_contact_global()


func _tick() -> void:
	_ctrl._process_input(_input, DT)
	_input.shoot_pressed = false


func _hold_shoot() -> void:
	_input.shoot_pressed = true
	_input.shoot_held = true
	_tick()
	_tick()


# Puts the puck on the middle of the blade, moving at `velocity`.
func _meet(velocity: Vector3) -> void:
	var mid: Vector3 = _skater.get_blade_contact_global()
	var at := Vector3(mid.x, _puck.ice_height, mid.z)
	_pc._prev_puck_pos = at - velocity * DT
	_puck.set_puck_position(at)
	_puck.set_puck_velocity(velocity)
	_pc._check_interactions()


func test_the_shoot_button_without_the_puck_is_the_hit() -> void:
	_tick()
	assert_false(_skater.hit_intent)
	_hold_shoot()
	assert_true(_skater.hit_intent)
	_input.shoot_held = false
	_tick()
	_tick()
	assert_false(_skater.hit_intent)
	assert_eq(_ctrl.get_shot_state(), State.SKATING_WITHOUT_PUCK,
			"let go with nothing struck, the stick just plays again: no finish")


func test_without_it_a_soft_feed_is_caught() -> void:
	_tick()
	_meet(Vector3(6.0, 0.0, 0.0))
	assert_eq(_puck.carrier, _skater)


func test_a_hit_does_not_catch() -> void:
	_hold_shoot()
	_meet(Vector3(6.0, 0.0, 0.0))
	assert_null(_puck.carrier, "struck, not caught")
	assert_true(_puck.is_on_cooldown(_skater))


func test_a_still_puck_leaves_along_the_swing() -> void:
	_hold_shoot()
	_skater.swing_velocity = Vector3(0.0, 0.0, -8.0)
	_meet(Vector3.ZERO)
	var out: Vector3 = _puck.get_puck_velocity()
	assert_almost_eq(out.x, 0.0, 0.01)
	assert_almost_eq(out.z, -8.0 * (1.0 + _puck.hit_restitution), 0.01)


func test_the_deflect_button_takes_the_touch() -> void:
	_input.stick_lift_held = true
	_hold_shoot()
	assert_true(_skater.deflect_intent)
	assert_false(_skater.hit_intent)


func test_the_blade_stays_on_the_cursor() -> void:
	_hold_shoot()
	var before: Vector3 = _skater.get_blade_contact_global()
	_input.mouse_world_pos = before + Vector3(0.6, 0.0, 0.0)
	for i: int in 30:
		_tick()
	assert_gt(_skater.get_blade_contact_global().distance_to(before), 0.3,
			"a swing needs a blade that moves")
