extends GutTest

# The jersey's tuck on the body's skin (SkaterConnectedMesh): a tuck is which
# shared mesh the skater wears, the two corners are one tuck worn on either side,
# it moves the cloth at the belt without changing what carries the print above
# it, and changing it keeps the paint.

const _SCENE: String = "res://Scenes/Skater.tscn"


# A tuck's jersey vertices, bind space.
func _jersey(tuck: int) -> PackedVector3Array:
	var arrays: Array = SkaterConnectedMesh.shared_mesh(tuck).surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var zone_of: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var out := PackedVector3Array()
	for v: int in verts.size():
		if roundi(zone_of[v].x) == torso:
			out.append(verts[v])
	return out


func _key(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * 1e4), roundi(v.y * 1e4), roundi(v.z * 1e4))


func test_the_left_and_right_tucks_mirror() -> void:
	var left: Dictionary = {}
	for v: Vector3 in _jersey(GearModelRegistry.TUCK_LEFT):
		left[_key(v)] = true
	var right: PackedVector3Array = _jersey(GearModelRegistry.TUCK_RIGHT)
	assert_gt(right.size(), 0)
	var unmatched: int = 0
	for v: Vector3 in right:
		if not left.has(_key(Vector3(-v.x, v.y, v.z))):
			unmatched += 1
	assert_eq(unmatched, 0, "every vertex of the right tuck's jersey has its mirror in the left's")


# Jersey vertices above where a tuck starts to move the cloth, keyed by place,
# each with its bones and weights as "bone:weight" pairs in order.
func _carried_above_the_tuck(tuck: int) -> Dictionary:
	var arrays: Array = SkaterConnectedMesh.shared_mesh(tuck).surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var zone_of: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var from_y: float = SkaterConnectedMesh._TORSO_Y_M + SkaterJerseyHem.BUNCH_Y_M
	var out: Dictionary = {}
	for v: int in verts.size():
		if roundi(zone_of[v].x) != torso or verts[v].y < from_y - 1e-5:
			continue
		var pairs: Array[String] = []
		for j: int in 4:
			if weights[v * 4 + j] > 0.0:
				pairs.append("%d:%.4f" % [bones[v * 4 + j], weights[v * 4 + j]])
		pairs.sort()
		out[_key(verts[v])] = ",".join(pairs)
	return out


# A waistband that holds the jersey above it by the hips' share bends the
# print: beside a tucked corner the near half of the back number rides the
# hips and the far half the chest, and it shears with every twist and fold.
func test_a_tuck_leaves_what_carries_the_print_alone() -> void:
	var loose: Dictionary = _carried_above_the_tuck(GearModelRegistry.TUCK_NONE)
	assert_gt(loose.size(), 0)
	for tuck: int in [GearModelRegistry.TUCK_FULL, GearModelRegistry.TUCK_LEFT,
			GearModelRegistry.TUCK_RIGHT]:
		var tucked: Dictionary = _carried_above_the_tuck(tuck)
		var moved: int = 0
		for key: Vector3i in loose:
			if tucked.get(key, "") != loose[key]:
				moved += 1
		assert_eq(moved, 0, "tuck %d: jersey vertices carried otherwise than loose" % tuck)


# The pants' lip as a tuck stands it, torso-local: (height, profile radius).
func _stood_lip() -> Vector2:
	return Vector2(SkaterConnectedPants._PANTS[0].x - SkaterConnectedMesh._TORSO_Y_M,
			SkaterConnectedPants._PANTS[0].y + SkaterConnectedPants._WALL_FLARE_M[0])


func test_tucked_cloth_goes_in_over_the_pants_lip() -> void:
	var lip: Vector2 = _stood_lip()
	assert_gt(SkaterJerseyHem.LIP_OVER_Y_M, lip.x, "it crosses above the lip")
	assert_lt(SkaterJerseyHem.LIP_OVER_RADIUS_M, lip.y, "inside it")
	assert_lt(SkaterJerseyHem.TUCKED_RADIUS_M, lip.y, "and the tail gathers inside it")


func test_a_full_tucks_blouse_hangs_over_the_pants_lip() -> void:
	var lip: Vector2 = _stood_lip()
	var edge_y: float = SkaterJerseyHem.PAD_Y_M - SkaterJerseyHem.BLOUSE_DROOP_M
	var edge_radius: float = SkaterConnectedMesh._rig_station(
			SkaterMeshBuilder.TORSO_BELT_STATION - 1).y + SkaterConnectedPants.TUCK_BLOUSE_M
	assert_lt(edge_y, lip.x, "its lowest edge hangs below the lip")
	assert_gt(edge_radius, lip.y, "outside it")


func test_every_tuck_is_its_own_mesh() -> void:
	var meshes: Dictionary = {}
	for tuck: int in [GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_FULL,
			GearModelRegistry.TUCK_LEFT, GearModelRegistry.TUCK_RIGHT]:
		meshes[SkaterConnectedMesh.shared_mesh(tuck)] = true
	assert_eq(meshes.size(), 4)


# The tuck is which shared mesh the skater's body wears, and changing it keeps
# the paint: the body material on its one surface, and the jersey's record.
func test_a_gear_change_dresses_the_tuck_and_keeps_the_paint() -> void:
	var skater: Skater = (load(_SCENE) as PackedScene).instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	skater.set_uniform(TeamColorRegistry.get_colors(0, 0))
	var body_mesh: MeshInstance3D = skater.mesh_root.find_child("Body", true, false) \
			as MeshInstance3D
	assert_not_null(body_mesh)
	assert_eq(body_mesh.mesh, SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_NONE))
	var body: Material = body_mesh.get_surface_override_material(0)
	assert_not_null(body)
	var jersey: StandardMaterial3D = skater.upper_surface_material(
			SkaterMeshBuilder.UpperSurface.TORSO)
	var gear := GearStyleConfig.new()
	gear.jersey_tuck = GearModelRegistry.TUCK_FULL
	skater.set_gear_style(gear)
	assert_eq(body_mesh.mesh, SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_FULL))
	assert_eq(body_mesh.get_surface_override_material(0), body, "the body material stays on")
	assert_eq(skater.upper_surface_material(SkaterMeshBuilder.UpperSurface.TORSO), jersey,
			"the jersey's paint stays on")
