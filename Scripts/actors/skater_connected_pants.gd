class_name SkaterConnectedPants
extends RefCounted

# The body's pants and legs (SkaterConnectedMesh builds the rest and owns the
# binds): the waist and seat round both hips, splitting at the crotch into the
# legs, each on through the hem and the knee into the sock.

# The pants, waist-space (the PELVIS bone's, which rests at bind identity):
# (y, half width, half depth, rear sway). The top four are round, scaled by
# PELVIS_XZ_SCALE (the third value is unused, the width is the radius): the lip
# and waistband the jersey tucks into, the belt under them and its waist; below
# them the hips widen over the hip joints to the seat, and the last ring is the
# crotch, where the legs split.
const _PANTS: Array[Vector4] = [
	Vector4(0.106, 0.184, 0.0, 0.006),
	Vector4(0.100, 0.186, 0.0, 0.006),
	Vector4(0.080, 0.187, 0.0, 0.007),
	Vector4(0.050, 0.190, 0.0, 0.010),
	Vector4(0.010, 0.214, 0.176, 0.013),
	Vector4(-0.030, 0.240, 0.183, 0.020),   # over the hip joints
	Vector4(-0.070, 0.258, 0.188, 0.028),   # the seat
	Vector4(-0.110, 0.266, 0.184, 0.022),
	Vector4(-0.150, 0.268, 0.176, 0.012),   # the crotch
]
const _PANTS_ROUND: int = 4
# Where the jersey is tucked in, the pants' padded top stands out as a wall
# for it to go in behind: each ring from the lip down this far out, easing
# back onto the hips. The jersey blouses out over it by TUCK_BLOUSE_M past the
# lip (test_connected_body.gd).
const _WALL_FLARE_M: Array[float] = [0.030, 0.030, 0.024, 0.012]
const TUCK_BLOUSE_M: float = 0.014
# How far each ring goes with the jersey tucked into it rather than the pelvis
# (_rim_follow): the waistband and belt all the way, easing onto the pelvis by
# the hip joints.
const _RIM_FOLLOW: Array[float] = [1.0, 1.0, 1.0, 0.6, 0.25, 0.0, 0.0, 0.0, 0.0]
# Drawn in under a loose jersey (_top_shift): the centre's fold over the dot
# swings the jersey's back forward onto it by ~5 cm.
const _LOOSE_TOP_INSET_M: float = 0.025
const _LOOSE_INSET_RINGS: int = 2
# The kidney pads, each side of the spine under the belt: how far each ring
# stands out at their middles, 45° off the back, easing to none at the spine
# and the hips. They stand only where the jersey is tucked, as the wall does:
# under a loose jersey they would show only where they poked through it.
const _KIDNEY_M: Array[float] = [0.0, 0.0, 0.006, 0.016, 0.020, 0.010, 0.0, 0.0, 0.0]
# How far each ring rides its side's thigh rather than the pelvis: (at the
# middle, more out at the side by |sin θ|). Over the hips the pants start to go
# with the legs, most at the crotch.
const _THIGH_SHARE: Array[Vector2] = [
	Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO,
	Vector2(0.0, 0.1), Vector2(0.0, 0.3), Vector2(0.0, 0.5), Vector2(0.35, 0.35),
]
# The thigh as the tail collides with it, a capsule in its LEG bone's frame
# from the top of the thigh's swell, where the hip joint was before the leg
# began at the joint, down to the pants' hem: round its axis far enough to
# hold the pants' front at the crotch, which rides the thigh up into the tail
# in a crouch. Up to the hip joint itself it would fill the tail's whole
# length.
const COLLIDER_THIGH_FROM_M: float = 0.11
const COLLIDER_THIGH_LENGTH_M: float = 0.375
const COLLIDER_THIGH_RADIUS_M: float = 0.18
const _SIDES: int = 16
const _FRONT: int = 8   # the front centre of a ring, which runs from the back centre
# The inseam, front to back, at the bottom of the crotch's V: each on the pelvis
# and both thighs.
const _INSEAM: Array[Vector3] = [
	Vector3(0.0, -0.200, -0.060), Vector3(0.0, -0.212, 0.005), Vector3(0.0, -0.200, 0.070),
]

