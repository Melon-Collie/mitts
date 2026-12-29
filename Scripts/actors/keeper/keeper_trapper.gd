class_name KeeperTrapper
extends RefCounted

# The trapper: its mesh, held open in the glove's box frame, and how it shuts.
# The palm to −Z, the fingers to −Y, the cuff over the wrist at +Y and the
# thumb at −X. It folds round a puck in its pocket (KeeperGear.GLOVE_POCKET)
# about lines running down the glove: the thumb and its web over from one
# side, the finger section from the other, breaking once more at the knuckles.
# Every vertex's share on each fold comes from where it lies (`bind`), so the
# leather bends rather than parting at a hinge.

const S := KeeperMeshKit.Slot
# The folds' bones, in KeeperBodyRig after the jersey's.
enum Fold { THUMB, FINGERS, FINGERTIPS }
const FOLD_COUNT: int = 3

# Shut, how far each fold turns: enough that the leather comes past the puck's
# far edge on both sides without passing through it.
const _THUMB_RAD: float = deg_to_rad(80.0)
const _FINGERS_RAD: float = deg_to_rad(76.0)
const _FINGERTIPS_RAD: float = deg_to_rad(66.0)
# Where each fold turns, across the glove, and half the width it bends over.
const _THUMB_X: float = -0.056
const _FINGERS_X: float = 0.031
const _FINGERTIPS_X: float = 0.085
const _BEND_HALF_M: float = 0.012
# Up the glove from the cuff's end, where the leather starts to fold and where
# it folds in full: the cuff stays round the wrist.
const _FOLD_FROM_M: float = 0.03
const _FOLD_WHOLE_M: float = 0.15
# The mesh is cut along these lines so it has vertices to bend at: across, and
# up the glove.
const _CUTS_ACROSS: Array[float] = [_THUMB_X - _BEND_HALF_M, _THUMB_X, _THUMB_X + _BEND_HALF_M,
		-0.02, 0.0, _FINGERS_X - _BEND_HALF_M, _FINGERS_X, _FINGERS_X + _BEND_HALF_M,
		_FINGERTIPS_X - _BEND_HALF_M, _FINGERTIPS_X, _FINGERTIPS_X + _BEND_HALF_M]
const _CUTS_UP: Array[float] = [0.055, 0.075, 0.10, 0.125, _FOLD_WHOLE_M]

# Outlines are (across, up the glove from the cuff's end) in metres; depths run
# from the palm's face back.
# The cuff round the wrist, from its end up into the catching body: (up the
# glove, half width, half depth). Rounded and turned in at its end, so the
# glove runs on into the arm going into it rather than ending square.
const _CUFF: Array[Vector3] = [
	Vector3(0.0, 0.068, 0.034), Vector3(0.012, 0.088, 0.046), Vector3(0.026, 0.097, 0.052),
	Vector3(0.06, 0.10, 0.054), Vector3(0.10, 0.096, 0.052),
]
# How many of the cuff's sections from its end carry the accent band.
const _CUFF_BAND: int = 2
const _CUFF_ROUNDNESS: float = 2.6
# The catching body above the cuff: the finger section full on the outer side
# and rounding over the top, falling to the web between it and the thumb.
const _BODY: Array[Vector2] = [
	Vector2(-0.07, 0.07), Vector2(0.10, 0.07), Vector2(0.12, 0.15), Vector2(0.125, 0.22),
	Vector2(0.112, 0.268), Vector2(0.078, 0.302), Vector2(0.03, 0.32), Vector2(-0.015, 0.316),
	Vector2(-0.055, 0.296),
]
# The hand fills the body's back only over the palm: out along the fingers and
# toward the thumb it thins to this (behind the box's middle), so it can fold.
const _EDGE_BACK_M: float = -0.008
# The cheater: the cuff carried on up the thumb side as a flat panel.
const _CHEATER: Array[Vector2] = [
	Vector2(-0.105, 0.035), Vector2(-0.075, 0.035), Vector2(-0.06, 0.055), Vector2(-0.06, 0.225),
	Vector2(-0.08, 0.245), Vector2(-0.11, 0.245), Vector2(-0.125, 0.225), Vector2(-0.125, 0.06),
]
# The web between the thumb's top and the finger section, laced in a T.
const _WEB: Array[Vector2] = [
	Vector2(-0.115, 0.215), Vector2(-0.05, 0.215), Vector2(-0.045, 0.30), Vector2(-0.075, 0.318),
	Vector2(-0.115, 0.30),
]
const _WEB_TINT := Color(0.62, 0.62, 0.66)
const _POCKET_TINT := Color(0.82, 0.82, 0.85)
const _POCKET_RADII := Vector2(0.062, 0.085)


