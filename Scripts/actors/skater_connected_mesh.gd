class_name SkaterConnectedMesh
extends RefCounted

# The skater's body as one connected skin. The jersey grows its sleeves out of
# armholes in the torso, the pants split into both legs at the crotch, and each
# leg runs on through the knee into the sock. Every joint is blended across the
# bones either side of it; the elbow pad and the knee guard are bulges in the
# fabric. The helmet, the gloves and the skates are rigid parts on their bones
# (SkaterRigidParts).
#
# The mesh is authored in a BIND POSE, the body as SkaterBodySkeleton holds it
# with HIPS, WAIST and SPINE at identity (the space the scene authors UpperBody's
# and LowerBody's parts in, both at rest), the legs straight and the arms in the
# hang below (_BIND_*). Each bind's inverse rest is its bone's global pose there,
# so a vertex weighted to several bones goes where each of them carries it, and
# a skinned vertex is the blend of those. Every existing bone it rides is posed
# by the rigs as before; the sleeves and knees add deform bones of their own
# (SkaterConnectedRig), because the arm bones roll from world up and the elbow
# needs both its halves turning about one hinge.

# Preview only (tools/body_preview.gd --pants): the pants alone, the jersey and
# its sleeves left off so the pants can be seen.
static var preview_pants_only: bool = false

# Deform bones, appended to the body skeleton past its tail columns
# (SkaterBodySkeleton.deform_bone). Per side: the upper arm from the shoulder,
# the elbow's middle (half the bend, so the joint does not collapse), the
# forearm from the elbow; then each knee's middle, a child of its LEG bone; then
# each shoulder's middle, two thirds of the way from the chest to the upper arm,
# for the same reason as the elbow's; then each shoulder girdle, the third of
# the arm's swing the collarbone and the shoulder blade take (the scapulohumeral
# rhythm), which the armhole and the top of the shoulder ride; then the neck's
# foot, which the rigid parts' neck stands in the collar on (SkaterRigidParts);
# last, the jersey's front as a fold carries it: the hips' placement turned
# toward the chest's as far as the trunk folds over (SkaterJerseyHem.front_follow).
enum Deform {
	UPPER_L, ELBOW_L, FORE_L, UPPER_R, ELBOW_R, FORE_R, KNEE_L, KNEE_R, SHOULDER_L, SHOULDER_R,
	GIRDLE_L, GIRDLE_R, NECK_FOOT, FRONT,
}
const DEFORM_COUNT: int = 14
# The share of the arm's swing off the chest the shoulder's middle turns by,
# and the girdle's: little with the arm down, rising as it lifts — the
# collarbone and shoulder blade only come up with an arm raised, and the
# armpit's cloth, which rides the girdle, must go up with the arm but never
# fold into the chest when it comes down. Between the two the girdle eases by
# how far the arm's direction has risen against the chest from the bind's.
const SHOULDER_SWING_SHARE: float = 2.0 / 3.0
const GIRDLE_SWING_SHARE := Vector2(0.1, 0.6)   # arm hanging, arm overhead
const GIRDLE_RISE_SPAN := Vector2(-0.2, 1.0)

# The skin's binds: the bone and its rest in the bind pose, by index.
enum Bind {
	TORSO, TAIL, PELVIS, THIGH_L, THIGH_R, SOCK_L, SOCK_R, KNEE_L, KNEE_R,
	UPPER_L, ELBOW_L, FORE_L, UPPER_R, ELBOW_R, FORE_R, SHOULDER_L, SHOULDER_R,
	GIRDLE_L, GIRDLE_R, FRONT, COLUMN_BASE,
}

# Where the scene authors the parts this skin rides, at rest (Scenes/Skater.tscn:
# UpperBodyMesh, LegL/R, ThighL/R, ShinL/R, SockL/R), bind space.
const _TORSO_Y_M: float = 0.245
const _HIP := Vector3(0.13, -0.02, 0.0)
const _THIGH_DROP_M: float = 0.24
const _KNEE_DROP_M: float = 0.42
const _SOCK_DROP_M: float = 0.19

# The arms' bind hang, right side (the left mirrors it): from the shoulder
# marker's rest place (Skater.shoulder_offset, shoulder_height) the upper arm
# out and forward, about 35° off straight down, the forearm bent on toward the
# front. The middle of the range the IK asks for — hanging at the sides,
# reaching for the stick, up over the head for a slapshot — so none of it is
# far from the bind.
const _BIND_SHOULDER := Vector3(0.18, 0.45, 0.0)
const _BIND_UPPER_DIR := Vector3(0.55, -0.85, -0.3)
const _BIND_FORE_DIR := Vector3(0.15, -0.45, -0.88)
# Skater.upper_arm_length / forearm_length and the sleeve's radius at their
# defaults: a deform bone's scale is the live arm over these.
const BIND_ARM_SEGMENT_M: float = 0.33
const BIND_SLEEVE_RADIUS_M: float = SkaterMeshBuilder.SLEEVE_RADIUS_M

# The jersey has twice the torso stations' sides all the way down
# (SkaterMeshBuilder.TORSO_SIDES, whose stations it runs through at the waist),
# and SkaterHemFlaps drapes its tail below the belt in as many columns, on bones
# of their own (SkaterBodySkeleton.column_bone).
const _CHEST_SIDES: int = 2 * SkaterMeshBuilder.TORSO_SIDES
const TAIL_COLUMNS: int = _CHEST_SIDES
const LIMB_SIDES: int = 12