# Each leg below the crotch, bind space: (y, radius, its swell to the outside,
# its swell to the back), with the knee guard's cap through the sock, its shell
# down the shin, the calf,
# and the ring's blend over (thigh, knee, sock). The breezers flare a little to
# their hem, which turns in under itself to the sock; the sock runs over the
# shin guard's cap, down the calf and into the skate's collar. The knee folds
# over five rings so its turn is spread rather than taken at one.
const _LEG_RINGS: Array[Vector4] = [
	Vector4(-0.290, 0.128, 0.024, 0.006),
	Vector4(-0.320, 0.130, 0.023, 0.005),
	Vector4(-0.355, 0.133, 0.021, 0.003),
	Vector4(-0.395, 0.138, 0.018, 0.0),    # the pants' hem
	Vector4(-0.402, 0.104, 0.0, 0.0),      # under it, the sock's top
	Vector4(-0.418, 0.102, 0.0, 0.0),
	Vector4(-0.430, 0.101, 0.0, 0.0),
	Vector4(-0.440, 0.100, 0.0, 0.0),      # the knee
	Vector4(-0.455, 0.098, 0.0, 0.0),
	Vector4(-0.475, 0.097, 0.0, 0.0),
	Vector4(-0.510, 0.095, 0.0, 0.0),
	Vector4(-0.550, 0.093, 0.0, 0.0),
	Vector4(-0.600, 0.091, 0.0, 0.0),
	Vector4(-0.650, 0.088, 0.0, 0.0),
	Vector4(-0.700, 0.084, 0.0, 0.0),
	Vector4(-0.745, 0.080, 0.0, 0.0),
	Vector4(-0.780, 0.076, 0.0, 0.0),
]
const _KNEE_CAP: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.010, 0.028, 0.042, 0.036, 0.022, 0.008, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
# The guard's shell down the front of the shin, wider round the leg than the
# cap and stopping short of the skate's tongue.
const _SHIN: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.004, 0.010, 0.014, 0.014, 0.012, 0.008, 0.003, 0.0]
const _CALF: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.004, 0.010, 0.016, 0.015, 0.009, 0.003, 0.0, 0.0]
const _LEG_BLEND: Array[Vector3] = [
	Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 0),
	Vector3(0.7, 0.3, 0.0), Vector3(0.35, 0.65, 0.0), Vector3(0, 1, 0),
	Vector3(0.0, 0.6, 0.4), Vector3(0.0, 0.3, 0.7),
	Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1), Vector3(0, 0, 1),
	Vector3(0, 0, 1), Vector3(0, 0, 1),
]
# The radius the sock's lower rings stand out to round the front where it is worn
# down over a tucked tongue (0: as they are): over the tongue's top, then clear
# of the cuff's corners, its hem over the top laces.
const _SOCK_OVER_M: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.101, 0.112, 0.122, 0.122]
# At the leg's sides it stands out to this share of that, close round the cuff,
# which is squarest at its front corners; and each ring rises this far there, so
# the hem climbs from the laces to the rim before it goes inside at the back.
const _SOCK_OVER_SIDE: float = 0.86
const _SOCK_OVER_RISE_M: Array[float] = [
	0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.022, 0.040]
# The first sock ring: the hem's underside above it is the pants'.
const _FIRST_SOCK_RING: int = 5
const _KNEE_ZONE_CAP_M: float = 0.012
# The sock's top, its stripes laid from there down _SOCK_SIDE_M (UniformPaint's
# cylinder side).
const _SOCK_TOP_Y_M: float = -0.48
const _SOCK_SIDE_M: float = 0.30

const _LegSurface = SkaterMeshBuilder.LegSurface


