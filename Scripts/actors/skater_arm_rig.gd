class_name SkaterArmRig
extends RefCounted

# The upper half of the body skeleton: torso, the jersey's tail (TAIL, and its
# flaps below the belt, SkaterHemFlaps), pelvis, helmet, and both arms posed by
# IK from the hand markers.
#
# The shell parts hang from SPINE and the pelvis from WAIST, and are posed in
# their parent's frame exactly as they used to be in UpperBody's (see
# SkaterMeshBuilder.UpperBone). The arms are root bones posed in skeleton space —
# MeshRoot's, the space the UpperBody frame the hands hang under is placed in —
# so each one runs from the shoulder the spine actually put somewhere to the
# hand gameplay put somewhere, and the body is what gives.
#
# Pose = basis · scale, at position, each part stored separately: `_basis` is the
# authored rest rotation, `_scale` and `_pos` are the sizing seam's, and
# `_thickness` is the arm parts' own radius contract. Every write here is
# cosmetic — the hand and shoulder MARKERS are gameplay geometry Skater owns, and
# this file only reads them.

# Each arm's parts (top, bottom): upper arm, forearm, cuff, elbow, glove.
const _ARM_PARTS: Array[Array] = [
	[SkaterMeshBuilder.UpperBone.TOP_UPPER_ARM, SkaterMeshBuilder.UpperBone.TOP_FOREARM,
			SkaterMeshBuilder.UpperBone.TOP_CUFF, SkaterMeshBuilder.UpperBone.TOP_ELBOW,
			SkaterMeshBuilder.UpperBone.TOP_HAND],
	[SkaterMeshBuilder.UpperBone.BOTTOM_UPPER_ARM, SkaterMeshBuilder.UpperBone.BOTTOM_FOREARM,
			SkaterMeshBuilder.UpperBone.BOTTOM_CUFF, SkaterMeshBuilder.UpperBone.BOTTOM_ELBOW,
			SkaterMeshBuilder.UpperBone.BOTTOM_HAND],
]

var _skater: Skater
var _skeleton: Skeleton3D = null
# Per-part pose scale, except a bone's Z, which is its live length.
var _thickness: PackedVector3Array = PackedVector3Array()
var _basis: Array[Basis] = []
var _scale: PackedVector3Array = PackedVector3Array()
var _pos: PackedVector3Array = PackedVector3Array()
var _base_scale: PackedVector3Array = PackedVector3Array()
var _base_pos: PackedVector3Array = PackedVector3Array()
var _helmet_base_euler: Vector3 = Vector3.ZERO
var _head_attach: BoneAttachment3D = null
var _head_pieces: Array[MeshInstance3D] = []

# The gait's trunk texture (stride sway, weight shift, stance and check leans,
# the stagger wobble), applied to the shell bones on top of the spine. The
# helmet tips by only part of it, about the collar the whole of it carries
# (repose_bone) — players hold the head level while the shoulders work under
# it — roll hard-damped because it is the oscillating channel. 1.0 / 1.0 is
# rigid coupling.
var helmet_pitch_follow: float = 0.85
var helmet_roll_follow: float = 0.4

# The arm's C++ port, one per arm (top, bottom), which writes that arm's bones
# itself and eases its own elbow turn and fist roll. Absent without the
# extension; native_enabled lets the parity test take the GDScript path, which
# stays the reference.
var native_enabled: bool = true
var _native_arms: Array[RefCounted] = []
# NativeArmRig.pose's answers (its Result enum).
const _NATIVE_DEGENERATE: int = 0
const _NATIVE_POSE_ARGS: int = 10
const _NATIVE_SETTLING: int = 2
var _native_dirty: bool = true
var _trunk_texture := Basis.IDENTITY
var _trunk_texture_head := Basis.IDENTITY
var _trunk_texture_pitch: float = 0.0
var _trunk_texture_roll: float = 0.0
var _trunk_texture_yaw: float = 0.0
# The texture moved the shoulders the arms root on since the mesh pass last
# asked (take_retextured).
var _retextured: bool = false
# Each arm's elbow turn off its pole round the torso (SkaterArmPoses.steer_turn),
# as (turn, rate) in radians, eased so the elbow's speed stays continuous where
# the turn engages and where it reaches its stop — snapped there, an arm swept
# across the body jerked at both. Whether the ease is still moving, for the
# rebuild gate (take_steering).
var steer_omega: float = 20.0
var _steer := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
# The top fist's roll round the shaft (SkaterArmPoses.grip_roll), eased the
# same way: half round, the way it rolls changes sides. Indexed by arm as the
# steer is; the bottom's stays at rest.
var _roll := PackedVector2Array([Vector2.ZERO, Vector2.ZERO])
var _steering: bool = false
# The jersey tail's drape below the belt, and the tuck it was draped for.
var _hem := SkaterHemFlaps.new()
var _hem_tuck: int = -1


