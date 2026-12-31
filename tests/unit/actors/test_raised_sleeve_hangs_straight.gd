extends GutTest

# A loose sleeve is cloth hung between the armhole and the elbow. With the arm
# raised its underside is drawn out from the flank, so the armhole's bottom
# stays on the chest it hangs from. Riding the shoulder's bones instead, the
# armhole's bottom and the sleeve's first rings swing up with the arm as a
# ball that the arm steps out of.
#
# Both arms are posed raised on a bare body skeleton, the trunk at its bind, and
# the right sleeve is skinned as drawn.

const _UpperBone = SkaterMeshBuilder.UpperBone
# The raised arm: out to the side and up, the forearm on up from the elbow.
const _UPPER_DIR := Vector3(0.75, 0.62, -0.2)
const _FORE_DIR := Vector3(-0.05, 0.98, -0.2)

var _skeleton: Skeleton3D = null
var _rig: SkaterConnectedRig = null


func before_each() -> void:
	_skeleton = SkaterBodySkeleton.new_body_skeleton()
	add_child_autofree(_skeleton)
	var rests: Array[Transform3D] = SkaterConnectedMesh.bind_rests()
	_skeleton.set_bone_pose(_UpperBone.TORSO, rests[SkaterConnectedMesh.Bind.TORSO])
	_rig = SkaterConnectedRig.new()
	_rig.build(_skeleton, null, GearModelRegistry.TUCK_NONE)
	var girth: Vector3 = Vector3.ONE * SkaterConnectedMesh.BIND_SLEEVE_RADIUS_M
	# The top arm's bones are the right arm's, the bottom arm's the left's.
	for arm: Array in [
			[1.0, _UpperBone.TOP_UPPER_ARM, _UpperBone.TOP_FOREARM, _UpperBone.TOP_ELBOW],
			[-1.0, _UpperBone.BOTTOM_UPPER_ARM, _UpperBone.BOTTOM_FOREARM,
			_UpperBone.BOTTOM_ELBOW]]:
		var mirror := Vector3(arm[0], 1.0, 1.0)
		var shoulder: Vector3 = SkaterConnectedMesh.bind_arm(arm[0])[0]
		var elbow: Vector3 = shoulder + (_UPPER_DIR * mirror).normalized() \
				* SkaterConnectedMesh.BIND_ARM_SEGMENT_M
		var hand: Vector3 = elbow + (_FORE_DIR * mirror).normalized() \
				* SkaterConnectedMesh.BIND_ARM_SEGMENT_M
		_skeleton.set_bone_pose(arm[1], SkaterArmPoses.segment_pose(shoulder, elbow, girth))
		_skeleton.set_bone_pose(arm[2], SkaterArmPoses.segment_pose(elbow, hand, girth))
		_skeleton.set_bone_pose(arm[3], SkaterArmPoses.elbow_pose(shoulder, elbow, hand,
				Vector3(arm[0], -0.5, 0.0), Vector3.ONE))
	_rig.pose(1)


# The right sleeve's vertices, at their bind and as skinned, skeleton space.
func _right_sleeve() -> Array[PackedVector3Array]:
	var arrays: Array = SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE) \
			.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var xforms: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		xforms.append(_skeleton.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var zone: int = SkaterConnectedMesh.zone(SkaterConnectedMesh.sleeve_surface(1.0))
	var bind := PackedVector3Array()
	var drawn := PackedVector3Array()
	for v: int in verts.size():
		if roundi(zones[v].x) != zone:
			continue
		var p := Vector3.ZERO
		for k: int in 4:
			if weights[v * 4 + k] > 0.0:
				p += (xforms[bones[v * 4 + k]] * verts[v]) * weights[v * 4 + k]
		bind.append(verts[v])
		drawn.append(p)
	return [bind, drawn]


# The torso's vertices at their bind, as a set.
func _torso_points() -> Dictionary:
	var arrays: Array = SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE) \
			.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var torso: int = SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.TORSO)
	var out: Dictionary = {}
	for v: int in verts.size():
		if roundi(zones[v].x) == torso:
			out[verts[v].snappedf(1e-4)] = true
	return out


func test_the_armholes_bottom_stays_on_the_chest() -> void:
	var sleeve: Array[PackedVector3Array] = _right_sleeve()
	var bind: PackedVector3Array = sleeve[0]
	# The armpit: the lowest vertex the sleeve shares with the torso.
	var seam: Dictionary = _torso_points()
	var armpit: int = -1
	for v: int in bind.size():
		if not seam.has(bind[v].snappedf(1e-4)):
			continue
		if armpit < 0 or bind[v].y < bind[armpit].y:
			armpit = v
	assert_gt(armpit, -1)
	assert_almost_eq(sleeve[1][armpit], bind[armpit], Vector3.ONE * 0.005,
			"the raised arm leaves the armpit where the chest holds it")



# How far the cloth hung under the raised right arm is lit from the way it is drawn
# facing, the mean over its quads by area, degrees.
func _underarm_lit_off_deg(mesh: ArrayMesh) -> float:
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var zones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var zone: int = SkaterConnectedMesh.zone(SkaterConnectedMesh.sleeve_surface(1.0))
	var off: float = 0.0
	var area: float = 0.0
	for t: int in range(0, verts.size(), 3):
		if roundi(zones[t].x) != zone or bones[t * 4] >= skin.get_bind_count():
			continue
		var hung: float = 0.0
		var lit := Vector3.ZERO
		var p := PackedVector3Array()
		for v: int in range(t, t + 3):
			var at := Vector3.ZERO
			for i: int in range(v * 4, v * 4 + 4):
				if weights[i] <= 0.0:
					continue
				var bone: Transform3D = _skeleton.get_bone_global_pose(skin.get_bind_bone(bones[i])) \
						* skin.get_bind_pose(bones[i])
				at += bone * verts[v] * weights[i]
				lit += bone.basis * normals[v] * weights[i]
				if bones[i] == SkaterConnectedMesh.Bind.TORSO:
					hung += weights[i] / 3.0
			p.append(at)
		var drawn: Vector3 = (p[2] - p[0]).cross(p[1] - p[0])
		if hung >= 0.5:
			off += rad_to_deg(lit.angle_to(drawn)) * drawn.length()
			area += drawn.length()
	return off / area


# The cloth under an arm lies in toward the ribs at the bind and keeps that turn on
# the chest's bone, so it is lit as if it faced into him, a glare under the arm,
# unless its lighting is turned the way a raised arm draws it.
func test_the_underarm_is_lit_the_way_it_faces() -> void:
	var as_laid: float = _underarm_lit_off_deg(
			SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE))
	var as_worn: float = _underarm_lit_off_deg(
			SkaterBodyMesh.shared_mesh(GearModelRegistry.TUCK_NONE))
	gut.p("lit off its facing: %.0f deg as laid, %.0f as worn" % [as_laid, as_worn])
	assert_lt(as_worn, as_laid * 0.6)