# `sock_over`: the socks come down over the skates' tucked tongues.
static func build(b: ConnectedSkinBuilder, tuck: int, sock_over: bool = false) -> void:
	var bind_pelvis: int = SkaterConnectedMesh.Bind.PELVIS
	var bind_thigh := PackedInt32Array([SkaterConnectedMesh.Bind.THIGH_L,
			SkaterConnectedMesh.Bind.THIGH_R])
	var xz: Vector2 = SkaterMeshBuilder.PELVIS_XZ_SCALE
	var rings: Array[PackedInt32Array] = []
	for i: int in _PANTS.size():
		var s: Vector4 = _PANTS[i]
		var pts := PackedVector3Array()
		for k: int in _SIDES + 1:
			var theta: float = TAU * float(k) / float(_SIDES)
			var stood: float = _stood(tuck, theta)
			var half := Vector2(s.y, s.z)
			if i < _PANTS_ROUND:
				half = xz * (s.y + _top_shift(i, tuck, stood))
			if cos(theta) > 0.0:
				half += Vector2.ONE * _KIDNEY_M[i] * sin(2.0 * theta) ** 2 * stood
			pts.append(Vector3(sin(theta) * half.x, s.x, s.w + cos(theta) * half.y))
		var ids := PackedInt32Array()
		for k: int in _SIDES:
			var across: float = absf(sin(TAU * float(k) / float(_SIDES)))
			var share: float = _THIGH_SHARE[i].x + _THIGH_SHARE[i].y * across
			if share <= 0.0:
				ids.append(_top_vertex(b, pts[k],
						_rim_follow(i, tuck, TAU * float(k) / float(_SIDES))))
			elif across < 1e-4:
				ids.append(b.vertex(pts[k], [bind_pelvis, bind_thigh[0], bind_thigh[1]],
						[1.0 - share, share * 0.5, share * 0.5]))
			else:
				ids.append(b.vertex(pts[k], [bind_pelvis, bind_thigh[1 if k < _FRONT else 0]],
						[1.0 - share, share]))
		rings.append(ids)
	for i: int in rings.size() - 1:
		var inside := Vector3(0.0, (_PANTS[i].x + _PANTS[i + 1].x) * 0.5, 0.0)
		for k: int in _SIDES:
			var k1: int = (k + 1) % _SIDES
			var ids: Array[int] = [rings[i][k], rings[i][k1], rings[i + 1][k1], rings[i + 1][k]]
			var side: float = 1.0 if b.position(ids[0]).x + b.position(ids[1]).x > 0.0 else -1.0
			var zone: int = _LegSurface.THIGH_R if side > 0.0 else _LegSurface.THIGH_L
			b.quad(ids[0], ids[1], ids[2], ids[3], _pants_uv(side, b.position(ids[0])),
					_pants_uv(side, b.position(ids[1])), _pants_uv(side, b.position(ids[2])),
					_pants_uv(side, b.position(ids[3])), zone, inside, true)
	var lid := Vector2.ZERO
	for k: int in _SIDES:
		lid += _rim_follow(0, tuck, TAU * float(k) / float(_SIDES)) / float(_SIDES)
	var waist: int = _top_vertex(b, Vector3(0.0, _PANTS[0].x, _PANTS[0].w), lid)
	b.fan(rings[0], waist, Vector2(0.25, 0.75),
			SkaterConnectedMesh.zone(SkaterMeshBuilder.UpperSurface.PELVIS),
			Vector3(0.0, _PANTS[0].x - 0.1, 0.0))

	var crotch: PackedInt32Array = rings[rings.size() - 1]
	var inseam := PackedInt32Array()
	for p: Vector3 in _INSEAM:
		inseam.append(b.vertex(p, [bind_pelvis, bind_thigh[0], bind_thigh[1]], [0.5, 0.25, 0.25]))
	for side: float in [-1.0, 1.0]:
		# Round the leg from the back centre: its half of the crotch ring, the
		# front centre, then the inseam back up the middle.
		var top := PackedInt32Array([crotch[0]])
		for j: int in range(1, _FRONT):
			top.append(crotch[j] if side > 0.0 else crotch[_SIDES - j])
		top.append(crotch[_FRONT])
		top.append_array(inseam)
		_build_leg(b, side, top, sock_over)


# The pants as the jersey's tail collides with them (SkaterHemColliders):
# (y, radius, rear sway) per ring, waist-space, a lathe at PELVIS_XZ_SCALE wide
# enough to hold each ring, kidney pads and all. The legs below the crotch are
# the thigh capsules', COLLIDER_THIGH_RADIUS_M round.
static func collider_stations() -> PackedFloat64Array:
	var xz: Vector2 = SkaterMeshBuilder.PELVIS_XZ_SCALE
	var out := PackedFloat64Array()
	for i: int in _PANTS.size():
		var s: Vector4 = _PANTS[i]
		var r: float = s.y if i < _PANTS_ROUND \
				else maxf(s.y / xz.x, (s.z + _KIDNEY_M[i]) / xz.y)
		out.append_array([s.x, r, s.w])
	return out


# A vertex of the pants' top at `p`, riding the chest and the jersey's front
# bone by `follow` (_rim_follow) and the pelvis for the rest.
static func _top_vertex(b: ConnectedSkinBuilder, p: Vector3, follow: Vector2) -> int:
	if follow == Vector2.ZERO:
		return b.vertex(p, [SkaterConnectedMesh.Bind.PELVIS], [1.0])
	return b.vertex(p, [SkaterConnectedMesh.Bind.PELVIS, SkaterConnectedMesh.Bind.TORSO,
			SkaterConnectedMesh.Bind.FRONT], [1.0 - follow.x - follow.y, follow.x, follow.y])