func setup(skater: Skater) -> void:
	_skater = skater


# Reads the scene-authored placement of the two shell parts out of the
# UpperBody subtree, seeds the body skeleton's upper bones from it, then frees
# those nodes — keeping Scenes/Skater.tscn the place the proportions are
# authored.
func build(skeleton: Skeleton3D) -> void:
	var count: int = SkaterMeshBuilder.UPPER_BONE_COUNT
	var upper_body: Node3D = _skater.upper_body
	_basis.resize(count)
	_scale.resize(count)
	_pos.resize(count)
	_base_scale.resize(count)
	_base_pos.resize(count)
	_skeleton = skeleton

	# A binary whose pose predates an argument takes the GDScript path.
	if ClassDB.class_exists(&"NativeArmRig") \
			and ClassDB.class_has_method(&"NativeArmRig", &"configure_torso") \
			and ClassDB.class_get_method_argument_count(&"NativeArmRig", &"pose") \
			== _NATIVE_POSE_ARGS:
		_native_arms = [ClassDB.instantiate(&"NativeArmRig") as RefCounted,
				ClassDB.instantiate(&"NativeArmRig") as RefCounted]
		for arm: int in 2:
			var bones := PackedInt32Array(_ARM_PARTS[arm])
			bones.append(SkaterBodySkeleton.SPINE_BONE)
			bones.append(SkaterMeshBuilder.UpperBone.TORSO)
			_native_arms[arm].bind(skeleton, bones)
			_native_arms[arm].configure_torso(
					PackedVector2Array(SkaterMeshBuilder.TORSO_PROFILE),
					PackedFloat64Array(SkaterMeshBuilder.TORSO_REAR_SWAY),
					PackedFloat64Array(SkaterMeshBuilder.TORSO_DEPTH),
					SkaterMeshBuilder.TORSO_XZ_SCALE.x, SkaterMeshBuilder.TORSO_XZ_SCALE.y,
					SkaterMeshBuilder.SLEEVE_RADIUS_M, SkaterArmPoses.STEER_CONTACT_M)
	# Torso and helmet: their placement is authored in the scene, so it is read
	# out and seeded onto their bones, same as the legs.
	for bone: int in [SkaterMeshBuilder.UpperBone.TORSO,
			SkaterMeshBuilder.UpperBone.HELMET]:
		var node: Node3D = upper_body.get_node(
				SkaterMeshBuilder.UPPER_BONE_NODE[bone]) as Node3D
		var xform: Transform3D = node.transform
		_basis[bone] = xform.basis.orthonormalized()
		_scale[bone] = xform.basis.get_scale()
		_pos[bone] = xform.origin
		_base_scale[bone] = _scale[bone]
		_base_pos[bone] = _pos[bone]
		repose_bone(bone)
		node.free()
	_helmet_base_euler = _basis[SkaterMeshBuilder.UpperBone.HELMET].get_euler()

	# The pelvis has no scene node to read: the skin's pants are authored in the
	# waist's own space (SkaterConnectedPants), so it rests at the identity the
	# sizing seam then scales about.
	var pelvis: int = SkaterMeshBuilder.UpperBone.PELVIS
	_basis[pelvis] = Basis.IDENTITY
	_scale[pelvis] = Vector3.ONE
	_pos[pelvis] = Vector3.ZERO
	_base_scale[pelvis] = Vector3.ONE
	_base_pos[pelvis] = Vector3.ZERO
	repose_bone(pelvis)

	_thickness.resize(count)
	var bone_radius: float = _skater.arm_mesh_thickness * 0.5
	set_bone_radius(SkaterMeshBuilder.UpperBone.TOP_UPPER_ARM, bone_radius)
	set_bone_radius(SkaterMeshBuilder.UpperBone.TOP_FOREARM, bone_radius)
	set_bone_radius(SkaterMeshBuilder.UpperBone.BOTTOM_UPPER_ARM, bone_radius)
	set_bone_radius(SkaterMeshBuilder.UpperBone.BOTTOM_FOREARM, bone_radius)
	set_ball_radius(SkaterMeshBuilder.UpperBone.TOP_ELBOW, _skater.elbow_sphere_radius)
	set_ball_radius(SkaterMeshBuilder.UpperBone.BOTTOM_ELBOW, _skater.elbow_sphere_radius)
	set_ball_radius(SkaterMeshBuilder.UpperBone.TOP_HAND, _skater.hand_sphere_radius)
	set_ball_radius(SkaterMeshBuilder.UpperBone.BOTTOM_HAND, _skater.hand_sphere_radius)
	var cuff_radius: float = _skater.arm_mesh_thickness * 0.6
	set_cuff_radius(SkaterMeshBuilder.UpperBone.TOP_CUFF, cuff_radius)
	set_cuff_radius(SkaterMeshBuilder.UpperBone.BOTTOM_CUFF, cuff_radius)

	# The gear style may have landed before the rig (spawn order is
	# registry-driven); now that the mesh and the helmet bone exist, dress them.
	apply_gear_meshes()


