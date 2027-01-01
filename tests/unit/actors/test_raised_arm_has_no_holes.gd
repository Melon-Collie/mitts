extends GutTest

# The body draws no back faces, so cloth wound the wrong way round, or folded over
# by a pose, is a hole he is seen through. Under a raised arm that is the front of
# the armpit, where the sleeve lies folded against the chest at the bind and opens
# out as the arm lifts.

const _UpperBone = SkaterMeshBuilder.UpperBone
# Arms as the game holds them, read off posed skaters: the upper arm and the
# forearm in the chest's frame, as a right arm's.
const _ARMS: Dictionary[String, Array] = {
	"celebrating, the stick arm": [Vector3(0.198, 0.266, -0.05), Vector3(-0.097, 0.311, -0.063)],
	"celebrating, the stick arm at its highest": [Vector3(0.327, 0.943, -0.062),
			Vector3(-0.162, 0.979, -0.127)],
	"straight up": [Vector3(0.0, 1.0, 0.0), Vector3(-0.16, 0.98, -0.13)],
	"celebrating, the fist": [Vector3(0.31, 0.143, 0.003), Vector3(-0.236, 0.223, -0.095)],
	"a jab at full reach": [Vector3(0.331, 0.006, -0.094), Vector3(0.284, 0.16, -0.101)],
	"a slapshot's wind-up": [Vector3(0.323, 0.091, -0.073), Vector3(-0.091, 0.306, -0.088)],
}
const _ELBOW_OUT := Vector3(1.0, -0.5, 0.0)
# Round the shoulder joint, bind space: the armhole and the sleeve's root.
const _ROOT := Vector3(0.2, 0.38, 0.0)
const _ROOT_RADIUS_M: float = 0.2
const _RAYS: int = 40
# A sliver at the bottom of a crease.
const _SLIVER_CM2: float = 1.0

var _skeleton: Skeleton3D = null
var _rig: SkaterConnectedRig = null


func before_each() -> void:
	_skeleton = SkaterBodySkeleton.new_body_skeleton()
	add_child_autofree(_skeleton)
	_skeleton.set_bone_pose(_UpperBone.TORSO,
			SkaterConnectedMesh.bind_rests()[SkaterConnectedMesh.Bind.TORSO])
	_rig = SkaterConnectedRig.new()
	_rig.build(_skeleton, null, GearModelRegistry.TUCK_NONE)


func _hold_both_arms(upper: Vector3, fore: Vector3) -> void:
	var girth: Vector3 = Vector3.ONE * SkaterConnectedMesh.BIND_SLEEVE_RADIUS_M
	# The top arm's bones are the right arm's, the bottom arm's the left's.
	for arm: Array in [
			[1.0, _UpperBone.TOP_UPPER_ARM, _UpperBone.TOP_FOREARM, _UpperBone.TOP_ELBOW],
			[-1.0, _UpperBone.BOTTOM_UPPER_ARM, _UpperBone.BOTTOM_FOREARM,
			_UpperBone.BOTTOM_ELBOW]]:
		var mirror := Vector3(arm[0], 1.0, 1.0)
		var shoulder: Vector3 = SkaterConnectedMesh.bind_arm(arm[0])[0]
		var elbow: Vector3 = shoulder + (upper * mirror).normalized() \
				* SkaterConnectedMesh.BIND_ARM_SEGMENT_M
		var hand: Vector3 = elbow + (fore * mirror).normalized() \
				* SkaterConnectedMesh.BIND_ARM_SEGMENT_M
		_skeleton.set_bone_pose(arm[1], SkaterArmPoses.segment_pose(shoulder, elbow, girth))
		_skeleton.set_bone_pose(arm[2], SkaterArmPoses.segment_pose(elbow, hand, girth))
		_skeleton.set_bone_pose(arm[3], SkaterArmPoses.elbow_pose(shoulder, elbow, hand,
				_ELBOW_OUT * mirror, Vector3.ONE))
	_rig.pose(1)


func _skinned(arrays: Array) -> PackedVector3Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var skin: Skin = SkaterConnectedMesh.shared_skin()
	var xforms: Array[Transform3D] = []
	for i: int in skin.get_bind_count():
		xforms.append(_skeleton.get_bone_global_pose(skin.get_bind_bone(i)) * skin.get_bind_pose(i))
	var out := PackedVector3Array()
	for v: int in verts.size():
		var p := Vector3.ZERO
		for k: int in range(v * 4, v * 4 + 4):
			if weights[k] > 0.0:
				p += xforms[bones[k]] * verts[v] * weights[k]
		out.append(p)
	return out


# The area (cm²) of the faces round both shoulders whose backs are seen from
# outside, each by the share of the way out from its back that nothing covers.
func _hole_cm2() -> float:
	var arrays: Array = SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE) \
			.surface_get_arrays(0)
	var bind: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var drawn: PackedVector3Array = _skinned(arrays)
	var body := TriangleMesh.new()
	body.create_from_faces(drawn)
	var total: float = 0.0
	for t: int in range(0, drawn.size(), 3):
		if bind[t].distance_to(_ROOT * Vector3(signf(bind[t].x), 1.0, 1.0)) > _ROOT_RADIUS_M:
			continue
		var n: Vector3 = (drawn[t + 2] - drawn[t]).cross(drawn[t + 1] - drawn[t])
		if n.length_squared() < 1e-14:
			continue
		var back: Vector3 = -n.normalized()
		var centre: Vector3 = (drawn[t] + drawn[t + 1] + drawn[t + 2]) / 3.0
		var open: float = 0.0
		var all: float = 0.0
		for i: int in _RAYS:
			# A Fibonacci sphere.
			var y: float = 1.0 - (float(i) + 0.5) * 2.0 / float(_RAYS)
			var turn: float = float(i) * PI * (3.0 - sqrt(5.0))
			var ray := Vector3(sqrt(1.0 - y * y) * cos(turn), y, sqrt(1.0 - y * y) * sin(turn))
			var square_on: float = ray.dot(back)
			if square_on < 0.1:
				continue
			all += square_on
			if body.intersect_ray(centre + ray * 0.0005, ray).is_empty():
				open += square_on
		total += n.length() * 0.5 * 1e4 * open / all
	return total


func test_a_raised_arm_shows_no_hole_at_the_armpit() -> void:
	for arm: String in _ARMS:
		_hold_both_arms(_ARMS[arm][0], _ARMS[arm][1])
		assert_lt(_hole_cm2(), _SLIVER_CM2, "%s: cm² of cloth seen from behind" % arm)


# Two faces that share an edge run it opposite ways round when both face out.
func test_every_face_of_the_loose_jersey_is_wound_with_its_neighbours() -> void:
	var verts: PackedVector3Array = SkaterConnectedMesh.shared_mesh(GearModelRegistry.TUCK_NONE) \
			.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var run: Dictionary[Array, bool] = {}
	var against: int = 0
	for t: int in range(0, verts.size(), 3):
		for c: int in 3:
			var edge: Array = [verts[t + c].snappedf(1e-5), verts[t + (c + 1) % 3].snappedf(1e-5)]
			if run.has(edge):
				against += 1
			run[edge] = true
	assert_eq(against, 0, "edges run the same way by both their faces")
