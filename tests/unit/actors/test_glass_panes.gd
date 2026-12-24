extends GutTest

# The glass is cut into panes by the UVs HockeyRink writes on its band: x counts
# panes, y is their width, and rink_glass.gdshader draws a seam at every whole x.

const _GLASS_SHADER: Shader = preload("res://Shaders/rink_glass.gdshader")


func test_a_run_is_cut_into_equal_panes_near_the_cut_width() -> void:
	var positions := PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(4.0, 0.0), Vector2(10.0, 0.0)])
	var uvs: PackedVector2Array = HockeyRink.glass_pane_uvs(positions, PackedInt32Array([0]))
	var panes: int = roundi(10.0 / HockeyRink.GLASS_PANE_WIDTH)
	assert_almost_eq(uvs[0].x, 0.0, 1e-5)
	assert_almost_eq(uvs[1].x, 0.4 * panes, 1e-5, "panes are laid by distance, not by station")
	assert_almost_eq(uvs[2].x, float(panes), 1e-5, "the run ends on a seam")
	assert_almost_eq(uvs[0].y, 10.0 / panes, 1e-5)


func test_every_run_starts_and_ends_on_a_seam() -> void:
	# Two runs sharing the point where the first ends and the second begins.
	var positions := PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(7.3, 0.0), Vector2(7.3, 0.0), Vector2(7.3, 5.1)])
	var uvs: PackedVector2Array = HockeyRink.glass_pane_uvs(positions, PackedInt32Array([0, 2]))
	for uv: Vector2 in uvs:
		assert_almost_eq(uv.x, roundf(uv.x), 1e-5)
	assert_almost_eq(uvs[1].x, uvs[2].x, 1e-5, "one seam where the runs meet")
	assert_almost_eq(uvs[1].y * uvs[1].x, 7.3, 1e-4)
	assert_almost_eq(uvs[3].y * (uvs[3].x - uvs[2].x), 5.1, 1e-4)


func test_the_rinks_glass_has_a_seam_on_each_height_step() -> void:
	var rink := HockeyRink.new()
	add_child_autofree(rink)
	var arrays: Array = _glass_arrays(rink)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var step_verts: int = 0
	for i: int in verts.size():
		assert_almost_eq(uvs[i].y, HockeyRink.GLASS_PANE_WIDTH, 0.25,
				"every pane is near the width glass is cut to")
		var on_side_wall: bool = absf(absf(verts[i].x) - rink.rink_width / 2.0) < rink.wall_thickness
		if on_side_wall and absf(absf(verts[i].z) - HockeyRink.NET_EDGE_Z) < 1e-3:
			step_verts += 1
			assert_almost_eq(uvs[i].x, roundf(uvs[i].x), 1e-4, "the glass steps up at a seam")
	assert_gt(step_verts, 0)


func test_the_rinks_glass_ends_on_a_seam_at_each_edge_of_the_crew_door() -> void:
	var rink := HockeyRink.new()
	add_child_autofree(rink)
	var arrays: Array = _glass_arrays(rink)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var half_door: float = GameRules.RESURFACER_DOOR_WIDTH * 0.5
	var edge_verts: int = 0
	for i: int in verts.size():
		if absf(verts[i].z + GameRules.RINK_HALF_LENGTH) > rink.wall_thickness:
			continue
		var from_door: float = absf(verts[i].x - GameRules.RESURFACER_DOOR_X)
		assert_false(from_door < half_door - 1e-3, "no band glass in the doorway")
		if absf(from_door - half_door) < 1e-3:
			edge_verts += 1
			assert_almost_eq(uvs[i].x, roundf(uvs[i].x), 1e-4)
	assert_gt(edge_verts, 0)


