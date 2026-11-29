extends GutTest

# The jersey is handed from the chest to the hips between the chest's last ring
# and the belt (SkaterJerseyHem.PIVOT_Y_M, tucked_hang). The fold pulls the
# chest away from the hips, and the cloth between stretches by that over the
# span it is handed over: over a short one the whole pull lands in one band and
# a kit's stripe across it thickens. At the front, the fold's inside, the hips'
# hold turns toward the chest as the trunk folds over (the FRONT deform bone),
# or the front sweeps down past the cloth the hips hold and turns inside out.
# Measured on the body skinned on the CPU at the centre's faceoff address, the
# deepest fold in play, and standing.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# The jersey from the chest (SkaterMeshBuilder's station 3) down to the belt,
# torso-local, where a tuck changes what carries the cloth.
const FROM_Y_M: float = 0.13
# How much more a tucked jersey's worst edge may stretch than the loose one's.
# The waistband holds a tucked back where a loose one rides up with the chest
# over the seat, so a fold stretches it more, most beside the armholes, where
# its blend cannot start any higher. Handed over in a band above the waistband
# instead it stretches 1.8 to 2.8 times the loose jersey's.
const STRETCH_MARGIN: float = 1.5
# The jersey's columns under each arm, off the back and the front: the
# armhole's middle three (SkaterConnectedMesh._ARMHOLE_COLUMN, 18° apart round
# the one at 90°), a degree short of the outer two.
const UNDER_ARM_FROM_DEG: float = 71.0


class StubGameState extends Node:
	var faceoff_prep: bool = true

	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return faceoff_prep

	func is_faceoff_prep() -> bool:
		return faceoff_prep


var _cull_was: bool = true


func before_all() -> void:
	_cull_was = SkaterCameraCull.enabled
	SkaterCameraCull.enabled = false


func after_all() -> void:
	SkaterCameraCull.enabled = _cull_was


func _skater(tuck: int, address: bool) -> Skater:
	var state := StubGameState.new()
	state.faceoff_prep = address
	add_child_autofree(state)
	var puck: Puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.set_process(false)
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	skater.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child_autofree(skater)
	skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	skater.set_physics_process(false)
	skater.set_process(false)
	skater.is_faceoff_center = address
	var gear := GearStyleConfig.new()
	gear.jersey_tuck = tuck
	skater.set_gear_style(gear)
	var c := SkaterController.new()
	add_child_autofree(c)
	c.set_physics_process(false)
	c.set_process(false)
	c.setup(skater, puck, state)
	c.apply_attributes(PlayerAttributes.new())
	var target := Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	var input := InputState.new()
	input.delta = DT
	input.mouse_world_pos = Vector3(0.0, 0.0, -c.faceoff_center_distance())
	if address:
		c.begin_approach(target + Vector3(-1.5, 0.0, 7.0), target, Vector2(0.0, -1.0), 1.0)
	for _i: int in 240:
		input.host_timestamp += DT
		if address:
			if not c.tick_faceoff_approach(DT):
				skater.velocity = Vector3.ZERO
				c.apply_blade_aim_only(input, DT)
		else:
			c._process_input(input, DT)
		skater._physics_process(DT)
		skater._process(DT)
	return skater