# The jersey above the belt, torso-local (y, radius, rear sway), every ring the
# rig's own section (SkaterMeshBuilder.TORSO_XZ_SCALE, TORSO_DEPTH) at its own size: rings of one shape make planar
# quads between them, and a skin shaded flat by its drawn faces shows every quad
# that is not as a fold. Broad over the pads, in to the waist. Through the
# waist the rig's own stations take over (`_RIG_STATIONS`, vertex for vertex the
# rig's rings at every other column, so the jersey's tail and its tuck are the
# rig's), with a ring between each two, and on down the tail to the hem. Rings
# 1–3 are the armhole's top, middle and bottom.
const _CHEST: Array[Vector3] = [
	Vector3(0.275, 0.115, 0.0),   # collar
	Vector3(0.262, 0.200, 0.0),   # the shoulders' flat top: the armhole's top row
	Vector3(0.165, 0.228, 0.0),
	Vector3(0.075, 0.222, 0.002), # under the arm: its bottom row
	Vector3(0.025, 0.216, 0.004),
]
# SkaterMeshBuilder's torso stations the chest runs on through (waist, where a
# tuck's blouse starts, the ring that blouses widest), then the tail's from the
# belt to the hem.
const _RIG_STATIONS: Array[int] = [4, 5, 6]
const _BELT_STATION: int = SkaterMeshBuilder.TORSO_BELT_STATION
const _LAST_TORSO_STATION: int = SkaterMeshBuilder.TORSO_HEM_STATION
# How much of its length below the belt the hem beside a tucked corner is taken
# up by: short of all of it, so a flap keeps some length to swing.
const _TAIL_LIFT_MAX: float = 0.95
# Of the length a lifted column is taken up by, the share that goes into a fold
# against the body, its pattern out of sight; the rest is drawn up the column,
# its stripes following the hem up to the corner.
const _TAIL_FOLD_SHARE: float = 0.6
# The neckline (the chest's first ring): this much higher than the ring's
# nominal height round the back and sides, scooped this far below that at the
# front, rounding off over this angle either side of straight ahead — close
# round the neck's foot, a crew collar rather than a V.
const _NECK_RISE_M: float = 0.012
const _NECK_SCOOP_DEPTH_M: float = 0.024
const _NECK_SCOOP_HALF_ANGLE: float = deg_to_rad(75.0)
# The shoulders' ring falls away from the neck at the chest and the back (this
# much at straight ahead and straight behind), so the top slopes off the neck
# rather than sitting flat; its sides are the armholes' and keep their place.
const _UPPER_CHEST_DROP_M: float = 0.035
const _UPPER_BACK_DROP_M: float = 0.015
# The collar: a band standing round the neckline, this far in and up from it,
# painted the kit's collar on the torso texture's top cap; inside it the
# collar's colour runs down into the V to the neck's foot (torso-local, under
# the rig's neck), so only the neck's own column shows skin.
const _COLLAR_INSET_M: float = 0.008
const _COLLAR_RISE_M: float = 0.016
const _NECK_FOOT_Y_M: float = 0.265
const _ARMHOLE_TOP: int = 1
# The chest's column under each arm (its vertex at ±90°), left then right; the
# armhole is the 2 × 4 facets round it.
const _ARMHOLE_COLUMN: Array[int] = [14, 4]
const _ARMHOLE_HALF_WIDTH: int = 2
# The armhole, bind space (right side): a hockey jersey's, its seam running
# from the shoulders' flat top down to under the arm, near upright, so the
# torso carries the shoulder's top out level from the neck and the sleeve
# leaves it at the side. A loop (centre, half sizes across and along the seam)
# tipped `_ARMHOLE_TILT` from facing straight out toward facing up. Its centre
# is out at the pads' edge and just under the shoulder joint, so the seam's top
# meets the shoulders' flat top wherever the joint is.
const _ARMHOLE_CENTRE := Vector3(0.215, _BIND_SHOULDER.y - 0.035, 0.0)
const _ARMHOLE_RADII := Vector2(0.125, 0.100)   # across (z), along the seam
const _ARMHOLE_TILT: float = 0.15
# (degrees off the back, half width's share, half depth's share)
const _SECTION_CORNERS: Array[Vector3] = [
	Vector3(0.0, 0.0, 0.95), Vector3(36.0, 0.62, 0.95), Vector3(72.0, 1.0, 0.36),
	Vector3(108.0, 1.0, -0.36), Vector3(144.0, 0.60, -0.95), Vector3(180.0, 0.0, -0.95),
]
const _PLANE_KNOTS_Y: Array[float] = [0.165, 0.0, -0.150, -0.350]
# How far the chest's vertices over each armhole ride the shoulder girdle,
# column by column: the trapezius, which takes the shrug. The armhole itself
# rides it wholly until the sleeve is hung from it (SleeveHang), and the chest
# under it stays the chest's, where the sleeve hangs from.
const _TRAP_GIRDLE: Array[float] = [0.05, 0.1, 0.15, 0.1, 0.05]

# The sleeve, out from the armhole's seam: rings along the arm, each (s along
# its segment, radius, its share on the elbow's middle). The first is joined to
# the seam. The elbow's turn is spread over ~25 cm of sleeve, eased in and out,
# each ring built turned by its share (_round_elbow), so the bend is a curve
# rather than a crease — a cloth sleeve over a pad, not a hinge.
# The shoulder's cap: over the top of the arm the ring between the seam and the
# first ring stands out from the seam's top (this far out, this far down), so
# the shoulder's top runs on level to the arm's outside and turns down there,
# as over a shoulder pad, rather than sloping straight from the seam to the
# arm. `_CAP_OVER` is where up the seam's height (0 its middle, 1 its top) the
# cap eases in, and `_CAP_GIRDLE` the cap's share on the girdle, which keeps it
# up where an arm hangs.
const _CAP_REACH_M := Vector2(0.060, 0.012)
const _CAP_OVER := Vector2(0.2, 0.8)
const _CAP_GIRDLE: float = 0.8
const _UPPER_RINGS: Array[Vector3] = [
	Vector3(0.12, 0.100, 0.0), Vector3(0.17, 0.0964, 0.0), Vector3(0.205, 0.0939, 0.08),
	Vector3(0.24, 0.0914, 0.25), Vector3(0.275, 0.0889, 0.5), Vector3(0.305, 0.0868, 0.8),
]
const _ELBOW_RADIUS_M: float = 0.085
# The pad under the sleeve, out the back of the bend: this much at the joint,
# and on the rings either side by their share on the elbow's middle, so it is
# a rounded swell over the bend rather than a point at it.
const _ELBOW_PAD_M: float = 0.026
const _FORE_RINGS: Array[Vector3] = [
	Vector3(0.025, 0.0828, 0.8), Vector3(0.055, 0.0801, 0.5), Vector3(0.09, 0.0770, 0.25),
	Vector3(0.125, 0.0739, 0.08), Vector3(0.17, 0.0698, 0.0), Vector3(0.21, 0.065, 0.0),
	Vector3(0.26, 0.050, 0.0),
]
const _FORE_END_M: float = 0.28
const _CORNER_OUT: float = 1.06

