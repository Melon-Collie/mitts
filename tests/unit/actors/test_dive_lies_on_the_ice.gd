extends GutTest

# A diver lies ON the ice. The body's skin (SkaterConnectedMesh) is skinned on
# the CPU through a whole dive, each way it can be laid out, and its lowest
# point measured against the ice plane.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION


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
	puck.global_position = Vector3(20.0, 0.0, 20.0)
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


func _tick(stance: bool, block: bool, move: Vector2, cursor_offset: Vector3) -> void:
	var input := InputState.new()
	input.stance_held = stance
	input.block_held = block
	input.move_vector = move
	input.mouse_world_pos = _skater.global_position + cursor_offset
	input.delta = DT
	_controller._process_input(input, DT)
	_controller._render_pose_update(DT)


# Lowest point of the body's skin above the ice (m), and the paint zone it is in.
func _lowest_skin() -> Vector2:
	var body: Skeleton3D = _skater.mesh_root.get_node("BodyRig") as Skeleton3D
	var to_world: Transform3D = _skater.global_transform * _skater.mesh_root.transform \
			* body.transform
	var mesh: ArrayMesh = SkaterConnectedMesh.shared_mesh(_skater.gear_style.jersey_tuck)
	var a: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var zones: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var xforms: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		xforms.append(to_world * body.get_bone_global_pose(skin.get_bind_bone(i))
				* skin.get_bind_pose(i))
	var lowest := Vector2(INF, -1.0)
	for v: int in verts.size():
		var y: float = 0.0
		for i: int in 4:
			var w: float = weights[v * 4 + i]
			if w > 0.0:
				y += (xforms[bones[v * 4 + i]] * verts[v]).y * w
		if y < lowest.x:
			lowest = Vector2(y, zones[v].x)
	return lowest


func _foot_height(bone: int) -> float:
	var body: Skeleton3D = _skater.mesh_root.get_node("BodyRig") as Skeleton3D
	return (_skater.global_transform * _skater.mesh_root.transform * body.transform
			* body.get_bone_global_pose(SkaterBodySkeleton.LEG_BONE_OFFSET + bone).origin).y


func _skate_then_dive(layout: Vector3, ticks: int) -> void:
	for _i: int in 90:
		_tick(false, false, Vector2(0.0, -1.0), Vector3(0, 0, -3))
	for _i: int in ticks:
		_tick(true, true, Vector2.ZERO, layout)


# Laid out to each side, ahead, behind and between: the dive held until he lies
# still, then let go through the get-up.
func test_a_diver_lies_on_the_ice_whichever_way_he_is_laid_out() -> void:
	for layout: Vector3 in [Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, -3),
			Vector3(0, 0, 3), Vector3(2, 0, -2)]:
		before_each()
		_skate_then_dive(layout, 60)
		var lying: float = _lowest_skin().x
		var worst: float = lying
		assert_gt(minf(_foot_height(SkaterMeshBuilder.LegBone.FOOT_L),
				_foot_height(SkaterMeshBuilder.LegBone.FOOT_R)), 0.05,
				"laid out %s, the skates lie on the ice, not in it" % layout)
		before_each()
		for _i: int in 90:
			_tick(false, false, Vector2(0.0, -1.0), Vector3(0, 0, -3))
		for i: int in 150:
			_tick(true, i < 70, Vector2.ZERO, layout)
			worst = minf(worst, _lowest_skin().x)
		gut.p("laid out %s: lying %.3f m, lowest through the dive %.3f m" % [
				layout, lying, worst])
		assert_gt(worst, -0.02, "laid out %s, no part of him goes through the ice" % layout)
		assert_lt(lying, 0.04, "laid out %s, he lies on the ice, not over it" % layout)
		assert_false(_skater.is_knocked_down, "the control: he got up")


# He lies on the side he dives toward, chest to the play.
func test_he_lies_on_his_side_square_to_his_hips() -> void:
	for layout: Vector3 in [Vector3(3, 0, 0), Vector3(-3, 0, 0), Vector3(0, 0, -3)]:
		before_each()
		_skate_then_dive(layout, 60)
		var root: Basis = _skater.global_transform.basis * _skater.mesh_root.basis
		assert_almost_eq(root.y.dot(layout.normalized()), 1.0, 0.01,
				"laid out %s, his length lies along the layout" % layout)
		assert_almost_eq(root.z.y, 0.0, 0.01, "his chest faces along the ice")
		assert_almost_eq(absf(root.x.y), 1.0, 0.01, "on a shoulder")
		if layout.x != 0.0:
			assert_almost_eq(root.x.y, -signf(layout.x), 0.01,
					"laid out %s, on the side he went down to" % layout)
		assert_almost_eq(_skater.get_upper_body_rotation(), 0.0, deg_to_rad(8.0),
				"his shoulders square to his hips")
