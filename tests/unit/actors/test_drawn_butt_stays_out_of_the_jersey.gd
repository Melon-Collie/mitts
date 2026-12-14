extends GutTest

# SkaterIKCoordinator._shaft_clearance on the butt: a choked-up stick whose
# butt runs back into the chest is drawn with the hand swung out until the butt
# is no deeper in the jersey than a fist at the hip leaves it, and a butt that
# is already out moves nothing.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CHOKE_M: float = 0.2
const BLADE := Vector3(0.45, -1.07, -0.6)
# A top hand low ahead of the chest, the shaft from it running up into the ribs.
const HAND_IN := Vector3(0.1, 0.0, -0.08)
const HAND_OUT := Vector3(0.45, 0.0, -0.25)


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


var _skater: Skater
var _ik: SkaterIKCoordinator


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.global_position = Vector3(30.0, 0.0, 30.0)
	_skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(_skater)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	_skater.set_process(false)
	_skater.set_physics_process(false)
	var state := StubGameState.new()
	add_child_autofree(state)
	var controller := SkaterController.new()
	add_child_autofree(controller)
	controller.setup(_skater, puck, state)
	controller.set_process(false)
	controller.set_physics_process(false)
	_ik = controller._ik
	_skater._physics_process(DT)
	_skater._process(DT)
	_skater._close_choke_m = CHOKE_M


# The butt's least clearance from the jersey (m, negative inside) with the
# drawn hand at `hand` (UpperBody's frame).
func _butt_clear(hand: Vector3) -> float:
	var ub: Transform3D = _skater.drawn_upper_body()
	var butt: float = SkaterStickRig.SHAFT_BUTT_EXTEND_M + _skater.grip_choke()
	var least: float = INF
	for k: int in 9:
		least = minf(least, _skater.torso_clearance(
				ub * (hand + (hand - BLADE).normalized() * butt * float(k + 1) / 9.0)))
	return least


func test_a_butt_in_the_chest_is_drawn_out_to_the_cloth() -> void:
	assert_lt(_butt_clear(HAND_IN), -SkaterIKCoordinator._CLEAR_BUTT_IN_M - 0.03,
			"the case is one with the butt deep in the jersey")
	var offset: Vector3 = _ik._shaft_clearance(HAND_IN, BLADE, -1.0)
	assert_gt(_butt_clear(HAND_IN + offset), -SkaterIKCoordinator._CLEAR_BUTT_IN_M - 0.005)
	assert_almost_eq((HAND_IN + offset).distance_to(BLADE), HAND_IN.distance_to(BLADE), 0.001,
			"the stick keeps its length")


func test_a_butt_clear_of_the_jersey_moves_nothing() -> void:
	assert_gt(_butt_clear(HAND_OUT), 0.05, "the case is one with the butt outside")
	assert_almost_eq(_ik._shaft_clearance(HAND_OUT, BLADE, -1.0).length(), 0.0, 0.0001)