# ── Arm pose ─────────────────────────────────────────────────────────────────

# `delta` is the frame's, which the elbow's turn eases over; below 0 it lands at
# once, for the callers with no clock.
func update_top_arm(delta: float = -1.0) -> void:
	var hand: Vector3 = _skater.drawn_top_hand()
	_update_arm(0, delta, _skater.shoulder.position, hand, _grip_axis(hand),
			1.0 if _skater.is_left_handed else -1.0,
			SkaterMeshBuilder.UpperBone.TOP_UPPER_ARM,
			SkaterMeshBuilder.UpperBone.TOP_FOREARM,
			SkaterMeshBuilder.UpperBone.TOP_CUFF,
			SkaterMeshBuilder.UpperBone.TOP_ELBOW,
			SkaterMeshBuilder.UpperBone.TOP_HAND)


# The bottom glove rides the drawn shaft's bow: the marker stays on the straight
# gameplay stick, the hand goes where the bent shaft actually is.
func update_bottom_arm(delta: float = -1.0) -> void:
	var hand: Vector3 = _skater.bottom_hand.position
	var grip: Vector3 = _grip_axis(hand)
	if not _skater.gloves_off():
		hand += _skater.stick_bow_offset(hand)
	_update_arm(1, delta, _skater.bottom_shoulder.position, hand, grip,
			-1.0 if _skater.is_left_handed else 1.0,
			SkaterMeshBuilder.UpperBone.BOTTOM_UPPER_ARM,
			SkaterMeshBuilder.UpperBone.BOTTOM_FOREARM,
			SkaterMeshBuilder.UpperBone.BOTTOM_CUFF,
			SkaterMeshBuilder.UpperBone.BOTTOM_ELBOW,
			SkaterMeshBuilder.UpperBone.BOTTOM_HAND)


# The shaft's direction through a hand on the stick; with the gloves off, the
# axis that draws a bare fist thumb up (FightGuardRules.FIST_GRIP_AXIS).
func _grip_axis(hand: Vector3) -> Vector3:
	if _skater.gloves_off():
		return FightGuardRules.FIST_GRIP_AXIS
	return _skater.stick_grip_axis(hand)