# The cuff over the wrist, the cheater up the thumb side, the catching body
# with its pocket on the palm, the T-trap laced across the web at the top, and
# finger rolls down the back.
static func build(k: KeeperMeshKit, h: Vector3) -> void:
	var cuff: Array[PackedVector3Array] = []
	for st: Vector3 in _CUFF:
		var ring: PackedVector3Array = KeeperMeshKit.rounded(h.y - st.x, st.y, st.z, st.z, 16, _CUFF_ROUNDNESS)
		for i: int in ring.size():
			ring[i].z += h.z * 0.075
		cuff.append(ring)
	var mid: Vector3 = Vector3(0.0, h.y - 0.05, h.z * 0.075)
	k.sweep(S.ACCENT, cuff.slice(0, _CUFF_BAND), mid, true, false)
	k.sweep(S.GLOVES, cuff.slice(_CUFF_BAND - 1), mid, false, true)
	var palm: float = KeeperGear.GLOVE_PALM_Z
	_leather(k, S.GLOVES, h, _BODY, palm, _body_back.bind(h.z))
	_leather(k, S.GLOVES, h, _CHEATER, -h.z, _flat.bind(-h.z * 0.2))
	_leather(k, S.ACCENT, h, _shrunk(_CHEATER, 0.75), -h.z - 0.003, _flat.bind(-h.z))
	# The pocket: shaded, not a hole, in the middle of the palm.
	k.tint = _POCKET_TINT
	var pocket: Array[Vector2] = []
	for i: int in 12:
		var t: float = TAU * float(i) / 12.0
		pocket.append(Vector2(0.028 + cos(t) * _POCKET_RADII.x, 0.19 - sin(t) * _POCKET_RADII.y))
	_leather(k, S.GLOVES, h, pocket, palm - 0.003, _flat.bind(palm))
	k.tint = _WEB_TINT
	_leather(k, S.GLOVES, h, _WEB, -h.z * 0.45, _flat.bind(-h.z * 0.1))
	k.tint = Color.WHITE
	# The T-trap's laces: its stem down the web from the top, its bar across.
	var z: float = -h.z * 0.45 - 0.004
	k.box(S.ACCENT, Vector3(-0.08, h.y - 0.265, z), Vector3(0.008, 0.045, 0.004))
	k.box(S.ACCENT, Vector3(-0.08, h.y - 0.30, z), Vector3(0.04, 0.008, 0.004))
	# The finger rolls down the back of the catching body.
	for x: float in [0.0, 0.045, 0.09]:
		var roll: Array[Vector2] = [Vector2(x - 0.016, 0.17), Vector2(x + 0.016, 0.17), Vector2(x + 0.016, 0.30),
				Vector2(x - 0.016, 0.30)]
		_leather(k, S.GLOVES, h, roll, -0.02, _roll_back.bind(h.z))


static func _flat(_x: float, z: float) -> float:
	return z


# How far back the catching body goes at `x` across it.
static func _body_back(x: float, full: float) -> float:
	return lerpf(full, _EDGE_BACK_M, smoothstep(0.02, 0.10, absf(x - 0.01)))


static func _roll_back(x: float, full: float) -> float:
	return _body_back(x, full) + 0.002


static func _shrunk(pts: Array[Vector2], scale: float) -> Array[Vector2]:
	var c := Vector2.ZERO
	for p: Vector2 in pts:
		c += p
	c /= float(pts.size())
	var out: Array[Vector2] = []
	for p: Vector2 in pts:
		out.append(c + (p - c) * scale)
	return out


# A convex outline (across, up the glove) as a sheet of leather from `front`
# back to `back.call(x)`, cut along the lines it bends at.
static func _leather(k: KeeperMeshKit, slot: int, h: Vector3, outline: Array[Vector2], front: float,
		back: Callable) -> void:
	var whole := PackedVector2Array(outline)
	var centre := Vector2.ZERO
	for p: Vector2 in outline:
		centre += p
	centre /= float(outline.size())
	var inside := Vector3(centre.x, h.y - centre.y, (front + float(back.call(centre.x))) * 0.5)
	var strips: Array[PackedVector2Array] = _cut([whole], _CUTS_ACROSS, Vector2.RIGHT)
	for piece: PackedVector2Array in _cut(strips, _CUTS_UP, Vector2.DOWN):
		var a := PackedVector3Array()
		var b := PackedVector3Array()
		for p: Vector2 in piece:
			a.append(Vector3(p.x, h.y - p.y, front))
			b.append(Vector3(p.x, h.y - p.y, float(back.call(p.x))))
		for i: int in range(1, piece.size() - 1):
			k.tri(slot, a[0], a[i], a[i + 1], a[0] + Vector3.BACK)
			k.tri(slot, b[0], b[i], b[i + 1], b[0] + Vector3.FORWARD)
		for i: int in piece.size():
			var j: int = (i + 1) % piece.size()
			if _on_a_cut(piece[i], piece[j]):
				continue
			k.quad(slot, a[i], a[j], b[j], b[i], inside)