# The worst stretch of any jersey edge between FROM_Y_M and the belt, posed
# over rest.
func _worst_stretch(tuck: int, address: bool) -> float:
	var skater: Skater = _skater(tuck, address)
	var body: Skeleton3D = skater._arms._skeleton
	var a: Array = SkaterConnectedMesh.shared_mesh(tuck).surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var zones: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var xforms: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		xforms.append(body.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var lift: float = SkaterConnectedMesh._TORSO_Y_M
	var worst: float = 0.0
	for t: int in range(0, verts.size(), 3):
		if roundi(zones[t].x) != torso:
			continue
		var inside: bool = true
		for c: int in 3:
			var y: float = verts[t + c].y - lift
			inside = inside and y <= FROM_Y_M + 1e-4 and y >= SkaterJerseyHem.BELT_Y_M - 1e-4
		if not inside:
			continue
		var posed: Array[Vector3] = []
		for c: int in 3:
			var v: int = t + c
			var p := Vector3.ZERO
			for j: int in 4:
				var w: float = weights[v * 4 + j]
				if w > 0.0:
					p += xforms[bones[v * 4 + j]] * verts[v] * w
			posed.append(p)
		for c: int in 3:
			var rest_len: float = verts[t + c].distance_to(verts[t + (c + 1) % 3])
			if rest_len > 1e-4:
				worst = maxf(worst, posed[c].distance_to(posed[(c + 1) % 3]) / rest_len)
	return worst


func _assert_no_more_stretch(tuck: int, address: bool, what: String) -> void:
	var loose: float = _worst_stretch(GearModelRegistry.TUCK_NONE, address)
	var tucked: float = _worst_stretch(tuck, address)
	assert_lt(tucked, loose * STRETCH_MARGIN,
			"%s: the tucked jersey's worst edge stretches %.2f×, the loose one's %.2f×"
			% [what, tucked, loose])


func test_a_full_tuck_stretches_the_jersey_no_more_than_loose_over_the_dot() -> void:
	_assert_no_more_stretch(GearModelRegistry.TUCK_FULL, true, "full tuck, address")


func test_a_corner_tuck_stretches_the_jersey_no_more_than_loose_over_the_dot() -> void:
	_assert_no_more_stretch(GearModelRegistry.TUCK_RIGHT, true, "corner tuck, address")


func test_a_corner_tuck_stretches_the_jersey_no_more_than_loose_standing() -> void:
	_assert_no_more_stretch(GearModelRegistry.TUCK_RIGHT, false, "corner tuck, standing")


func test_a_full_tuck_stretches_the_jersey_no_more_than_loose_standing() -> void:
	_assert_no_more_stretch(GearModelRegistry.TUCK_FULL, false, "full tuck, standing")


# The handover starts at the chest's last ring, the one under the armholes.
func test_the_jersey_leaves_the_chest_at_its_last_ring() -> void:
	var chest: Array[Vector3] = SkaterConnectedMesh._CHEST
	assert_almost_eq(SkaterJerseyHem.PIVOT_Y_M, chest[chest.size() - 1].x, 1e-6)


# A tucked jersey's blend rises off the side from the armhole's first column
# before the one at 90° (the wearer's right's, SkaterConnectedMesh's lathe
# angle: 0 at the back).
func test_the_tucked_blend_rises_from_under_the_arm() -> void:
	var column_deg: float = 360.0 / float(SkaterConnectedMesh.TAIL_COLUMNS)
	var under_arm: float = column_deg * float(SkaterConnectedMesh._ARMHOLE_COLUMN[1] - 1) \
			+ 360.0 * SkaterMeshBuilder.TORSO_U_PHASE
	assert_almost_eq(rad_to_deg(SkaterJerseyHem.UNDER_ARM_FROM_RAD), under_arm, 1e-4)


# The sleeves hang from the chest (SleeveHang), so under the arms no ring the
# armhole touches, nor the ring under it, rides the hips, however the jersey is
# tucked; a loose jersey's chest rides the chest alone all round.
func test_no_ring_at_the_armholes_rides_the_hips() -> void:
	var lift: float = SkaterConnectedMesh._TORSO_Y_M
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	for tuck: int in GearModelRegistry.tuck_count():
		var a: Array = SkaterConnectedMesh.shared_mesh(tuck).surface_get_arrays(0)
		var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
		var zones: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var riding: int = 0
		for v: int in verts.size():
			if roundi(zones[v].x) != torso or verts[v].y - lift < SkaterJerseyHem.PIVOT_Y_M - 1e-5:
				continue
			var off_back: float = absf(rad_to_deg(atan2(verts[v].x, verts[v].z)))
			if tuck != GearModelRegistry.TUCK_NONE and (off_back < UNDER_ARM_FROM_DEG
					or off_back > 180.0 - UNDER_ARM_FROM_DEG):
				continue
			for j: int in 4:
				if bones[v * 4 + j] == SkaterConnectedMesh.Bind.TAIL and weights[v * 4 + j] > 0.0:
					riding += 1
		assert_eq(riding, 0, "tuck %d: jersey vertices at or above the chest's last ring on the hips" % tuck)


# Jersey faces above the belt the skin turns inside out: posed facing against
# the facing its heaviest bone gives it.
func _inside_out_above_the_belt(skater: Skater) -> int:
	var body: Skeleton3D = skater._arms._skeleton
	var a: Array = SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE).surface_get_arrays(0)
	var verts: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = a[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = a[Mesh.ARRAY_WEIGHTS]
	var zones: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var xforms: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		xforms.append(body.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var belt: float = SkaterJerseyHem.BELT_Y_M + SkaterConnectedMesh._TORSO_Y_M + 1e-4
	var count: int = 0
	for t: int in range(0, verts.size(), 3):
		if roundi(zones[t].x) != torso or minf(verts[t].y, minf(verts[t + 1].y, verts[t + 2].y)) < belt:
			continue
		var posed: Array[Vector3] = []
		var turn := Basis()
		var heaviest: float = -1.0
		for c: int in 3:
			var v: int = t + c
			var p := Vector3.ZERO
			for j: int in 4:
				var w: float = weights[v * 4 + j]
				if w > 0.0:
					p += xforms[bones[v * 4 + j]] * verts[v] * w
					if w > heaviest:
						heaviest = w
						turn = xforms[bones[v * 4 + j]].basis
			posed.append(p)
		var n: Vector3 = (posed[2] - posed[0]).cross(posed[1] - posed[0])
		var rest: Vector3 = (verts[t + 2] - verts[t]).cross(verts[t + 1] - verts[t])
		if n.length_squared() > 1e-12 and n.dot(turn * rest) < 0.0:
			count += 1
	return count


# Over the dot the chest is pitched about 54° off the hips. Hung from the chest
# there, the loose front turns far fewer faces inside out than held by the
# hips, as it is upright.
func test_a_deep_fold_hangs_the_front_from_the_chest() -> void:
	var skater: Skater = _skater(GearModelRegistry.TUCK_NONE, true)
	var hung: int = _inside_out_above_the_belt(skater)
	var body: Skeleton3D = skater._arms._skeleton
	body.set_bone_pose(SkaterBodySkeleton.deform_bone(SkaterConnectedMesh.Deform.FRONT),
			body.get_bone_global_pose(SkaterBodySkeleton.TAIL_BONE))
	var held: int = _inside_out_above_the_belt(skater)
	assert_lt(hung * 2, held,
			"faces inside out above the belt: %d hung from the chest, %d held by the hips" % [hung, held])


# Standing, the front stays with the hips: the fold has not begun to carry it.
func test_standing_the_front_rides_the_hips() -> void:
	var skater: Skater = _skater(GearModelRegistry.TUCK_NONE, false)
	var body: Skeleton3D = skater._arms._skeleton
	var front: Transform3D = body.get_bone_global_pose(
			SkaterBodySkeleton.deform_bone(SkaterConnectedMesh.Deform.FRONT))
	var tail: Transform3D = body.get_bone_global_pose(SkaterBodySkeleton.TAIL_BONE)
	assert_lt(front.origin.distance_to(tail.origin), 0.005)