const _UpperSurface = SkaterMeshBuilder.UpperSurface

static var _cache: Dictionary = {}
static var _skin: Skin = null


# ── The skin ─────────────────────────────────────────────────────────────────

static func shared_skin() -> Skin:
	if _skin == null:
		_skin = Skin.new()
		var rests: Array[Transform3D] = bind_rests()
		var bones: PackedInt32Array = bind_bones()
		for i: int in bones.size():
			_skin.add_bind(bones[i], rests[i].affine_inverse())
	return _skin


# The body skeleton's bone per bind.
static func bind_bones() -> PackedInt32Array:
	var off: int = SkaterBodySkeleton.LEG_BONE_OFFSET
	var bones := PackedInt32Array([
		SkaterMeshBuilder.UpperBone.TORSO, SkaterBodySkeleton.TAIL_BONE,
		SkaterMeshBuilder.UpperBone.PELVIS,
		off + SkaterMeshBuilder.LegBone.THIGH_L, off + SkaterMeshBuilder.LegBone.THIGH_R,
		off + SkaterMeshBuilder.LegBone.SOCK_L, off + SkaterMeshBuilder.LegBone.SOCK_R,
		SkaterBodySkeleton.deform_bone(Deform.KNEE_L), SkaterBodySkeleton.deform_bone(Deform.KNEE_R),
	])
	for d: int in [Deform.UPPER_L, Deform.ELBOW_L, Deform.FORE_L,
			Deform.UPPER_R, Deform.ELBOW_R, Deform.FORE_R]:
		bones.append(SkaterBodySkeleton.deform_bone(d))
	bones.append(SkaterBodySkeleton.deform_bone(Deform.SHOULDER_L))
	bones.append(SkaterBodySkeleton.deform_bone(Deform.SHOULDER_R))
	bones.append(SkaterBodySkeleton.deform_bone(Deform.GIRDLE_L))
	bones.append(SkaterBodySkeleton.deform_bone(Deform.GIRDLE_R))
	bones.append(SkaterBodySkeleton.deform_bone(Deform.FRONT))
	for column: int in TAIL_COLUMNS:
		for joint: int in 2:
			bones.append(SkaterBodySkeleton.column_bone(column, joint))
	return bones


# Each bind's bone in the bind pose, bind space.
static func bind_rests() -> Array[Transform3D]:
	var torso := Transform3D(Basis.IDENTITY, Vector3(0.0, _TORSO_Y_M, 0.0))
	var rests: Array[Transform3D] = [torso, torso, Transform3D.IDENTITY]
	for side: float in [-1.0, 1.0]:
		rests.append(Transform3D(Basis.IDENTITY, hip(side) + Vector3.DOWN * _THIGH_DROP_M))
	for side: float in [-1.0, 1.0]:
		rests.append(Transform3D(Basis.IDENTITY,
				hip(side) + Vector3.DOWN * (_KNEE_DROP_M + _SOCK_DROP_M)))
	for side: float in [-1.0, 1.0]:
		rests.append(Transform3D(Basis.IDENTITY, _knee(side)))
	for side: float in [-1.0, 1.0]:
		rests.append_array(sleeve_frames(bind_arm(side)))
	for i: int in 2:
		for side: float in [-1.0, 1.0]:
			rests.append(Transform3D(Basis.IDENTITY, bind_arm(side)[0]))
	rests.append(torso)
	# The tail's columns hang, at rest, exactly where the torso holds them
	# (SkaterHemFlaps: the rest drape is the skin's own tail rings).
	for i: int in 2 * TAIL_COLUMNS:
		rests.append(torso)
	return rests


# The arm's joints in the bind pose on `side` (-1 left): shoulder, elbow, hand,
# and the elbow's hinge as SkaterArmRig poses the ELBOW bone (its local Z: along
# the arm's chord crossed with the way the elbow points).
static func bind_arm(side: float) -> Array[Vector3]:
	var mirror := Vector3(side, 1.0, 1.0)
	var shoulder: Vector3 = _BIND_SHOULDER * mirror
	var elbow: Vector3 = shoulder + (_BIND_UPPER_DIR * mirror).normalized() * BIND_ARM_SEGMENT_M
	var hand: Vector3 = elbow + (_BIND_FORE_DIR * mirror).normalized() * BIND_ARM_SEGMENT_M
	var along: Vector3 = (hand - shoulder).normalized()
	var out: Vector3 = elbow - shoulder
	out = (out - along * out.dot(along)).normalized()
	return [shoulder, elbow, hand, along.cross(out)]


# The sleeve's three frames over an arm's joints (bind_arm's layout), unscaled:
# the upper arm at the shoulder, the elbow's middle and the forearm at the
# elbow. Each runs its local Y down its segment and shares the hinge as X, so the
# elbow turns its two halves about one axis and the sleeve does not twist
# through it; local +Z is the way the elbow points.
static func sleeve_frames(arm: Array[Vector3]) -> Array[Transform3D]:
	var shoulder: Vector3 = arm[0]
	var elbow: Vector3 = arm[1]
	var hand: Vector3 = arm[2]
	var hinge: Vector3 = arm[3]
	var upper: Vector3 = _unit_or(elbow - shoulder, Vector3.DOWN)
	var fore: Vector3 = _unit_or(hand - elbow, upper)
	var mid: Vector3 = _unit_or(upper + fore, upper)
	return [Transform3D(_hinged(upper, hinge), shoulder),
			Transform3D(_hinged(mid, hinge), elbow),
			Transform3D(_hinged(fore, hinge), elbow)]


static func _hinged(y: Vector3, hinge: Vector3) -> Basis:
	var x: Vector3 = hinge - y * hinge.dot(y)
	if x.length_squared() < 1e-8:
		x = Vector3.RIGHT - y * y.x
	x = x.normalized()
	return Basis(x, y, x.cross(y))


static func _unit_or(v: Vector3, fallback: Vector3) -> Vector3:
	return v.normalized() if v.length_squared() > 1e-10 else fallback


static func hip(side: float) -> Vector3:
	return _HIP * Vector3(side, 1.0, 1.0)