# `grip_local` is the shaft's direction at this hand (upper-body space), ZERO for
# a hand off the stick.
func _update_arm(arm: int, delta: float, marker_local: Vector3, hand_local: Vector3,
		grip_local: Vector3,
		pole_sign: float, upper: int, forearm: int, cuff: int, elbow_bone: int,
		glove: int) -> void:
	if native_enabled and not _native_arms.is_empty() \
			and _native_update_arm(arm, delta, marker_local, hand_local, grip_local, pole_sign):
		return
	var spine: Transform3D = _skeleton.get_bone_global_pose(SkaterBodySkeleton.SPINE_BONE)
	var frame: Transform3D = _skater.drawn_upper_body()
	var hand_s: Vector3 = frame * hand_local
	var shoulder_s: Vector3 = arm_root(marker_local, hand_local)
	var pole_s: Vector3 = spine.basis * _arm_pole(marker_local, hand_local, pole_sign)
	var turn: float = _ease_steer(arm, delta, SkaterArmPoses.steer_turn(shoulder_s, hand_s,
			_skater.upper_arm_length, _skater.forearm_length, pole_s,
			spine.basis * Vector3(pole_sign, 0.0, 0.0),
			_skeleton.get_bone_global_pose(SkaterMeshBuilder.UpperBone.TORSO)))
	var elbow_s: Vector3 = SkaterArmPoses.turned_elbow(shoulder_s, hand_s,
			_skater.upper_arm_length, _skater.forearm_length, pole_s, turn)
	_pose_bone(upper, shoulder_s, elbow_s)
	_pose_bone(forearm, elbow_s, hand_s)
	_pose_cuff(cuff, elbow_s, hand_s)
	_pose_elbow(elbow_bone, shoulder_s, elbow_s, hand_s, elbow_s - shoulder_s)
	var shaft_s: Vector3 = frame.basis * grip_local
	var grip_deg: float = _skater.top_grip_angle_deg if arm == 0 \
			else _skater.bottom_grip_angle_deg
	# The bottom hand holds the shaft from underneath, palm up, as the plane grip
	# already has it, and lets it turn in the fingers; only the top fist rolls,
	# and it turns with the stick it grips (Skater.stick_roll).
	var roll: float = 0.0 if arm != 0 else _ease_roll(arm, delta,
			_grip_roll(shoulder_s, elbow_s, hand_s, shaft_s, grip_deg,
			SkaterArmPoses.knuckles_forward(_skater.is_left_handed))) - _skater.stick_roll()
	_pose_glove(glove, elbow_s, hand_s, shaft_s, grip_deg, roll)


func _ease_steer(arm: int, delta: float, target: float) -> float:
	return _ease(_steer, arm, delta, target)


func _ease_roll(arm: int, delta: float, target: float) -> float:
	return _ease(_roll, arm, delta, target)


# One of an arm's eased angles (turn, rate) toward `target`; landed at once with
# no clock.
func _ease(held_by_arm: PackedVector2Array, arm: int, delta: float, target: float) -> float:
	if delta < 0.0:
		held_by_arm[arm] = Vector2(target, 0.0)
		return target
	var held: Vector2 = held_by_arm[arm]
	var eased: Vector4 = BalanceRules.spring_step(Vector2(held.x, 0.0), Vector2(held.y, 0.0),
			Vector2(target, 0.0), steer_omega, delta)
	held_by_arm[arm] = Vector2(eased.x, eased.z)
	if absf(eased.x - target) > 0.0001 or absf(eased.z) > 0.001:
		_steering = true
	return eased.x


func _grip_roll(shoulder: Vector3, elbow: Vector3, hand: Vector3, shaft: Vector3,
		grip_deg: float, way: float) -> float:
	var forearm: Vector3 = hand - elbow
	if shaft == Vector3.ZERO or forearm.length_squared() < 0.0001:
		return 0.0
	return SkaterArmPoses.grip_roll(forearm.normalized(), shaft, deg_to_rad(grip_deg),
			deg_to_rad(_skater.wrist_ulnar_max_deg), deg_to_rad(_skater.wrist_radial_max_deg),
			SkaterArmPoses.neutral_thumb(shoulder, elbow, hand),
			deg_to_rad(_skater.forearm_twist_max_deg), deg_to_rad(_skater.wrist_flex_max_deg),
			way)


# Whether an elbow's turn was still easing at the last rebuild.
func take_steering() -> bool:
	var moving: bool = _steering
	_steering = false
	return moving


# _update_arm in C++ (NativeArmRig), bone writes included. False on a
# degenerate span, which the GDScript path's held poses answer instead.
func _native_update_arm(arm: int, delta: float, marker_local: Vector3, hand_local: Vector3,
		grip_local: Vector3, pole_sign: float) -> bool:
	if _native_dirty:
		_configure_native()
	var pole: Vector3 = _raised_pole(marker_local, hand_local)
	pole.x *= pole_sign
	var arm_len: float = _skater.upper_arm_length + _skater.forearm_length
	var result: int = _native_arms[arm].pose(marker_local, hand_local, grip_local,
			_skater.drawn_upper_body(), _trunk_texture, pole,
			Vector4(_skater.upper_arm_length, _skater.forearm_length,
			arm_len * _skater.arm_working_extension, _skater.shoulder_reach_m),
			Vector3(_skater.get_check_lead(), _skater.shoulder_offset,
			SkaterMeshBuilder.CUFF_HEIGHT_M * 0.5 + _skater.cuff_wrist_offset),
			Vector3(delta, SkaterArmPoses.knuckles_forward(_skater.is_left_handed)
			if arm == 0 else 0.0, pole_sign),
			-_skater.stick_roll() if arm == 0 else 0.0)
	if result == _NATIVE_SETTLING:
		_steering = true
	return result != _NATIVE_DEGENERATE