# How much of pants ring `ring` at `theta` rides the chest (x) and the jersey's
# front bone (y) rather than the pelvis under `tuck`: pants a jersey is tucked
# into are cinched round it, so their top goes where the jersey's belt ring
# goes (SkaterJerseyHem.carry), all the way round.
static func _rim_follow(ring: int, tuck: int, theta: float) -> Vector2:
	if tuck == GearModelRegistry.TUCK_NONE or _RIM_FOLLOW[ring] <= 0.0:
		return Vector2.ZERO
	var hips: float = SkaterJerseyHem.carry(theta)
	return Vector2(1.0 - hips, hips * SkaterJerseyHem.front_share(theta)) * _RIM_FOLLOW[ring]


# How far the pants' top at `theta` stands out as the wall a tucked jersey goes
# in behind: all of it where the jersey is tucked in, easing down beside a
# tucked corner as its hem comes back down over the pants.
static func _stood(tuck: int, theta: float) -> float:
	return smoothstep(0.0, 1.0, SkaterJerseyHem.tuck_share(tuck, theta))


# How far round ring `ring` of the pants' top stands off its authored radius
# under `tuck`, where it stands `stood` (_stood): out as the wall. A loose
# jersey's pants are drawn in instead: no one sees them there, and a fold that
# pulls the jersey's back taut over the seat would push them through.
static func _top_shift(ring: int, tuck: int, stood: float) -> float:
	if tuck == GearModelRegistry.TUCK_NONE:
		return -_LOOSE_TOP_INSET_M if ring < _LOOSE_INSET_RINGS else 0.0
	return _WALL_FLARE_M[ring] * stood


# A leg's rings as (y, radius, its sock texture's V): the pants' from the
# crotch down to their hem, or the sock's from under the hem to the skate — what
# a flat lay of them measures (tools/kit_capture.gd). The radius is the ring's
# mean, its swell to the outside and the back left out.
static func leg_stations(sock: bool) -> PackedVector3Array:
	var out := PackedVector3Array()
	for i: int in _LEG_RINGS.size():
		if (i >= _FIRST_SOCK_RING) != sock:
			continue
		var s: Vector4 = _LEG_RINGS[i]
		out.append(Vector3(s.x, s.y,
				0.5 * clampf((_SOCK_TOP_Y_M - s.x) / _SOCK_SIDE_M, 0.0, 1.0)))
	return out


# The pants' stripe column is laid round each leg (U from +Z toward +X about the
# leg's axis, as the rig's thighs were) so it runs up over the hip to the waist.
static func _pants_uv(side: float, p: Vector3) -> Vector2:
	var axis: Vector3 = SkaterConnectedMesh.hip(side)
	return Vector2(fposmod(atan2(p.x - axis.x, p.z - axis.z) / TAU, 1.0), 0.25)