static func _knee(side: float) -> Vector3:
	return hip(side) + Vector3.DOWN * _KNEE_DROP_M


# ── The mesh ─────────────────────────────────────────────────────────────────

# One per GearModelRegistry TUCK_* option, like the rig's upper mesh: the tuck
# moves the jersey's tail and stands the pants' top out for it.
static func shared_mesh(tuck: int, sock_over: bool = false) -> ArrayMesh:
	if not GearModelRegistry.is_valid_tuck(tuck):
		tuck = GearModelRegistry.TUCK_NONE
	var pants_only: bool = preview_pants_only
	return _shared("body_%d_%s_%s" % [tuck, sock_over, pants_only], func() -> ArrayMesh:
		var b := ConnectedSkinBuilder.new()
		if not pants_only:
			var armholes: Array[PackedInt32Array] = _build_torso(b, tuck)
			for i: int in 2:
				_build_sleeve(b, -1.0 if i == 0 else 1.0, armholes[i])
		SkaterConnectedPants.build(b, tuck, sock_over)
		return b.commit())


static func _shared(key: String, builder: Callable) -> ArrayMesh:
	var built: ArrayMesh = _cache.get(key)
	if built == null:
		built = builder.call()
		_cache[key] = built
	return built


static func zone(surface: int) -> int:
	return SkaterMeshBuilder.UPPER_ZONE_BASE + surface


# The jersey from the collar to the hem, with an armhole each side. Returns the
# armholes' loops (left, right).
static func _build_torso(b: ConnectedSkinBuilder, tuck: int) -> Array[PackedInt32Array]:
	var phase: float = TAU * SkaterMeshBuilder.TORSO_U_PHASE
	var lift := Vector3(0.0, _TORSO_Y_M, 0.0)
	var y_top: float = _CHEST[0].x
	var span: float = SkaterMeshBuilder.TORSO_SIDE_HEIGHT_M
	var profile: Array[Vector3] = _chest_profile()
	var rings: Array[PackedInt32Array] = []
	var ys := PackedFloat32Array()
	var vs: Array[PackedFloat32Array] = []
	var cloth_y := PackedFloat32Array()
	cloth_y.resize(_CHEST_SIDES)
	var above := PackedVector3Array()
	var above_y: float = y_top
	for station: Vector3 in profile:
		var pts: PackedVector3Array = SkaterJerseyHem.tuck_ring(
				_lathe_ring(station, _CHEST_SIDES, phase), station.x, station.y, station.z, tuck,
				phase, SkaterMeshBuilder.PELVIS_XZ_SCALE.x, SkaterMeshBuilder.PELVIS_XZ_SCALE.y
				* SkaterMeshBuilder.torso_depth_at(station.x), SkaterConnectedPants.TUCK_BLOUSE_M)
		var ids := PackedInt32Array()
		var v := PackedFloat32Array()
		for j: int in _CHEST_SIDES:
			var theta: float = TAU * float(j) / float(_CHEST_SIDES) + phase
			var shaped: Vector3 = pts[j] + Vector3(0.0, _top_shape(rings.size(), theta), 0.0)
			ids.append(_torso_vertex(b, shaped + lift, station.x, theta, -1))
			# A blouse is slack: its cloth is as long as it lies, so the print runs
			# on down it at its own scale instead of squeezing into the height.
			if station.x < SkaterJerseyHem.BUNCH_Y_M - 1e-5 \
					and SkaterJerseyHem.tucked_in(tuck, theta) > 0.0:
				cloth_y[j] -= maxf(above[j].distance_to(pts[j]), above_y - station.x)
			else:
				cloth_y[j] = station.x
			v.append(_side_v(cloth_y[j], y_top, span))
		above = pts
		above_y = station.x
		rings.append(ids)
		ys.append(station.x)
		vs.append(v)
	var belt_y: float = _rig_station(_BELT_STATION).x
	for station: int in range(_BELT_STATION, _LAST_TORSO_STATION + 1):
		var rest_y: float = _rig_station(station).x
		var pts: PackedVector3Array = tail_ring(station, tuck)
		var ids := PackedInt32Array()
		var v := PackedFloat32Array()
		for k: int in TAIL_COLUMNS:
			var theta: float = TAU * float(k) / float(TAIL_COLUMNS) + phase
			ids.append(_torso_vertex(b, pts[k] + lift, rest_y, theta, k))
			# A lifted column's lost length goes partly into a fold, out of sight.
			var shown: float = 1.0 - _TAIL_FOLD_SHARE * _tail_lift(tuck, theta)
			v.append(_side_v(belt_y + (rest_y - belt_y) * shown, y_top, span))
		rings.append(ids)
		ys.append(rest_y)
		vs.append(v)
	var holes: Array[PackedInt32Array] = []
	for i: int in _ARMHOLE_COLUMN.size():
		holes.append(_cut_armhole(b, rings, _ARMHOLE_COLUMN[i], -1.0 if i == 0 else 1.0))

	var torso_zone: int = zone(_UpperSurface.TORSO)
	for i: int in rings.size() - 1:
		var inside := Vector3(0.0, (ys[i] + ys[i + 1]) * 0.5, 0.0) + lift
		var n: int = rings[i].size()
		for k: int in n:
			if _in_armhole(i, k):
				continue
			var k1: int = (k + 1) % n
			var u0: float = float(k) / float(n)
			var u1: float = float(k + 1) / float(n)
			b.quad(rings[i][k], rings[i][k1], rings[i + 1][k1], rings[i + 1][k],
					Vector2(u0, maxf(vs[i][k], JerseyDecal.SIDE_TOP_V)),
					Vector2(u1, maxf(vs[i][k1], JerseyDecal.SIDE_TOP_V)),
					Vector2(u1, vs[i + 1][k1]), Vector2(u0, vs[i + 1][k]), torso_zone, inside)
	_build_collar(b, rings[0], lift)
	# The hem closes as a lathe closes it, with its cap UVs. Under a tuck it
	# closes up inside the pants instead, from the belt: level, it shows under a
	# lifted hem as a slab across the pants.
	var hem_y: float = ys[ys.size() - 1]
	var hem_centre := Vector3.ZERO
	for id: int in rings[rings.size() - 1]:
		hem_centre += b.position(id) / float(TAIL_COLUMNS)
	if tuck != GearModelRegistry.TUCK_NONE:
		hem_centre.y = belt_y + lift.y
	var hips: float = (1.0 + SkaterJerseyHem.CARRY_BACK) * 0.5
	var hem: int = b.vertex(hem_centre, [Bind.TORSO, Bind.TAIL], [1.0 - hips, hips])
	b.fan(rings[rings.size() - 1], hem, Vector2(0.75, 0.75), torso_zone,
			Vector3(0.0, hem_y + 0.1, 0.0) + lift)
	return holes


