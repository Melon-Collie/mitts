extends GutTest

# Driving backward through a held turn is skated with crossovers: the outside
# skate steps over to the inside of the curve and back out, where the C-cuts
# keep each skate on its own side.

const DT: float = 1.0 / 120.0  # a rendered frame, not the tick
const LegBone = SkaterMeshBuilder.LegBone
const UP := Vector2(0.0, -1.0)
const SETTLE_FRAMES: int = 240
const TURN_FRAMES: int = 360


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


var _skater: Skater = null
var _controller: SkaterController = null


func before_each() -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.global_position = Vector3(400.0, 0.0, 400.0)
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
	_controller._pose.facing = UP
	_skater.set_facing(UP)


# Skates backward down-ice with the cursor held up-ice of him, then holds
# `turn` (-1 left, +1 right of the travel) for TURN_FRAMES. Returns the least
# and the most of the skates' separation along the turn's inward axis.
func _separation_through_a_turn(turn: float) -> Vector2:
	var input := InputState.new()
	for _t: int in SETTLE_FRAMES:
		_step(input, -UP)
	var least: float = INF
	var most: float = -INF
	for t: int in TURN_FRAMES:
		var travel := Vector2(_skater.velocity.x, _skater.velocity.z).normalized()
		var inward: Vector2 = Vector2(-travel.y, travel.x) * turn
		_step(input, (travel + inward).normalized())
		if t < TURN_FRAMES / 3:
			continue
		var apart: Vector3 = _skate(LegBone.SKATE_L) - _skate(LegBone.SKATE_R)
		var along: float = Vector2(apart.x, apart.z).dot(inward)
		least = minf(least, along)
		most = maxf(most, along)
	return Vector2(least, most)


func _step(input: InputState, move: Vector2) -> void:
	var v := Vector2(_skater.velocity.x, _skater.velocity.z)
	var travel: Vector2 = v.normalized() if v.length() > 0.5 else -UP
	input.move_vector = move
	input.mouse_world_pos = _skater.global_position - Vector3(travel.x, 0.0, travel.y) * 4.0
	input.mouse_world_pos.y = 0.0
	input.delta = DT
	_controller._process_input(input, DT)
	_skater._physics_process(DT)
	_skater._process(DT)


func _skate(bone: int) -> Vector3:
	var sk: Skeleton3D = _skater._legs._skeleton
	return (sk.global_transform * sk.get_bone_global_pose(SkaterLegRig._OFFSET + bone)).origin


func test_a_driven_backward_turn_crosses_over() -> void:
	for turn: float in [1.0, -1.0]:
		before_each()
		var apart: Vector2 = _separation_through_a_turn(turn)
		var m: LocomotionRules.Mix = _controller._skating.locomotion_mix()
		assert_gt(m.crossover, 0.3, "turn %+.0f: skated with crossovers" % turn)
		assert_eq(m.side, turn, "turn %+.0f: the inside is the way the travel curves" % turn)
		assert_lt(apart.x * apart.y, 0.0,
				"turn %+.0f: the skates change sides (%.3f to %.3f m)" % [turn, apart.x, apart.y])


func test_the_outside_skate_is_the_one_that_crosses() -> void:
	# Turning to the travel's right, the outside skate is the travel's left one,
	# which is his right: he faces the other way.
	var apart: Vector2 = _separation_through_a_turn(1.0)
	# Left minus right along inward: most when his left skate is inside, where it
	# stands; least when his right has stepped over past it.
	assert_gt(apart.y, -apart.x, "the inside skate stays inside for most of the stroke")