func _configure_native() -> void:
	_native_dirty = false
	var wrist := Vector4(deg_to_rad(_skater.wrist_ulnar_max_deg),
			deg_to_rad(_skater.wrist_radial_max_deg), deg_to_rad(_skater.wrist_flex_max_deg),
			deg_to_rad(_skater.forearm_twist_max_deg))
	for arm: int in 2:
		var parts: Array = _ARM_PARTS[arm]
		_native_arms[arm].configure(_thickness[parts[0]], _thickness[parts[1]],
				_thickness[parts[2]], _thickness[parts[3]], _thickness[parts[4]],
				deg_to_rad(_skater.top_grip_angle_deg if arm == 0 else _skater.bottom_grip_angle_deg),
				wrist, steer_omega)


# How far out to its side the pole swings for a hand raised past its shoulder
# (added to the pole's x), and the rise it comes on over: the up component of
# the shoulder→hand line, UpperBody's frame. A raised arm's elbow points out.
# Left on the hanging arm's pole, a hand rising in front of the chest passes
# the line straight away from that pole, where the elbow turns half round in a
# few frames.
const _RAISED_POLE_OUT: float = 0.45
const _RAISED_POLE_OVER := Vector2(-0.2, 0.8)
# What the pole takes for an arm folded shut (out, up, back), and the
# shoulder→hand span it comes on over, as a share of the arm's length. The
# hanging pole runs down and a little back, the line a fist drawn up into its
# armpit hangs on from its shoulder, and a folded arm's elbow stands a whole
# upper arm off that line: left there it turns half round as the fist passes.
# Swung back, the pole lies behind the shoulder, and the hands are held ahead
# of the trunk.
const _FOLDED_POLE := Vector3(0.1, 0.8, 0.8)
const _FOLDED_POLE_OVER := Vector2(0.65, 0.2)


# The elbow's pole on this arm's side, tucked by a check load.
func _arm_pole(marker_local: Vector3, hand_local: Vector3, pole_sign: float) -> Vector3:
	var pole_local: Vector3 = _raised_pole(marker_local, hand_local)
	pole_local.x *= pole_sign
	return CheckStanceRules.tucked_pole(pole_local, CheckStanceRules.side_load(
			_skater.get_check_lead(), signf(marker_local.x)))


# The pole of an arm from the shoulder at `marker_local` to `hand_local`
# (UpperBody's frame), x still away from the body.
func _raised_pole(marker_local: Vector3, hand_local: Vector3) -> Vector3:
	var pole: Vector3 = _skater.arm_pole_local
	var line: Vector3 = hand_local - marker_local
	var length: float = line.length()
	if length > 0.0001:
		pole.x += _RAISED_POLE_OUT * smoothstep(_RAISED_POLE_OVER.x, _RAISED_POLE_OVER.y,
				line.y / length)
		pole += _FOLDED_POLE * smoothstep(_FOLDED_POLE_OVER.x, _FOLDED_POLE_OVER.y,
				length / (_skater.upper_arm_length + _skater.forearm_length))
	return pole


# How far a point in skeleton space lies outside the jersey as the torso is
# posed now, metres, negative inside (SkaterMeshBuilder.torso_clearance).
func torso_clearance(point: Vector3) -> float:
	var torso: Transform3D = _skeleton.get_bone_global_pose(SkaterMeshBuilder.UpperBone.TORSO)
	return SkaterMeshBuilder.torso_clearance(torso.affine_inverse() * point) \
			* torso.basis.get_scale().x


# A shoulder MARKER's place on the visible trunk, in UpperBody's frame — where a
# reactive hand must stay within reach of. Before the rig is built, the marker.
func visible_shoulder(marker_local: Vector3) -> Vector3:
	if _skeleton == null:
		return marker_local
	var spine: Transform3D = _skeleton.get_bone_global_pose(SkaterBodySkeleton.SPINE_BONE)
	return _skater.drawn_upper_body().affine_inverse() \
			* (spine * _textured_shoulder(marker_local))


