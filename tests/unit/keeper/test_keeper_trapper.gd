extends GutTest

# His trapper (KeeperTrapper): open, it is drawn inside the box the puck meets;
# shut, its lips meet ahead of a puck in the pocket and no leather goes through
# it, a right-catcher's the mirror of a left-catcher's; and it shuts on
# a catch over SHUT_S and opens again after.

const FOLDS: int = KeeperTrapper.FOLD_COUNT
# The faces lie flat across a bend, so they cut the corner of the puck's rim by
# a little where a vertex does not.
const TOUCH_M: float = 0.006


# The glove's vertices skinned as KeeperBodyRig skins them, in its box frame.
func _drawn(shut: float, mirrored: bool) -> PackedVector3Array:
	var h: Vector3 = KeeperGear.half_extents(KeeperGear.Part.GLOVE)
	var turn := Vector3(-1.0 if mirrored else 1.0, 1.0, 1.0)
	var xf: Array[Transform3D] = [Transform3D.IDENTITY]
	for f: int in FOLDS:
		xf.append(KeeperTrapper.fold(f, shut, mirrored))
	var out := PackedVector3Array()
	var mesh: ArrayMesh = KeeperGearMeshes.mesh(KeeperGear.Part.GLOVE)
	for s: int in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]:
			var bones := PackedInt32Array()
			var weights := PackedFloat32Array()
			KeeperTrapper.bind(v, h, 0, 1, bones, weights)
			var p := Vector3.ZERO
			var total: float = 0.0
			for i: int in 4:
				p += xf[bones[i]] * (v * turn) * weights[i]
				total += weights[i]
				if weights[i] < -1e-6:
					fail_test("a negative weight at %s" % v)
			if absf(total - 1.0) > 1e-5:
				fail_test("weights sum to %f at %s" % [total, v])
			out.append(p)
	return out


func test_open_it_is_drawn_inside_its_save_box() -> void:
	var h: Vector3 = KeeperGear.half_extents(KeeperGear.Part.GLOVE) + Vector3.ONE * 0.005
	for v: Vector3 in _drawn(0.0, false):
		if absf(v.x) > h.x or absf(v.y) > h.y or absf(v.z) > h.z:
			fail_test("%s outside the box" % v)
			return
	pass_test("inside")


func test_shut_it_holds_a_puck_in_the_pocket() -> void:
	var at: Vector3 = KeeperGear.GLOVE_POCKET
	var r: float = GameRules.PUCK_COLLISION_RADIUS
	var thumb: float = -INF
	var fingers: float = INF
	for v: Vector3 in _drawn(1.0, false):
		if absf(v.y - at.y) > 0.06:
			continue
		var off := Vector2(v.x - at.x, v.z - at.z)
		if off.length() < r - TOUCH_M:
			fail_test("leather at %s goes through the puck" % v)
			return
		if v.z < at.z and v.x < at.x:
			thumb = maxf(thumb, v.x)
		elif v.z < at.z:
			fingers = minf(fingers, v.x)
	assert_lt(fingers - thumb, r * 0.5, "its lips all but meet ahead of the puck")
	assert_gt(fingers - thumb, -TOUCH_M, "and do not pass through each other")


func test_a_right_catchers_shuts_as_the_mirror() -> void:
	var left: PackedVector3Array = _drawn(1.0, false)
	var right: PackedVector3Array = _drawn(1.0, true)
	for i: int in left.size():
		if not (left[i] * Vector3(-1.0, 1.0, 1.0)).is_equal_approx(right[i]):
			fail_test("vertex %d: %s against %s" % [i, left[i], right[i]])
			return
	pass_test("mirrored")


func test_he_shuts_it_on_a_catch_and_opens_it_after() -> void:
	var keeper := Keeper.new()
	add_child_autofree(keeper)
	keeper.set_process(false)
	keeper.holds_in_glove = true
	keeper._process(Keeper.SHUT_S * 0.5)
	assert_almost_eq(keeper.shut, 0.5, 1e-4, "on its way")
	keeper._process(Keeper.SHUT_S)
	assert_eq(keeper.shut, 1.0, "shut")
	keeper.holds_in_glove = false
	keeper._process(Keeper.OPEN_S * 1.01)
	assert_eq(keeper.shut, 0.0, "open")
