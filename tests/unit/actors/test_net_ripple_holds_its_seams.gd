extends GutTest

# The celebration's ripple moves the netting's vertices in the shader, and panels
# meet at right angles, so two vertices at one place on a seam hold together only
# if the push depends on where they are and not on the panel they belong to.
#
# Reads source: a shader's vertices are not readable back.


func test_the_ripple_pushes_by_place_and_not_by_panel() -> void:
	var code: String = (load(HockeyGoal.NET_SHADER_PATH) as Shader).code
	var start: int = code.find("void vertex()")
	assert_gt(start, -1)
	var body: String = code.substr(start, code.find("void fragment()") - start)
	assert_false(body.contains("NORMAL"), "a panel's normal parts it from its neighbour")
	assert_true(body.contains("cage_center"))


func test_the_push_centre_is_inside_each_cage() -> void:
	for end: int in [1, -1]:
		var goal := HockeyGoal.new()
		goal.facing = end
		add_child_autofree(goal)
		var centre: Vector3 = goal._net_material.get_shader_parameter("cage_center")
		var depth: float = centre.z * end - GameRules.GOAL_LINE_Z
		assert_between(depth, 0.1, GameRules.NET_DEPTH - 0.1)
		assert_between(centre.y, 0.1, GameRules.NET_HEIGHT - 0.1)