# Where an arm roots, in skeleton space: the shoulder on the visible trunk,
# drawn toward a hand past the arm's working length by the girdle's give
# (TwoBoneIK.reach_root).
func arm_root(marker_local: Vector3, hand_local: Vector3) -> Vector3:
	var spine: Transform3D = _skeleton.get_bone_global_pose(SkaterBodySkeleton.SPINE_BONE)
	return TwoBoneIK.reach_root(spine * _textured_shoulder(marker_local),
			_skater.drawn_upper_body() * hand_local,
			(_skater.upper_arm_length + _skater.forearm_length) * _skater.arm_working_extension,
			_skater.shoulder_reach_m)


# Where a shoulder MARKER actually sits on the visible trunk, in the spine's
# frame: once the trunk texture has rolled the shell and the check load-up has
# driven the leading shoulder forward.
#
# The arm has to be rooted here, not at the marker: the marker is gameplay
# geometry and never moves with the visible body, so an arm grown from it stays
# put while the shoulder it emerges from moves away. The HAND is untouched,
# so the blade keeps the position the IK solved and only the elbow re-solves;
# nothing gameplay reads changes.
func _textured_shoulder(marker_local: Vector3) -> Vector3:
	return _trunk_texture * (marker_local + _check_load_offset(signf(marker_local.x)))


# Load-up displacement of the shoulder on `side_sign`, zero on the trailing side
# and while nobody is committing.
func _check_load_offset(side_sign: float) -> Vector3:
	var lead: float = _skater.get_check_lead()
	if lead == 0.0:
		return Vector3.ZERO
	return CheckStanceRules.load_offset(
			CheckStanceRules.side_load(lead, side_sign),
			side_sign, _skater.shoulder_offset)


# One pose write per part, each a whole Transform3D built in skeleton space
# (SkaterArmPoses) — the arm bones are roots, so that is their pose space.
# Deliberately NOT position/scale/look_at on nodes: that trio costs six transform
# operations, two of which resolve the global chain, and at ten parts per skater
# this is the densest such site in the rig.
func _pose_bone(part: int, a: Vector3, b: Vector3) -> void:
	var span: Vector3 = b - a
	var length: float = span.length()
	var center: Vector3 = (a + b) * 0.5
	var bone_scale: Vector3 = _thickness[part]
	if length < 0.0001:
		# Degenerate span: move it, hold the orientation it already had. A pose
		# write replaces the whole transform, so "leave the basis alone" has to be
		# spelled out.
		var held: Transform3D = _skeleton.get_bone_pose(part)
		held.origin = center
		_skeleton.set_bone_pose(part, held)
		return
	_skeleton.set_bone_pose(part, SkaterArmPoses.segment_pose(a, b, bone_scale))


func _pose_elbow(part: int, shoulder: Vector3, elbow: Vector3, hand: Vector3,
		pole: Vector3) -> void:
	_skeleton.set_bone_pose(part, SkaterArmPoses.elbow_pose(shoulder, elbow, hand, pole,
			_thickness[part]))


# Positions the gloved fist at the hand; `grip` is the shaft through the fist
# toward the blade (skeleton space), ZERO off the stick.
func _pose_glove(part: int, elbow: Vector3, hand: Vector3, grip: Vector3,
		grip_angle_deg: float, roll: float = 0.0) -> void:
	var scale_v: Vector3 = _thickness[part]
	var dir: Vector3 = hand - elbow
	if dir.length_squared() < 0.0001:
		var held: Transform3D = _skeleton.get_bone_pose(part)
		held.origin = hand
		_skeleton.set_bone_pose(part, held)
		return
	var basis: Basis = SkaterArmPoses.glove_basis(dir.normalized(), grip,
			deg_to_rad(grip_angle_deg), deg_to_rad(_skater.wrist_ulnar_max_deg),
			deg_to_rad(_skater.wrist_radial_max_deg), roll)
	_skeleton.set_bone_pose(part, Transform3D(basis.scaled_local(scale_v), hand))


func _pose_cuff(part: int, elbow: Vector3, hand: Vector3) -> void:
	var scale_v: Vector3 = _thickness[part]
	var bone_dir: Vector3 = hand - elbow
	var bone_len: float = bone_dir.length()
	if bone_len < 0.0001:
		var held: Transform3D = _skeleton.get_bone_pose(part)
		held.origin = hand
		_skeleton.set_bone_pose(part, held)
		return
	_skeleton.set_bone_pose(part, SkaterArmPoses.cuff_pose(elbow, hand, scale_v,
			_skater.cuff_wrist_offset))