# How far chest ring `ring` sits off its nominal height at `theta` (0 the back,
# PI the front): the neckline's scoop and the shoulders sloping off the neck.
static func _top_shape(ring: int, theta: float) -> float:
	if ring == 0:
		var off_front: float = absf(wrapf(theta - PI, -PI, PI))
		return _NECK_RISE_M - _NECK_SCOOP_DEPTH_M \
				* maxf(1.0 - (off_front / _NECK_SCOOP_HALF_ANGLE) ** 2, 0.0)
	if ring == _ARMHOLE_TOP:
		return -_UPPER_CHEST_DROP_M * maxf(-cos(theta), 0.0) \
				- _UPPER_BACK_DROP_M * maxf(cos(theta), 0.0)
	return 0.0


# The collar band standing round the neckline, then the collar closing the
# opening inside it down to the neck.
static func _build_collar(b: ConnectedSkinBuilder, neckline: PackedInt32Array, lift: Vector3) -> void:
	var n: int = neckline.size()
	var axis := Vector3(0.0, 0.0, _CHEST[0].z) + lift
	var lip := PackedInt32Array()
	for id: int in neckline:
		var p: Vector3 = b.position(id)
		var out: Vector3 = Vector3(p.x - axis.x, 0.0, p.z - axis.z).normalized()
		lip.append(b.vertex(p - out * _COLLAR_INSET_M + Vector3.UP * _COLLAR_RISE_M,
				[Bind.TORSO], [1.0]))
	# The band on the torso texture's top cap (JerseyDecal.TOP_CAP_RECT, the
	# kit's collar), laid as a lathe lays its cap.
	var cap := Vector2(0.25, 0.75)
	var torso_zone: int = zone(_UpperSurface.TORSO)
	var below: Vector3 = Vector3(0.0, _CHEST[0].x - 0.1, 0.0) + lift
	for k: int in n:
		var k1: int = (k + 1) % n
		var t0 := Vector2(sin(TAU * float(k) / float(n)), cos(TAU * float(k) / float(n)))
		var t1 := Vector2(sin(TAU * float(k + 1) / float(n)), cos(TAU * float(k + 1) / float(n)))
		b.quad(neckline[k], neckline[k1], lip[k1], lip[k], cap + t0 * 0.24, cap + t1 * 0.24,
				cap + t1 * 0.20, cap + t0 * 0.20, torso_zone, below)
	var foot: int = b.vertex(axis + Vector3(0.0, _NECK_FOOT_Y_M, 0.0), [Bind.TORSO], [1.0])
	b.fan(lip, foot, cap, torso_zone, below)


# The jersey from the collar to the hem as (y, radius, sway), torso-local, its
# rings as torso_ring lays them before the neckline, the armholes or a tuck shape
# them: what a flat lay of it measures (tools/kit_capture.gd).
static func jersey_stations() -> Array[Vector3]:
	var out: Array[Vector3] = _chest_profile()
	for station: int in range(_BELT_STATION, _LAST_TORSO_STATION + 1):
		out.append(_rig_station(station))
	return out


# The sleeve's rings as (metres down it from the shoulder, radius): what a flat
# lay of it measures (tools/kit_capture.gd).
static func sleeve_stations() -> PackedVector2Array:
	var out := PackedVector2Array()
	for r: Vector3 in _UPPER_RINGS:
		out.append(Vector2(r.x, r.y))
	out.append(Vector2(BIND_ARM_SEGMENT_M, _ELBOW_RADIUS_M))
	for r: Vector3 in _FORE_RINGS:
		out.append(Vector2(BIND_ARM_SEGMENT_M + r.x, r.y))
	return out


# The chest's rings, then the rig's waist stations with a ring halfway between
# each two, as (y, radius, sway) torso-local.
static func _chest_profile() -> Array[Vector3]:
	var out: Array[Vector3] = _CHEST.duplicate()
	var last := Vector3.INF
	for station: int in _RIG_STATIONS:
		var here: Vector3 = _rig_station(station)
		if last != Vector3.INF:
			out.append((last + here) * 0.5)
		out.append(here)
		last = here
	return out


# One of SkaterMeshBuilder's torso stations as (y, radius, sway), torso-local,
# read off the rig's own ring.
static func _rig_station(station: int) -> Vector3:
	var ring: PackedVector3Array = SkaterMeshBuilder.torso_ring(station)
	var sides: int = ring.size() - 1
	var sway: float = 0.0
	for k: int in sides:
		sway += ring[k].z / float(sides)
	var phase: float = TAU * SkaterMeshBuilder.TORSO_U_PHASE
	return Vector3(ring[0].y, ring[0].x / (sin(phase) * SkaterMeshBuilder.PELVIS_XZ_SCALE.x), sway)


