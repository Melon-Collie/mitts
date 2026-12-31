extends GutTest

# The visor, cage and fishbowl hang between the helmet's shell, which they bolt
# onto, and the face and hair, which are fitted inside SkaterFaceGear.room.

const _PIECES: Array[int] = [GearModelRegistry.FACE_VISOR, GearModelRegistry.FACE_CAGE,
		GearModelRegistry.FACE_FISHBOWL]


func _verts(option: int) -> PackedVector3Array:
	return SkaterFaceGear.shared(option).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _lowest(option: int) -> float:
	var low: float = INF
	for v: Vector3 in _verts(option):
		low = minf(low, v.y)
	return low


func test_bare_and_forged_picks_carry_no_mesh() -> void:
	for option: int in [GearModelRegistry.FACE_NONE, -1, 99]:
		assert_null(SkaterFaceGear.shared(option), "option %d" % option)


# Sampled over whole triangles: a chord cuts inside the curve its corners are on.
func test_nothing_reaches_inside_the_room_the_face_is_given() -> void:
	for option: int in _PIECES:
		var verts: PackedVector3Array = _verts(option)
		var least: float = INF
		for i: int in range(0, verts.size(), 3):
			for p: Vector3 in [verts[i], verts[i + 1], verts[i + 2],
					(verts[i] + verts[i + 1] + verts[i + 2]) / 3.0]:
				# Above the ears' rim the clips bite into the helmet itself.
				if p.y < 0.0:
					least = minf(least, SkaterFaceGear.on_sphere(p).length())
		assert_gt(least, SkaterFaceGear._INNER_RADIUS_M, "option %d" % option)


func test_every_piece_stays_on_the_front_of_the_helmet() -> void:
	for option: int in _PIECES:
		for v: Vector3 in _verts(option):
			if v.z > 0.001 or v.y > 0.09 or SkaterFaceGear.on_sphere(v).length() > 0.17:
				fail_test("option %d has %s off the face" % [option, v])
				return
	pass_test("all three sit on the face")


func test_the_visor_is_a_half_shield_and_the_others_reach_the_chin() -> void:
	assert_gt(_lowest(GearModelRegistry.FACE_VISOR), -0.05, "above the mouth")
	assert_lt(_lowest(GearModelRegistry.FACE_CAGE), -0.12)
	assert_lt(_lowest(GearModelRegistry.FACE_FISHBOWL), -0.12)


# The room the face is fitted to is the widest piece's, so none may outreach it.
func test_no_piece_reaches_past_the_cover_the_room_is_measured_under() -> void:
	for sides: Array[Vector2] in [SkaterFaceGear._VISOR_SIDE, SkaterFaceGear._CAGE_SIDE,
			SkaterFaceGear._BOWL_SIDE]:
		for s: Vector2 in sides:
			assert_true(s.x >= SkaterFaceGear._COVER_BOTTOM_Y
					and s.y <= SkaterFaceGear._COVER_HALF_ARC, "%s" % s)


# The lens is see-through and its fittings are not, in the one material.
func test_the_shields_are_clear_and_the_cage_is_solid() -> void:
	for option: int in _PIECES:
		var lens: int = 0
		var solid: int = 0
		for c: Color in SkaterFaceGear.shared(option).surface_get_arrays(0)[Mesh.ARRAY_COLOR]:
			if c.a > 0.99:
				solid += 1
			else:
				lens += 1
		var mat: StandardMaterial3D = SkaterFaceGear.make_material(option)
		assert_gt(solid, 0, "option %d has fittings" % option)
		assert_eq(lens > 0, option != GearModelRegistry.FACE_CAGE)
		assert_eq(mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, lens > 0)