func test_each_leaf_of_the_crew_door_carries_one_pane_of_the_rinks_glass() -> void:
	var rink := HockeyRink.new()
	add_child_autofree(rink)
	var door: Node = rink.find_child("ResurfacerDoor", false, false)
	var leaf_w: float = GameRules.RESURFACER_DOOR_WIDTH * 0.5
	var wall_glass: Material = null
	for child: Node in rink.get_children():
		var band := child as MeshInstance3D
		if band != null and band.material_override is ShaderMaterial \
				and (band.material_override as ShaderMaterial).shader == _GLASS_SHADER:
			wall_glass = band.material_override
	var panes: int = 0
	var numbers: Array[int] = []
	for mi: MeshInstance3D in door.find_children("*", "MeshInstance3D", true, false):
		var mat := mi.material_override as ShaderMaterial
		if mat == null:
			continue
		panes += 1
		assert_same(mat, wall_glass, "one material, so a hit rattles the leaf as it does the wall")
		var arrays: Array = mi.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var bottom: float = INF
		var top: float = -INF
		var first_u: float = INF
		var middle := Vector3.ZERO
		for i: int in verts.size():
			first_u = minf(first_u, uvs[i].x)
			middle += mi.to_global(verts[i]) / verts.size()
			bottom = minf(bottom, verts[i].y)
			top = maxf(top, verts[i].y)
			assert_almost_eq(uvs[i].y, leaf_w, 1e-4, "the pane is the leaf's width")
			assert_almost_eq(uvs[i].x, roundf(uvs[i].x), 1e-4, "its edges are its seams")
		assert_almost_eq(bottom, rink.wall_height + HockeyRink.GLASS_LIFT, 1e-4)
		assert_almost_eq(top, bottom + rink.glass_end_height, 1e-4,
				"as tall as the end glass beside it")
		# A puck that strikes the leaf rings the pane the leaf is.
		var struck: Vector3 = rink.to_local(middle)
		assert_eq(HockeyRink.glass_pane_at(rink._glass_positions, rink._glass_pane_uvs,
				Vector2(struck.x, struck.z)), roundi(first_u))
		numbers.append(roundi(first_u))
	assert_eq(panes, 2)
	assert_ne(numbers[0], numbers[1], "a pane each")


func test_a_leaf_of_the_crew_door_is_wound_as_the_wall_is() -> void:
	# A band wound against its normals is lit from behind, which is how a leaf
	# comes out a different white from the boards either side of it.
	var rink := HockeyRink.new()
	add_child_autofree(rink)
	var wall: float = _winding(_glass_arrays(rink))
	var door: Node = rink.find_child("ResurfacerDoor", false, false)
	var leaves: int = 0
	for mi: MeshInstance3D in door.find_children("*", "MeshInstance3D", true, false):
		if mi.mesh is ArrayMesh:
			leaves += 1
			assert_eq(_winding(mi.mesh.surface_get_arrays(0)), wall)
	assert_eq(leaves, 8, "four bands a leaf")


# +1 or -1: whether the first triangle's winding agrees with its normal.
func _winding(arrays: Array) -> float:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var a: Vector3 = verts[indices[0]]
	var face: Vector3 = (verts[indices[1]] - a).cross(verts[indices[2]] - a)
	return signf(face.dot(normals[indices[0]]))


func test_a_point_on_the_glass_finds_the_pane_it_stands_in() -> void:
	var positions := PackedVector2Array([
			Vector2(0.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 0.0), Vector2(6.0, 6.0)])
	var uvs: PackedVector2Array = HockeyRink.glass_pane_uvs(positions, PackedInt32Array([0, 2]))
	var width: float = uvs[0].y
	assert_eq(HockeyRink.glass_pane_at(positions, uvs, Vector2(width * 0.5, 0.1)), 0)
	assert_eq(HockeyRink.glass_pane_at(positions, uvs, Vector2(width * 2.5, -0.1)), 2)
	var first_run: int = roundi(uvs[1].x)
	assert_eq(HockeyRink.glass_pane_at(positions, uvs, Vector2(6.1, uvs[3].y * 1.5)),
			first_run + 1, "round the corner, in the second run")


func _glass_arrays(rink: HockeyRink) -> Array:
	for child: Node in rink.get_children():
		var mi := child as MeshInstance3D
		if mi == null:
			continue
		var mat := mi.material_override as ShaderMaterial
		if mat != null and mat.shader == _GLASS_SHADER:
			return mi.mesh.surface_get_arrays(0)
	fail_test("the rink built no glass band")
	return []