# One leg below the crotch, from its top loop (`top`, a leg ring's count of
# vertices round the leg: the crotch ring's half and the inseam).
static func _build_leg(b: ConnectedSkinBuilder, side: float, top: PackedInt32Array,
		sock_over: bool) -> void:
	var left: bool = side < 0.0
	var binds := PackedInt32Array([
		SkaterConnectedMesh.Bind.THIGH_L if left else SkaterConnectedMesh.Bind.THIGH_R,
		SkaterConnectedMesh.Bind.KNEE_L if left else SkaterConnectedMesh.Bind.KNEE_R,
		SkaterConnectedMesh.Bind.SOCK_L if left else SkaterConnectedMesh.Bind.SOCK_R,
	])
	var thigh_zone: int = _LegSurface.THIGH_L if left else _LegSurface.THIGH_R
	var sock_zone: int = _LegSurface.SOCK_L if left else _LegSurface.SOCK_R
	var knee_zone: int = _LegSurface.KNEE_L if left else _LegSurface.KNEE_R
	var sides: int = SkaterConnectedMesh.LIMB_SIDES
	var axis: Vector3 = SkaterConnectedMesh.hip(side)
	# The top loop's azimuths about the leg, mirrored so +φ is outward on both
	# sides, unwrapped to run one way round; the rings below ease them to even.
	var top_phi := PackedFloat32Array()
	for id: int in top:
		var d: Vector3 = b.position(id) - axis
		var phi: float = atan2(d.x * side, d.z)
		if not top_phi.is_empty():
			phi = top_phi[top_phi.size() - 1] + wrapf(phi - top_phi[top_phi.size() - 1], -PI, PI)
		top_phi.append(phi)
	var step: float = signf(top_phi[top_phi.size() - 1] - top_phi[0]) * TAU / float(sides)
	var offset: float = 0.0
	for j: int in sides:
		offset += (top_phi[j] - step * float(j)) / float(sides)
	var rings: Array[PackedInt32Array] = [top]
	for i: int in _LEG_RINGS.size():
		var s: Vector4 = _LEG_RINGS[i]
		var even: float = 0.65 if i == 0 else 1.0
		var blend: Vector3 = _LEG_BLEND[i]
		var ring_binds: Array = []
		var ring_weights: Array = []
		for c: int in 3:
			if blend[c] > 0.0:
				ring_binds.append(binds[c])
				ring_weights.append(blend[c])
		var flat := PackedVector2Array()
		var ys := PackedFloat32Array()
		for j: int in sides:
			var phi: float = lerpf(top_phi[j], offset + step * float(j), even)
			var r: float = s.y + s.z * sin(phi) + s.w * cos(phi) \
					+ _KNEE_CAP[i] * maxf(-cos(phi), 0.0) ** 3 + _SHIN[i] * maxf(-cos(phi), 0.0) ** 2 \
					+ _CALF[i] * maxf(cos(phi), 0.0) ** 2
			var y: float = s.x
			if sock_over and _SOCK_OVER_M[i] > 0.0:
				var ahead: float = -cos(phi)
				var out: float = smoothstep(-0.5, 0.0, ahead)
				var over: float = _SOCK_OVER_M[i] \
						* lerpf(_SOCK_OVER_SIDE, 1.0, smoothstep(0.0, 0.5, ahead))
				r = lerpf(r, maxf(r, over), out)
				y += _SOCK_OVER_RISE_M[i] * out * (1.0 - smoothstep(0.0, 0.9, ahead))
			flat.append(Vector2(sin(phi), cos(phi)) * r)
			ys.append(y)
		# Down over the tongue the sock stays round, clear of the cuff's corners.
		if i >= _FIRST_SOCK_RING and not (sock_over and _SOCK_OVER_M[i] > 0.0):
			# A face, not a corner, down the shin: a corner bends the stripes to a V.
			var ahead: int = roundi((PI - offset) / step)
			flat = SkaterBodyPlanes.six_faces(flat, posmod(ahead + 1, 2))
		var ids := PackedInt32Array()
		for j: int in sides:
			ids.append(b.vertex(Vector3(axis.x + side * flat[j].x, ys[j], flat[j].y),
					ring_binds, ring_weights))
		rings.append(ids)
	for i: int in rings.size() - 1:
		var y_mid: float = (b.centroid(rings[i]).y + b.centroid(rings[i + 1]).y) * 0.5
		var inside := Vector3(axis.x, y_mid, 0.0)
		# Band i runs from leg ring i − 1 (the top loop for i = 0) to leg ring i.
		var sock: bool = i >= _FIRST_SOCK_RING
		var knee: bool = sock and maxf(_KNEE_CAP[i], _KNEE_CAP[i - 1]) >= _KNEE_ZONE_CAP_M
		for j: int in sides:
			var j1: int = (j + 1) % sides
			var ids: Array[int] = [rings[i][j], rings[i][j1], rings[i + 1][j1], rings[i + 1][j]]
			var uvs: Array[Vector2] = []
			for id: int in ids:
				var p: Vector3 = b.position(id)
				var u: float = fposmod(atan2(p.x - axis.x, p.z - axis.z) / TAU, 1.0)
				var v: float = 0.25
				if sock:
					v = 0.5 * clampf((_SOCK_TOP_Y_M - p.y) / _SOCK_SIDE_M, 0.0, 1.0)
				uvs.append(Vector2(u, v))
			var zone: int = sock_zone if sock else thigh_zone
			if knee:
				var front: float = -(b.position(ids[0]) + b.position(ids[1])
						- Vector3(axis.x, 0.0, 0.0) * 2.0).normalized().z
				if front > 0.5:
					zone = knee_zone
			b.quad(ids[0], ids[1], ids[2], ids[3], uvs[0], uvs[1], uvs[2], uvs[3],
					zone, inside, true)
	var last: PackedInt32Array = rings[rings.size() - 1]
	var bottom_y: float = _LEG_RINGS[_LEG_RINGS.size() - 1].x
	var foot: int = b.vertex(Vector3(axis.x, bottom_y, 0.0), [binds[2]], [1.0])
	for j: int in sides:
		b.tri(foot, last[j], last[(j + 1) % sides], Vector2(0.75, 0.75),
				Vector2(0.75, 0.75), Vector2(0.75, 0.75), sock_zone,
				Vector3(axis.x, bottom_y + 0.1, 0.0))