# ── Trunk texture and head ───────────────────────────────────────────────────

# Whether the trunk texture moved the shoulders since the last call.
func take_retextured() -> bool:
	var moved: bool = _retextured
	_retextured = false
	return moved


func set_trunk_texture(pitch_add: float, roll_add: float, yaw_add: float = 0.0) -> void:
	if is_equal_approx(pitch_add, _trunk_texture_pitch) \
			and is_equal_approx(roll_add, _trunk_texture_roll) \
			and is_equal_approx(yaw_add, _trunk_texture_yaw):
		return
	_trunk_texture_pitch = pitch_add
	_trunk_texture_roll = roll_add
	_trunk_texture_yaw = yaw_add
	_retextured = true
	_trunk_texture = Basis.from_euler(Vector3(pitch_add, yaw_add, roll_add))
	_trunk_texture_head = Basis.from_euler(Vector3(
			pitch_add * helmet_pitch_follow, 0.0, roll_add * helmet_roll_follow))
	repose_bone(SkaterMeshBuilder.UpperBone.TORSO)
	repose_bone(SkaterMeshBuilder.UpperBone.HELMET)


# Drapes the jersey's tail. It steps every frame, so a skater the camera picks
# up mid-swing is mid-swing; its bones are written only when drawn.
func update_hem(delta: float, on_camera: bool) -> void:
	_hem.update(delta, on_camera)


# The head's lerp toward its aim never lands exactly, so it would re-pose the
# helmet (and dirty the whole skeleton) every frame of an idle skater. Writes
# land only once the angle has moved this far (rad) from the last one written,
# so the drawn head is never further than this from the asked-for one.
const HEAD_ANGLE_EPS_RAD: float = 0.0001

var _head_angle_written: float = INF
var _head_nod_written: float = INF
# A nod tips the head and neck about the collar, this far under the helmet
# bone's origin (m) — where SkaterMeshBuilder.NECK_PROFILE sinks into the torso
# — so the neck stays in it rather than the head turning about its own middle;
# the shift that puts it there.
const _NOD_PIVOT_DROP_M: float = 0.17
var _head_nod_shift: Vector3 = Vector3.ZERO


# The collar in the spine's frame, as the trunk texture carries it: where the
# head tips from.
func collar() -> Vector3:
	return _trunk_texture * (_pos[SkaterMeshBuilder.UpperBone.HELMET]
			- Vector3(0.0, _NOD_PIVOT_DROP_M, 0.0))


func set_head_angle(angle: float, nod: float = 0.0) -> void:
	if absf(angle - _head_angle_written) < HEAD_ANGLE_EPS_RAD \
			and absf(nod - _head_nod_written) < HEAD_ANGLE_EPS_RAD:
		return
	_head_angle_written = angle
	_head_nod_written = nod
	_head_nod_shift = Basis(Vector3.UP, angle) * Vector3(0.0,
			_NOD_PIVOT_DROP_M * (cos(nod) - 1.0), -_NOD_PIVOT_DROP_M * sin(nod))
	_basis[SkaterMeshBuilder.UpperBone.HELMET] = Basis.from_euler(
			Vector3(_helmet_base_euler.x - nod, angle, _helmet_base_euler.z))
	repose_bone(SkaterMeshBuilder.UpperBone.HELMET)


func repose_bone(bone: int) -> void:
	var origin: Vector3 = _pos[bone]
	if bone == SkaterMeshBuilder.UpperBone.HELMET:
		origin += _head_nod_shift
	var pose := Transform3D(_basis[bone].scaled_local(_scale[bone]), origin)
	# The jersey's tail is the torso as the hips hold it: the same placement, hung
	# from the waist, so it takes neither the spine's fold nor the texture.
	if bone == SkaterMeshBuilder.UpperBone.TORSO:
		_skeleton.set_bone_pose(SkaterBodySkeleton.TAIL_BONE, pose)
	# The trunk texture rotates the upper-body SHELL about the trunk pivot (the
	# shell is posed in the spine's frame, so a zero-origin premultiply is that
	# pivot). Arm bones are excluded — they follow the hands. The helmet takes
	# the stabilized head share of the turn, about the collar the full texture
	# carries: turned about the trunk pivot instead, the share it holds back
	# slides the head off the collar by that angle times the trunk's height.
	if bone == SkaterMeshBuilder.UpperBone.TORSO:
		pose = Transform3D(_trunk_texture, Vector3.ZERO) * pose
	elif bone == SkaterMeshBuilder.UpperBone.HELMET:
		var rest: Vector3 = _pos[bone] - Vector3(0.0, _NOD_PIVOT_DROP_M, 0.0)
		pose = Transform3D(_trunk_texture_head * pose.basis,
				collar() + _trunk_texture_head * (pose.origin - rest))
	_skeleton.set_bone_pose(bone, pose)