# A tail ring at one of the rig's torso stations, as `tuck` drapes it, at this
# jersey's TAIL_COLUMNS sides: SkaterMeshBuilder.torso_ring's layout (sides + 1
# points, torso-local) with twice its columns, the rig's at every other one.
# SkaterHemFlaps hangs the connected tail from these.
static func tail_ring(station: int, tuck: int) -> PackedVector3Array:
	var phase: float = TAU * SkaterMeshBuilder.TORSO_U_PHASE
	var s: Vector3 = _rig_station(station)
	var xz: Vector2 = SkaterMeshBuilder.PELVIS_XZ_SCALE \
			* Vector2(1.0, SkaterMeshBuilder.torso_depth_at(s.x))
	var ring: PackedVector3Array = SkaterJerseyHem.tuck_ring(_lathe_ring(s, TAIL_COLUMNS, phase),
			s.x, s.y, s.z, tuck, phase, xz.x, xz.y, SkaterConnectedPants.TUCK_BLOUSE_M)
	# Beside a tucked corner the hem is lifted toward the waistband, each ring
	# lying between where the loose tail hangs at the height it is lifted to and
	# the belt ring's own girth, nearer the belt's the further it is lifted: the
	# tail flares to hang over the hips, and a hem lifted above them at that
	# girth stands off the pants as a fin.
	var belt: Vector3 = _rig_station(_BELT_STATION)
	for k: int in ring.size():
		var theta: float = TAU * float(k) / float(TAIL_COLUMNS) + phase
		var lift: float = _tail_lift(tuck, theta)
		if lift <= 0.0 or station == _BELT_STATION:
			continue
		var y: float = lerpf(s.x, belt.x, lift)
		var drape: Vector3 = _tail_drape_at(y).lerp(Vector3(y, belt.y, belt.z), lift)
		var zs: float = SkaterMeshBuilder.PELVIS_XZ_SCALE.y * SkaterMeshBuilder.torso_depth_at(y)
		ring[k] = Vector3(sin(theta) * drape.y * xz.x, y, drape.z + cos(theta) * drape.y * zs)
	return ring


# How much of its length below the belt the tail at `theta` is taken up by
# under `tuck`: as far as a tucked corner lifts the hem there, a column tucked
# in or loose none.
static func _tail_lift(tuck: int, theta: float) -> float:
	if SkaterJerseyHem.tucked_in(tuck, theta) > 0.0:
		return 0.0
	return _TAIL_LIFT_MAX * SkaterJerseyHem.tuck_share(tuck, theta)


# The loose tail's ring at torso-local height `y` between the belt and the hem,
# as (y, radius, sway): where a hem lifted to `y` lies, clear of the pants as the
# hanging jersey is there.
static func _tail_drape_at(y: float) -> Vector3:
	var above: Vector3 = _rig_station(_BELT_STATION)
	for station: int in range(_BELT_STATION + 1, _LAST_TORSO_STATION + 1):
		var below: Vector3 = _rig_station(station)
		if y >= below.x:
			return above.lerp(below, (above.x - y) / (above.x - below.x))
		above = below
	return above


# The torso texture's V at torso-local height `y`: the side runs over the top
# half of the texture, from the collar (`y_top`) down the jersey's `span`.
static func _side_v(y: float, y_top: float, span: float) -> float:
	return 0.5 * (y_top - y) / span


# A ring of the rig's section (SkaterMeshBuilder._ring's layout: `sides` + 1
# points from `phase`, the last repeating the first) at (y, radius, sway), as
# deep as the torso is there.
static func _lathe_ring(station: Vector3, sides: int, phase: float) -> PackedVector3Array:
	var half: Vector3 = _planed(station)
	var pts := PackedVector3Array()
	for j: int in sides + 1:
		var theta: float = TAU * float(j) / float(sides) + phase
		var at: Vector2 = _section(theta)
		pts.append(Vector3(at.x * half.x, station.x, half.z + at.y * half.y))
	return pts


# The body's section, (x, z) as shares of its half sizes: eight flat faces, the
# back's and the chest's four columns broad, the rest two.
static func _section(theta: float) -> Vector2:
	var off_back: float = absf(wrapf(theta, -PI, PI))
	var side: float = signf(wrapf(theta, -PI, PI))
	for i: int in range(1, _SECTION_CORNERS.size()):
		var a: Vector3 = _SECTION_CORNERS[i - 1]
		var b: Vector3 = _SECTION_CORNERS[i]
		if off_back <= deg_to_rad(b.x) + 1e-4:
			var t: float = inverse_lerp(deg_to_rad(a.x), deg_to_rad(b.x), off_back)
			return Vector2(side * lerpf(a.y, b.y, t), lerpf(a.z, b.z, t))
	return Vector2(0.0, _SECTION_CORNERS[-1].z)


# A station's half width, half depth and sway, on the straight line between the
# two of _PLANE_KNOTS_Y it lies between, so the rows between them share a plane.
static func _planed(station: Vector3) -> Vector3:
	for i: int in range(1, _PLANE_KNOTS_Y.size()):
		var top: float = _PLANE_KNOTS_Y[i - 1]
		var low: float = _PLANE_KNOTS_Y[i]
		if station.x <= top and station.x >= low - 1e-5:
			return _half_sizes(_knot(top)).lerp(_half_sizes(_knot(low)),
					clampf((top - station.x) / (top - low), 0.0, 1.0))
	return _half_sizes(station)


static func _knot(y: float) -> Vector3:
	if is_equal_approx(y, _CHEST[2].x):
		return _CHEST[2]
	for station: int in range(_RIG_STATIONS[0], _LAST_TORSO_STATION + 1):
		var s: Vector3 = _rig_station(station)
		if is_equal_approx(s.x, y):
			return s
	return Vector3.ZERO


static func _half_sizes(station: Vector3) -> Vector3:
	return Vector3(station.y * SkaterMeshBuilder.PELVIS_XZ_SCALE.x, station.y
			* SkaterMeshBuilder.PELVIS_XZ_SCALE.y * SkaterMeshBuilder.torso_depth_at(station.x),
			station.z)


# The armhole round `column`: the chest vertices round its facets, laid on the
# tipped loop, and the trapezius over it put partly on the girdle. Returns the
# loop, from the top's back corner round.
static func _cut_armhole(b: ConnectedSkinBuilder, rings: Array[PackedInt32Array], column: int,
		side: float) -> PackedInt32Array:
	var a: int = _ARMHOLE_TOP
	var w: int = _ARMHOLE_HALF_WIDTH
	var cols := PackedInt32Array()
	for c: int in range(-w, w + 1):
		cols.append(posmod(column + c, _CHEST_SIDES))
	var hole := PackedInt32Array()
	for c: int in cols:
		hole.append(rings[a][c])
	hole.append(rings[a + 1][cols[cols.size() - 1]])
	for i: int in range(cols.size() - 1, -1, -1):
		hole.append(rings[a + 2][cols[i]])
	hole.append(rings[a + 1][cols[0]])
	var girdle: int = Bind.GIRDLE_L if side < 0.0 else Bind.GIRDLE_R
	var centre: Vector3 = _ARMHOLE_CENTRE * Vector3(side, 1.0, 1.0)
	var along := Vector3(-side * sin(_ARMHOLE_TILT), cos(_ARMHOLE_TILT), 0.0)
	var psi := PackedFloat32Array()
	for id: int in hole:
		var d: Vector3 = b.position(id) - centre
		var angle: float = atan2(d.dot(along), d.z)
		if not psi.is_empty():
			angle = psi[psi.size() - 1] + wrapf(angle - psi[psi.size() - 1], -PI, PI)
		psi.append(angle)
	var step: float = signf(psi[psi.size() - 1] - psi[0]) * TAU / float(hole.size())
	var offset: float = 0.0
	for i: int in hole.size():
		offset += (psi[i] - step * float(i)) / float(hole.size())
	for i: int in hole.size():
		var angle: float = offset + step * float(i)
		b.move(hole[i], centre + along * sin(angle) * _ARMHOLE_RADII.y
				+ Vector3.BACK * cos(angle) * _ARMHOLE_RADII.x)
		b.reweight(hole[i], [girdle], [1.0])
	for c: int in cols.size():
		b.reweight(rings[a - 1][cols[c]], [Bind.TORSO, girdle],
				[1.0 - _TRAP_GIRDLE[c], _TRAP_GIRDLE[c]])
	return hole