# `pieces` (convex) each cut along every line at `lines` along `axis`.
static func _cut(pieces: Array[PackedVector2Array], lines: Array[float], axis: Vector2) -> Array[PackedVector2Array]:
	for at: float in lines:
		var out: Array[PackedVector2Array] = []
		for piece: PackedVector2Array in pieces:
			for keep: float in [-1.0, 1.0]:
				var half: PackedVector2Array = _half(piece, at, axis, keep)
				if half.size() >= 3:
					out.append(half)
		pieces = out
	return pieces


# What of a convex piece lies on the `keep` side of the line at `at` along
# `axis`; nothing where only its edge touches it.
static func _half(piece: PackedVector2Array, at: float, axis: Vector2, keep: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var deepest: float = 0.0
	for i: int in piece.size():
		var p: Vector2 = piece[i]
		var q: Vector2 = piece[(i + 1) % piece.size()]
		var dp: float = (p.dot(axis) - at) * keep
		var dq: float = (q.dot(axis) - at) * keep
		deepest = maxf(deepest, dp)
		if dp >= 0.0:
			out.append(p)
		if dp * dq < 0.0:
			out.append(p.lerp(q, dp / (dp - dq)))
	return out if deepest > 1e-6 else PackedVector2Array()


# Whether the edge from `p` to `q` was made by a cut, so has leather on both
# sides of it.
static func _on_a_cut(p: Vector2, q: Vector2) -> bool:
	for at: float in _CUTS_ACROSS:
		if absf(p.x - at) < 1e-6 and absf(q.x - at) < 1e-6:
			return true
	for at: float in _CUTS_UP:
		if absf(p.y - at) < 1e-6 and absf(q.y - at) < 1e-6:
			return true
	return false


# ── Shutting ──────────────────────────────────────────────────────────────────

# The bones and weights of a vertex at `p` in the open glove, onto `bones` and
# `weights`: `glove` the glove's own bone, `first_fold` the first of the folds'.
static func bind(p: Vector3, h: Vector3, glove: int, first_fold: int, bones: PackedInt32Array,
		weights: PackedFloat32Array) -> void:
	var folds: float = smoothstep(_FOLD_FROM_M, _FOLD_WHOLE_M, h.y - p.y)
	var thumb: float = folds * _past(-p.x, -_THUMB_X)
	var fingers: float = folds * _past(p.x, _FINGERS_X)
	var tips: float = folds * _past(p.x, _FINGERTIPS_X)
	bones.append_array([glove, first_fold + Fold.THUMB, first_fold + Fold.FINGERS, first_fold + Fold.FINGERTIPS])
	weights.append_array([1.0 - thumb - fingers, thumb, fingers - tips, tips])


static func _past(x: float, line: float) -> float:
	return clampf((x - line + _BEND_HALF_M) / (2.0 * _BEND_HALF_M), 0.0, 1.0)


# Where fold `f` has carried the open glove, in its box frame, `shut` of the
# way closed; `mirrored` for a right-catcher's, whose pieces are turned over
# on their own x.
static func fold(f: int, shut: float, mirrored: bool) -> Transform3D:
	var side: float = -1.0 if mirrored else 1.0
	var palm: float = KeeperGear.GLOVE_PALM_Z
	if f == Fold.THUMB:
		return _turn(Vector3(_THUMB_X * side, 0.0, palm), -_THUMB_RAD * shut * side)
	var fingers: Transform3D = _turn(Vector3(_FINGERS_X * side, 0.0, palm), _FINGERS_RAD * shut * side)
	if f == Fold.FINGERS:
		return fingers
	return fingers * _turn(Vector3(_FINGERTIPS_X * side, 0.0, palm), _FINGERTIPS_RAD * shut * side)


# A turn of `angle` about the line down the glove through `at`.
static func _turn(at: Vector3, angle: float) -> Transform3D:
	var turn := Basis(Vector3.UP, angle)
	return Transform3D(turn, at - turn * at)
