extends GutTest

# His mask (KeeperMask) is drawn inside the box the puck meets, close round his
# face with none of him through it, and the neck guard joins it to the collar.

const TOUCH_M: float = 0.003

var _h: Vector3 = KeeperGear.half_extents(KeeperGear.Part.MASK)


func _verts(slot: int) -> PackedVector3Array:
	var mesh: ArrayMesh = KeeperGearMeshes.mesh(KeeperGear.Part.MASK)
	var s: int = KeeperMeshKit.surface_slots(mesh).find(slot)
	return mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]


func test_it_is_drawn_inside_its_save_box() -> void:
	for slot: int in [KeeperMeshKit.Slot.HELMET, KeeperMeshKit.Slot.CAGE]:
		var worst: float = 0.0
		for v: Vector3 in _verts(slot):
			worst = maxf(worst, maxf(absf(v.x) - _h.x, maxf(absf(v.y) - _h.y, absf(v.z) - _h.z)))
		assert_lt(worst, TOUCH_M, "slot %d: furthest outside the box" % slot)


func test_it_fills_its_save_box() -> void:
	var box := AABB(_verts(KeeperMeshKit.Slot.HELMET)[0], Vector3.ZERO)
	for slot: int in [KeeperMeshKit.Slot.HELMET, KeeperMeshKit.Slot.CAGE]:
		for v: Vector3 in _verts(slot):
			box = box.expand(v)
	for axis: int in 3:
		assert_gt(box.size[axis], 2.0 * _h[axis] * 0.9, "axis %d" % axis)


# Every ray from the middle of his head out through a corner of it, but for the
# face opening's, meets the shell past that corner.
func test_his_head_does_not_come_through_the_shell() -> void:
	var shell: PackedVector3Array = _verts(KeeperMeshKit.Slot.HELMET)
	var middle: Vector3 = KeeperMask.head_origin(_h) + Vector3(0.0, 0.14, 0.0)
	var through: int = 0
	var met: int = 0
	for v: Vector3 in _verts(KeeperMeshKit.Slot.SKIN):
		for t: int in range(0, shell.size(), 3):
			var hit: Variant = Geometry3D.ray_intersects_triangle(middle, (v - middle).normalized(),
					shell[t], shell[t + 1], shell[t + 2])
			if hit == null:
				continue
			met += 1
			if (hit as Vector3).distance_to(middle) < v.distance_to(middle):
				through += 1
	assert_gt(met, 100, "the shell is round him")
	assert_eq(through, 0, "corners of his head outside the shell")


func test_the_cage_stands_ahead_of_his_face() -> void:
	var nearest: float = -INF
	for v: Vector3 in _verts(KeeperMeshKit.Slot.SKIN):
		nearest = maxf(nearest, -v.z)
	# The cage's flat front, in by its fold.
	for v: Vector3 in _verts(KeeperMeshKit.Slot.CAGE):
		if absf(v.x) < 0.04 and -v.z < nearest:
			fail_test("a bar at %s behind his face" % v)
			return
	pass_test("ahead")


func test_the_neck_guard_rides_his_mask_and_his_collar() -> void:
	var arrays: Array = KeeperMask.neck_arrays()
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var collar: float = KeeperGear.half_extents(KeeperGear.Part.CHEST).y
	for i: int in verts.size():
		if bones[i * 4] == KeeperGear.Part.CHEST:
			assert_lt(verts[i].y, collar, "its foot is down inside the collar")
		else:
			assert_eq(bones[i * 4], KeeperGear.Part.MASK)
			assert_gt(verts[i].y, -_h.y, "its top is up inside the mask")