static func _in_armhole(ring: int, column: int) -> bool:
	if ring != _ARMHOLE_TOP and ring != _ARMHOLE_TOP + 1:
		return false
	for centre: int in _ARMHOLE_COLUMN:
		if posmod(column - centre + _ARMHOLE_HALF_WIDTH, _CHEST_SIDES) < 2 * _ARMHOLE_HALF_WIDTH:
			return true
	return false


# A torso vertex: on the chest above the tail, onto TAIL as the hips carry it
# (SkaterJerseyHem), and from the belt down on its column's segment (`column`,
# of TAIL_COLUMNS).
static func _torso_vertex(b: ConnectedSkinBuilder, p: Vector3, rest_y: float, theta: float,
		column: int) -> int:
	if rest_y <= SkaterJerseyHem.BELT_Y_M + 1e-5:
		var bend_y: float = SkaterMeshBuilder.torso_ring(SkaterMeshBuilder.TORSO_BEND_STATION)[0].y
		var lower: int = 1 if rest_y <= bend_y + 1e-5 else 0
		return b.vertex(p, [Bind.COLUMN_BASE + column * 2 + lower], [1.0])
	var hips: float = SkaterJerseyHem.hang(rest_y) * SkaterJerseyHem.carry(theta)
	if hips <= 0.0:
		return b.vertex(p, [Bind.TORSO], [1.0])
	# The loose front's share of the hips rides the front's bone, which a fold
	# carries toward the chest; the tail's flaps anchor the belt ring the same way
	# (SkaterHemFlaps), so the two meet there.
	var front: float = SkaterJerseyHem.front_share(theta)
	if front <= 0.0:
		return b.vertex(p, [Bind.TORSO, Bind.TAIL], [1.0 - hips, hips])
	return b.vertex(p, [Bind.TORSO, Bind.FRONT, Bind.TAIL],
			[1.0 - hips, hips * front, hips * (1.0 - front)])


# One sleeve on `side`, grown from its armhole loop through the elbow to the
# wrist inside the glove.
static func _build_sleeve(b: ConnectedSkinBuilder, side: float, hole: PackedInt32Array) -> void:
	var left: bool = side < 0.0
	var upper_bind: int = Bind.UPPER_L if left else Bind.UPPER_R
	var elbow_bind: int = Bind.ELBOW_L if left else Bind.ELBOW_R
	var fore_bind: int = Bind.FORE_L if left else Bind.FORE_R
	var shoulder_bind: int = Bind.SHOULDER_L if left else Bind.SHOULDER_R
	var sleeve_zone: int = zone(sleeve_surface(side))
	var arm: Array[Vector3] = bind_arm(side)
	var frames: Array[Transform3D] = sleeve_frames(arm)
	var upper: Transform3D = frames[0]
	var fore: Transform3D = frames[2]

	var rings: Array[PackedInt32Array] = []
	# Each ring's frame (U is laid round its axis) and its place down the
	# sleeve (V, SleevePaint's fraction of it).
	var axes: Array[Transform3D] = []
	var vs := PackedFloat32Array()
	for r: Vector3 in _UPPER_RINGS:
		var frame: Transform3D = round_elbow(frames, r.z * 0.5)
		rings.append(limb_ring(b, frame, r.x - BIND_ARM_SEGMENT_M, r.y, _ELBOW_PAD_M * r.z,
				upper_bind, elbow_bind, r.z, true))
		axes.append(frame)
		vs.append(SleevePaint.pos_of(r.x))
	var under: PackedFloat32Array = SleeveHang.under_shares(b, rings[0], upper.basis.y)
	SleeveHang.ride_shoulder(b, rings[0], under, shoulder_bind, upper_bind)
	rings.append(limb_ring(b, frames[1], 0.0, _ELBOW_RADIUS_M, _ELBOW_PAD_M,
			elbow_bind, elbow_bind, 1.0, true))
	axes.append(frames[1])
	vs.append(SleevePaint.pos_of(BIND_ARM_SEGMENT_M))
	for r: Vector3 in _FORE_RINGS:
		var frame: Transform3D = round_elbow(frames, 1.0 - r.z * 0.5)
		rings.append(limb_ring(b, frame, r.x, r.y, _ELBOW_PAD_M * r.z, fore_bind, elbow_bind, r.z,
				true))
		axes.append(frame)
		vs.append(SleevePaint.pos_of(BIND_ARM_SEGMENT_M + r.x))

	# Between the seam and the arm's first ring, a ring riding from the girdle
	# toward the shoulder's middle, so the turn between the chest and the arm
	# bends over two bands, not one that stretches flat or turns inside out.
	# Under the arm it is on the straight line joining them; over it, the cap.
	var seam: PackedInt32Array = b.aligned(hole, rings[0])
	var girdle_bind: int = Bind.GIRDLE_L if left else Bind.GIRDLE_R
	var between := PackedInt32Array()
	var cap_reach := Vector3(side * _CAP_REACH_M.x, -_CAP_REACH_M.y, 0.0)
	for m: int in LIMB_SIDES:
		var at_seam: Vector3 = b.position(seam[m])
		var over: float = smoothstep(_CAP_OVER.x, _CAP_OVER.y,
				(at_seam.y - _ARMHOLE_CENTRE.y) / _ARMHOLE_RADII.y)
		var girdle: float = lerpf(0.5, _CAP_GIRDLE, over)
		between.append(b.vertex(
				at_seam.lerp(b.position(rings[0][m]), 0.5).lerp(at_seam + cap_reach, over),
				[girdle_bind, shoulder_bind], [girdle, 1.0 - girdle]))
	var columns: Array[PackedInt32Array] = [seam, between]
	columns.append_array(rings.slice(0, _UPPER_RINGS.size() + 1))
	var elbow_shares := PackedFloat32Array([0.0, 0.0])
	for r: Vector3 in _UPPER_RINGS:
		elbow_shares.append(r.z)
	SleeveHang.hang(b, columns, under, Bind.TORSO, upper_bind, elbow_bind, elbow_shares)
	# The seam and the ring after it lie across the arm's root: V is how far
	# each point is down the upper arm, never above the sleeve's top.
	var uv: Callable = func(p: Vector3) -> Vector2:
		return Vector2(_sleeve_u(p, upper), maxf(
				SleevePaint.pos_of((p - arm[0]).dot(upper.basis.y)), SleeveDecal.TOP_V))
	b.join(seam, between, sleeve_zone, uv, (b.centroid(seam) + b.centroid(between)) * 0.5)
	b.join(between, rings[0], sleeve_zone, uv,
			(b.centroid(between) + b.centroid(rings[0])) * 0.5)
	for i: int in rings.size() - 1:
		var inside: Vector3 = (b.centroid(rings[i]) + b.centroid(rings[i + 1])) * 0.5
		for m: int in LIMB_SIDES:
			var m1: int = (m + 1) % LIMB_SIDES
			var corners: Array[int] = [rings[i][m], rings[i][m1], rings[i + 1][m1], rings[i + 1][m]]
			var uvs: Array[Vector2] = []
			for c: int in 4:
				var ring: int = i if c < 2 else i + 1
				uvs.append(Vector2(_sleeve_u(b.position(corners[c]), axes[ring]), vs[ring]))
			b.quad(corners[0], corners[1], corners[2], corners[3], uvs[0], uvs[1], uvs[2], uvs[3],
					sleeve_zone, inside, true)
	var tip: int = b.vertex(fore * Vector3(0.0, _FORE_END_M, 0.0), [fore_bind], [1.0])
	var last: PackedInt32Array = rings[rings.size() - 1]
	var end_v: float = vs[vs.size() - 1]
	for m: int in LIMB_SIDES:
		b.tri(tip, last[m], last[(m + 1) % LIMB_SIDES], Vector2(0.5, end_v),
				Vector2(float(m) / LIMB_SIDES, end_v), Vector2(float(m + 1) / LIMB_SIDES, end_v),
				sleeve_zone, fore * Vector3(0.0, _FORE_END_M - 0.05, 0.0))