# ── Gear meshes ──────────────────────────────────────────────────────────────
# The gear style's shapes: the upper mesh for the jersey's tuck, and the head
# pieces — the face gear, the hair and the brows, per-player meshes riding the
# HELMET bone, so they take its head turn and its head-bulk scale. Kept off the
# skinned mesh because the helmet assembly is shared by every skater; a null
# mesh is a bare head.

enum HeadPiece { FACE_GEAR, SCALP, FACIAL_HAIR, BROWS }


func apply_gear_meshes() -> void:
	if _skeleton == null:
		return
	if _head_attach == null:
		_head_attach = BoneAttachment3D.new()
		_head_attach.name = "HeadPieces"
		_skeleton.add_child(_head_attach)
		# bone_idx after add_child — the setter binds against the parent skeleton.
		_head_attach.bone_idx = SkaterMeshBuilder.UpperBone.HELMET
		for i: int in HeadPiece.size():
			var piece := MeshInstance3D.new()
			piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_head_attach.add_child(piece)
			_head_pieces.append(piece)
	var gear: GearStyleConfig = _skater.gear_style
	if _hem_tuck < 0:
		_hem.setup(_skater, _skeleton, gear.jersey_tuck)
	elif gear.jersey_tuck != _hem_tuck:
		_hem.set_tuck(gear.jersey_tuck)
	_hem_tuck = gear.jersey_tuck
	_head_pieces[HeadPiece.FACE_GEAR].mesh = SkaterMeshBuilder.shared_face_gear(gear.helmet_face)
	_head_pieces[HeadPiece.SCALP].mesh = SkaterHairMesh.shared_hair(gear.hair_style)
	_head_pieces[HeadPiece.FACIAL_HAIR].mesh = SkaterHairMesh.shared_facial_hair(gear.facial_hair)
	_head_pieces[HeadPiece.BROWS].mesh = SkaterHairMesh.shared_brows()


# One head piece's render node, for the uniform coordinator's paint and ghost
# fade. Null before the rig is built; its mesh is null while the piece is bare.
func head_piece(piece: HeadPiece) -> MeshInstance3D:
	return _head_pieces[piece] if piece < _head_pieces.size() else null


# ── Sizing seams ─────────────────────────────────────────────────────────────
# The scene-authored shell parts. Their arm siblings are placed by IK and
# sized through the radius seams below instead. Scale and position are applied
# in separate passes by SkaterAppearanceCoordinator (a part can take one, the
# other, or both), so each setter writes its own component and recomposes.
func set_bone_scale(bone: int, part_scale: Vector3) -> void:
	_native_dirty = true
	_scale[bone] = part_scale
	repose_bone(bone)


func set_bone_position(bone: int, pos: Vector3) -> void:
	_native_dirty = true
	_pos[bone] = pos
	repose_bone(bone)


func bone_base_scale(bone: int) -> Vector3:
	return _base_scale[bone]


func bone_base_position(bone: int) -> Vector3:
	return _base_pos[bone]


# Three radius setters because the three geometries have three scaling
# contracts. The stored vector is the part's whole pose scale except for a
# bone's Z, which is its live length.
func set_bone_radius(part: int, radius: float) -> void:
	_native_dirty = true
	_thickness[part] = Vector3(radius, radius, 1.0)


func set_ball_radius(part: int, radius: float) -> void:
	_native_dirty = true
	_thickness[part] = Vector3.ONE * radius


# The cuff ring's height is baked at its real size (the wrist placement offsets
# by it), so only its radius scales.
func set_cuff_radius(part: int, radius: float) -> void:
	_native_dirty = true
	_thickness[part] = Vector3(radius, 1.0, radius)


func ball_radius(part: int) -> float:
	return _thickness[part].x
