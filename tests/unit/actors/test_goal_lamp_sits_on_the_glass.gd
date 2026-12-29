extends GutTest

# The goal lamp is a fixture clamped onto the top edge of the end glass behind
# its net. HockeyGoal places it and HockeyRink builds the glass, so this holds
# the one against the other: a lamp placed from a height the glass no longer
# has hangs in the middle of the pane.

const EPS: float = 2e-3


func _goal(facing: int) -> HockeyGoal:
	var goal := HockeyGoal.new()
	goal.facing = facing
	add_child_autofree(goal)
	return goal


func _part(goal: HockeyGoal, part: String) -> MeshInstance3D:
	return goal.vfx.get_node(part) as MeshInstance3D


func _world_bounds(mi: MeshInstance3D) -> AABB:
	return mi.global_transform * mi.mesh.get_aabb()


func test_the_lamp_stands_on_the_end_glass() -> void:
	var rink := HockeyRink.new()
	var glass_top: float = rink.wall_height + HockeyRink.GLASS_LIFT + rink.glass_end_height
	for facing: int in [1, -1]:
		var goal: HockeyGoal = _goal(facing)
		assert_almost_eq(goal.rink_length, rink.rink_length, 1e-6)
		var base: AABB = _world_bounds(_part(goal, "LampBase"))
		assert_almost_eq(base.position.y, glass_top, EPS,
				"the base rests on the glass's top edge")
		assert_almost_eq(base.get_center().z, facing * rink.rink_length / 2.0, EPS,
				"on the end glass behind its own net")
		assert_almost_eq(base.get_center().x, 0.0, EPS, "behind the middle of the net")
		assert_almost_eq(_world_bounds(_part(goal, "LampDome")).position.y, base.end.y, EPS,
				"the dome sits on the base")
	rink.free()


func test_the_bracket_clamps_the_glass_edge() -> void:
	var rink := HockeyRink.new()
	var glass_top: float = rink.wall_height + HockeyRink.GLASS_LIFT + rink.glass_end_height
	var goal: HockeyGoal = _goal(1)
	var bracket: AABB = _world_bounds(_part(goal, "LampBracket"))
	assert_almost_eq(bracket.end.y, glass_top, EPS, "hangs from the edge the base rests on")
	assert_lt(bracket.position.y, glass_top - 0.05, "and reaches down both faces of the pane")
	var end_z: float = rink.rink_length / 2.0
	assert_lt(bracket.position.z, end_z - rink.glass_thickness / 2.0, "past the rink face")
	assert_gt(bracket.end.z, end_z + rink.glass_thickness / 2.0, "past the seats' face")
	rink.free()


func test_the_end_glass_height_is_the_rules() -> void:
	var rink := HockeyRink.new()
	assert_almost_eq(rink.glass_end_height, GameRules.END_GLASS_HEIGHT, 1e-6)
	rink.free()