# The elbow's frame turned `f` of the way round its bend from the upper arm (0)
# to the forearm (1), over sleeve_frames' three. The keeper's sleeves
# (KeeperJerseyMesh) are laid with this and the two below too. A ring riding that share of the elbow's bones is built
# turned that far, so the bind's own bend is the same arc the skin sweeps when
# posed: a curve at rest, not a corner split over one ring.
static func round_elbow(frames: Array[Transform3D], f: float) -> Transform3D:
	return Transform3D(frames[0].basis.slerp(frames[2].basis, f), frames[1].origin)


# The paint zone a sleeve wears, the connected body's one per arm: its left
# sleeve is the rig's top upper arm surface and its right the bottom one.
static func sleeve_surface(side: float) -> int:
	return _UpperSurface.TOP_UPPER_ARM if side < 0.0 else _UpperSurface.BOTTOM_UPPER_ARM


# U round the arm about `frame`'s Y from the world's +Z toward +X, so the
# outside of either arm is a quarter turn off U = 0.5 and each side's material
# turns the number there (SleeveDecal.part_material).
static func _sleeve_u(p: Vector3, frame: Transform3D) -> float:
	var axis: Vector3 = frame.basis.y
	var d: Vector3 = p - frame.origin
	var across: Vector3 = (Vector3.RIGHT - axis * axis.x).normalized()
	var back: Vector3 = -across.cross(axis).normalized()
	return fposmod(atan2(d.dot(across), d.dot(back)) / TAU, 1.0)


# A ring round a limb segment `s` down `frame`'s Y, `radius` across, with
# `bulge` more at its +Z point falling off round it, riding `own` and
# `elbow_share` of it on `elbow`.
static func limb_ring(b: ConnectedSkinBuilder, frame: Transform3D, s: float, radius: float,
		bulge: float, own: int, elbow: int, elbow_share: float,
		six_faced: bool = false) -> PackedInt32Array:
	var binds: Array = [own]
	var weights: Array = [1.0]
	if elbow_share >= 1.0:
		binds = [elbow]
	elif elbow_share > 0.0:
		binds = [own, elbow]
		weights = [1.0 - elbow_share, elbow_share]
	var ring := PackedVector2Array()
	for m: int in LIMB_SIDES:
		var phi: float = TAU * float(m) / float(LIMB_SIDES)
		var r: float = radius + bulge * maxf(cos(phi), 0.0) ** 2
		ring.append(Vector2(sin(phi), cos(phi)) * r)
	if six_faced:
		ring = six_faces(ring)
	var ids := PackedInt32Array()
	for p: Vector2 in ring:
		ids.append(b.vertex(frame * Vector3(p.x, s, p.y), binds, weights))
	return ids


# A limb's ring with every other point laid on the straight line between its
# neighbours, which stand out by _CORNER_OUT so the limb keeps its girth.
static func six_faces(ring: PackedVector2Array, first_corner: int = 0) -> PackedVector2Array:
	var out: PackedVector2Array = ring.duplicate()
	var n: int = ring.size()
	for i: int in range(first_corner, n, 2):
		out[i] = ring[i] * _CORNER_OUT
	for i: int in range(1 - first_corner, n, 2):
		out[i] = (out[posmod(i - 1, n)] + out[(i + 1) % n]) * 0.5
	return out
