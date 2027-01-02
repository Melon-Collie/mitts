extends GutTest

# His mask (KeeperMask) is drawn inside the box the puck meets, close round his
# face with none of him through it, and the neck guard joins it to the collar.

const TOUCH_M: float = 0.003

var _h: Vector3 = KeeperGear.half_extents(KeeperGear.Part.MASK)


func _verts(slot: int) -> PackedVector3Array:
	var mesh: ArrayMesh = KeeperGearMeshes.mesh(KeeperGear.Part.MASK)
	var s: int = KeeperMeshKit.surface_slots(mesh).find(slot)
	return mesh.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]


# Every club's goalie's head, beard and all, in the mask's box frame.
func _heads() -> Dictionary[String, PackedVector3Array]:
	var found: Dictionary[String, PackedVector3Array] = {}
	for slot: int in TeamColorRegistry.get_all_slots():
		var wearer: String = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(slot)).name
		var verts := PackedVector3Array()
		for surface: Array in KeeperMask.head_surfaces(wearer):
			verts.append_array(KeeperMask.head_place() * (surface[Mesh.ARRAY_VERTEX] as PackedVector3Array))
		found[wearer] = verts
	return found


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
	var heads: Dictionary[String, PackedVector3Array] = _heads()
	for wearer: String in heads:
		var through: int = 0
		var met: int = 0
		var seen: Dictionary[Vector3, bool] = {}
		for v: Vector3 in heads[wearer]:
			if seen.has(v):
				continue
			seen[v] = true
			for t: int in range(0, shell.size(), 3):
				var hit: Variant = Geometry3D.ray_intersects_triangle(middle, (v - middle).normalized(),
						shell[t], shell[t + 1], shell[t + 2])
				if hit == null:
					continue
				met += 1
				if (hit as Vector3).distance_to(middle) < v.distance_to(middle):
					through += 1
		assert_gt(met, 40, "the shell is round %s" % wearer)
		assert_eq(through, 0, "corners of %s's head outside the shell" % wearer)


func test_the_cage_stands_ahead_of_his_face() -> void:
	# The cage's flat front, in by its fold.
	var cage: float = INF
	for v: Vector3 in _verts(KeeperMeshKit.Slot.CAGE):
		if absf(v.x) < 0.04:
			cage = minf(cage, -v.z)
	var heads: Dictionary[String, PackedVector3Array] = _heads()
	for wearer: String in heads:
		var nearest: float = -INF
		for v: Vector3 in heads[wearer]:
			nearest = maxf(nearest, -v.z)
		assert_lt(nearest, cage, "%s's face behind the bars" % wearer)


func test_every_clubs_goalie_has_his_own_face() -> void:
	var faces: Dictionary[int, String] = {}
	for slot: int in TeamColorRegistry.get_all_slots():
		var wearer: String = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(slot)).name
		var code: int = BotIdentityRegistry.fallback_face_code(wearer)
		assert_false(faces.has(code), "%s has the face of %s" % [wearer, faces.get(code, "")])
		faces[code] = wearer


# His drawn face's vertices and colours, off the body's one surface.
func _drawn_face(keeper: Keeper) -> Array:
	var mesh: ArrayMesh = (keeper.find_child("BodyRig", true, false) as KeeperBodyRig).body_mesh().mesh
	var arrays: Array = mesh.surface_get_arrays(0)
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	for i: int in zones.size():
		if roundi(zones[i].x) == KeeperMeshKit.Slot.SKIN:
			verts.append((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)[i])
			colors.append((arrays[Mesh.ARRAY_COLOR] as PackedColorArray)[i])
	return [verts, colors]


func test_he_is_drawn_with_the_face_his_name_gives_him() -> void:
	var named_first := Keeper.new()
	named_first.apply_jersey_info("Leota", 61)
	add_child_autofree(named_first)
	var named_later := Keeper.new()
	add_child_autofree(named_later)
	named_later.apply_jersey_info("Falk", 68)
	assert_ne(_drawn_face(named_later), _drawn_face(named_first), "two men")
	named_later.apply_jersey_info("Leota", 61)
	assert_eq(_drawn_face(named_later), _drawn_face(named_first), "one man")
	# A right-catcher's gear is turned over, his face is not.
	named_later.skeleton.mirrored = true
	named_later.draw_now()
	assert_eq(_drawn_face(named_later), _drawn_face(named_first), "catching right")


func test_the_neck_guard_rides_his_mask_and_his_collar() -> void:
	var arrays: Array = KeeperMask.neck_arrays()
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var collar: float = KeeperGear.half_extents(KeeperGear.Part.CHEST).y
	var on_chest: int = 0
	for i: int in verts.size():
		if bones[i * 4] == KeeperGear.Part.CHEST:
			on_chest += 1
			assert_lt(verts[i].y, collar, "its foot is down inside the collar")
		else:
			assert_eq(bones[i * 4], KeeperGear.Part.MASK)
			assert_gt(verts[i].y, -_h.y, "its top is up inside the mask")
	assert_eq(on_chest * 2, verts.size(), "half of it rides each")
