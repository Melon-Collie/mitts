extends GutTest

# SkaterIKCoordinator._wrist_lets_go: the drawn bottom hand comes off a shaft
# its wrist cannot hold even with the grip slid up, stays off until the wrist
# is well back inside its range, and goes neither way in a step.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const SETTLE_TICKS: int = 90


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


var _ik: SkaterIKCoordinator


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	var controller := SkaterController.new()
	add_child_autofree(controller)
	controller.setup(skater, puck, state)
	controller.set_process(false)
	controller.set_physics_process(false)
	_ik = controller._ik


func _settle(short: float, both_hands: bool = false) -> float:
	var share: float = 0.0
	for _i: int in SETTLE_TICKS:
		share = _ik._wrist_lets_go(DT, short, both_hands)
	return share


func test_a_wrist_inside_its_range_keeps_the_hand_on() -> void:
	assert_eq(_settle(0.0), 0.0)
	assert_eq(_settle(SkaterIKCoordinator._BH_WRIST_LET_GO_RAD - 0.01), 0.0)


func test_a_wrist_far_past_its_range_lets_go_and_holds_off_until_well_inside() -> void:
	assert_eq(_settle(SkaterIKCoordinator._BH_WRIST_LET_GO_RAD + 0.01), 1.0)
	var between: float = (SkaterIKCoordinator._BH_WRIST_LET_GO_RAD
			+ SkaterIKCoordinator._BH_WRIST_RETAKE_RAD) * 0.5
	assert_eq(_settle(between), 1.0, "between the two angles the hand stays where it was")
	assert_eq(_settle(SkaterIKCoordinator._BH_WRIST_RETAKE_RAD - 0.01), 0.0)
	assert_eq(_settle(between), 0.0, "and so it does from the other side")


func test_a_shot_keeps_both_hands_on() -> void:
	_settle(SkaterIKCoordinator._BH_WRIST_LET_GO_RAD + 0.2)
	assert_eq(_settle(SkaterIKCoordinator._BH_WRIST_LET_GO_RAD + 0.2, true), 0.0)


func test_the_hand_goes_neither_way_in_a_step() -> void:
	var prev: float = _settle(0.0)
	for short: float in [SkaterIKCoordinator._BH_WRIST_LET_GO_RAD + 0.1, 0.0]:
		for _i: int in SETTLE_TICKS:
			var share: float = _ik._wrist_lets_go(DT, short, false)
			assert_lt(absf(share - prev), 0.08)
			prev = share
