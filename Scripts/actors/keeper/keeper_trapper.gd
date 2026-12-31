class_name KeeperTrapper
extends RefCounted

# The trapper: its mesh, held open in the glove's box frame, and how it shuts.
# The palm to −Z, the fingers to −Y, the cuff over the wrist at +Y and the
# thumb at −X. It is one shell of leather, cupped even when open, that folds
# down its middle like a clam: the thumb side and the finger side each roll
# round the puck in the pocket (KeeperGear.GLOVE_POCKET) until their lips meet
# in front of it. Each side rolls on a chain of links; every vertex's share on
# them comes from where it lies (`bind`).

const S := KeeperMeshKit.Slot
# How many links each side rolls on. The folds' bones, in KeeperBodyRig after
# the jersey's, are the thumb side's links from the spine out, then the
# fingers'.
const _LINKS: int = 3
const FOLD_COUNT: int = _LINKS * 2

# Out from the spine, where each link turns: a puck's rim apart, so the shut
# palm is a polygon drawn round the puck.
const _LINE_M: Array[float] = [0.0185, 0.0525, 0.0860]
# Shut, how far each link turns on the one before it: past the puck's widest
# and then in, so the lips come together ahead of it.
const _LINK_RAD: Array[float] = [deg_to_rad(44.0), deg_to_rad(43.0), deg_to_rad(38.0)]
const _BEND_HALF_M: float = 0.0167
# Up the glove from the cuff's end, where the leather starts to roll and where
# it rolls in full: the heel stays round the wrist, and between the two the
# links' lines fan out to the edge.
const _ROLL_FROM_M: float = 0.045
const _ROLL_WHOLE_M: float = 0.118
# Behind the palm, where the leather still rolls and where it is the hand's own
# back, which does not.
const _HAND_FROM_Z: float = -0.006
const _HAND_WHOLE_Z: float = 0.03
# Further than any leather is from the spine.
const _CLEAR_M: float = 0.15

# The cuff round the wrist, from its end up into the shell's heel: (up the
# glove, half width, half depth). Rounded and turned in at its end, so the
# glove runs on into the arm going into it rather than ending square.
const _CUFF: Array[Vector3] = [
	Vector3(0.0, 0.068, 0.034), Vector3(0.012, 0.088, 0.046), Vector3(0.026, 0.095, 0.052),
	Vector3(0.055, 0.092, 0.052), Vector3(0.085, 0.078, 0.042), Vector3(0.105, 0.06, 0.028),
]
# How many of the cuff's sections from its end carry the accent band.
const _CUFF_BAND: int = 2
const _CUFF_ROUNDNESS: float = 2.6

# The shell's outline: (up the glove, the thumb side's edge, the fingers'
# edge). Round, the fingers' side the fuller.
const _OUTLINE: Array[Vector3] = [
	Vector3(0.062, -0.060, 0.058), Vector3(0.084, -0.082, 0.080), Vector3(0.108, -0.107, 0.105),
	Vector3(0.138, -0.122, 0.121), Vector3(0.170, -0.123, 0.124), Vector3(0.202, -0.120, 0.124),
	Vector3(0.234, -0.112, 0.120), Vector3(0.262, -0.099, 0.110), Vector3(0.286, -0.082, 0.095),
	Vector3(0.304, -0.062, 0.074), Vector3(0.316, -0.036, 0.046),
]
# Where the shell has vertices across it, from the thumb's edge to the fingers'.
const _ACROSS: Array[float] = [0.0, 0.05, 0.13, 0.21, 0.29, 0.37, 0.44, 0.50, 0.56, 0.63, 0.71, 0.79,
		0.87, 0.95, 1.0]
# The leather's thickness, its middle and its lips.
const _THICK_M: float = 0.026
const _LIP_THICK_M: float = 0.015
# How much further forward than the pocket's bottom the lips stand, open: to
# the front of the save box.
const _CUP_M: float = KeeperAnatomy.GLOVE_DEPTH_M * 0.5 + KeeperGear.GLOVE_PALM_Z
# The middle of the pocket up the glove, and how far from it the lips are.
const _POCKET_UP_M: float = KeeperAnatomy.GLOVE_HEIGHT_M * 0.5
const _CUP_RADII := Vector2(0.124, 0.158)
# The hand's back: how far it stands off the shell, where, and how far round.
const _HAND_M: float = 0.062
const _HAND_AT := Vector2(0.012, 0.125)
const _HAND_RADII := Vector2(0.078, 0.115)

const _POCKET_TINT := Color(0.66, 0.66, 0.71)
const _WEB_TINT := Color(0.58, 0.58, 0.62)
const _SEAM_TINT := Color(0.70, 0.70, 0.74)
# The outline's first rows, whose edge is the heel's and is not bound.
const _HEEL_ROWS: int = 2
# The web, over the pocket at the top: across it, and up from.
const _WEB_X := Vector2(-0.055, 0.03)
const _WEB_UP_M: float = 0.234
# How far a panel sewn on stands off the leather.
const _SEWN_M: float = 0.004


# The cuff over the wrist; the shell with its pocket darkening to the bottom, its web laced in a
# T and its lip bound in the accent; the cheater sewn up the thumb and the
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
	_shell(k, h)
	# The cheater, the T of the web's lacing, and the finger rolls.
	_sewn(k, S.ACCENT, h, Rect2(-0.108, 0.105, 0.032, 0.105), true)
	var web_x: float = (_WEB_X.x + _WEB_X.y) * 0.5
	_sewn(k, S.ACCENT, h, Rect2(web_x - 0.006, 0.236, 0.012, 0.052), true)
	_sewn(k, S.ACCENT, h, Rect2(web_x - 0.034, 0.288, 0.068, 0.011), true)
	k.tint = _SEAM_TINT
	for x: float in [-0.030, -0.002, 0.026]:
		_sewn(k, S.GLOVES, h, Rect2(x, 0.165, 0.017, 0.085), false)
	k.tint = Color.WHITE


static func _shell(k: KeeperMeshKit, h: Vector3) -> void:
	var rows: int = _OUTLINE.size()
	var cols: int = _ACROSS.size()
	for r: int in rows - 1:
		for c: int in cols - 1:
			var at: Array[Vector2] = [_at(r, c), _at(r, c + 1), _at(r + 1, c + 1), _at(r + 1, c)]
			k.tint = _shade((at[0] + at[1] + at[2] + at[3]) * 0.25)
			_face(k, S.GLOVES, h, at, true, 0.0)
			k.tint = Color.WHITE
			_face(k, S.GLOVES, h, at, false, 0.0)
	# The lip, bound all round above the heel.
	for r: int in rows - 1:
		var slot: int = S.GLOVES if r < _HEEL_ROWS else S.ACCENT
		_edge(k, slot, h, _at(r, 0), _at(r + 1, 0))
		_edge(k, slot, h, _at(r, cols - 1), _at(r + 1, cols - 1))
	for c: int in cols - 1:
		_edge(k, S.ACCENT, h, _at(rows - 1, c), _at(rows - 1, c + 1))
		_edge(k, S.GLOVES, h, _at(0, c), _at(0, c + 1))


# Where the shell's vertex in row `r`, column `c` lies: (across, up the glove).
static func _at(r: int, c: int) -> Vector2:
	var o: Vector3 = _OUTLINE[r]
	return Vector2(lerpf(o.y, o.z, _ACROSS[c]), o.x)


static func _shade(at: Vector2) -> Color:
	if at.y > _WEB_UP_M and at.x > _WEB_X.x and at.x < _WEB_X.y:
		return _WEB_TINT
	return _POCKET_TINT.lerp(Color.WHITE, smoothstep(0.15, 0.85, _out(at)))


# A panel sewn onto the palm's face (`front`) or the back, following it.
static func _sewn(k: KeeperMeshKit, slot: int, h: Vector3, on: Rect2, front: bool) -> void:
	var nx: int = maxi(ceili(on.size.x / 0.012), 1)
	var ny: int = maxi(ceili(on.size.y / 0.02), 1)
	var step := Vector2(on.size.x / float(nx), on.size.y / float(ny))
	for i: int in nx:
		for j: int in ny:
			var p: Vector2 = on.position + step * Vector2(i, j)
			var at: Array[Vector2] = [p, p + Vector2(step.x, 0.0), p + step, p + Vector2(0.0, step.y)]
			_face(k, slot, h, at, front, _SEWN_M)
			for e: int in 4:
				var on_side: bool = [j == 0, i == nx - 1, j == ny - 1, i == 0][e]
				if on_side:
					_hem(k, slot, h, at[e], at[(e + 1) % 4], on.get_center(), front)


static func _face(k: KeeperMeshKit, slot: int, h: Vector3, at: Array[Vector2], front: bool, proud: float) -> void:
	var v: Array[Vector3] = []
	for p: Vector2 in at:
		v.append(Vector3(p.x, h.y - p.y, _front(p) - proud if front else _back(p) + proud))
	var inside: Vector3 = (v[0] + v[2]) * 0.5 + (Vector3.BACK if front else Vector3.FORWARD)
	k.quad(slot, v[0], v[1], v[2], v[3], inside)


# The leather's edge from `p` to `q`, palm's face to back.
static func _edge(k: KeeperMeshKit, slot: int, h: Vector3, p: Vector2, q: Vector2) -> void:
	var inside := Vector3(0.0, h.y - _POCKET_UP_M, (_front(p) + _back(p)) * 0.5)
	k.quad(slot, Vector3(p.x, h.y - p.y, _front(p)), Vector3(q.x, h.y - q.y, _front(q)),
			Vector3(q.x, h.y - q.y, _back(q)), Vector3(p.x, h.y - p.y, _back(p)), inside)


# A sewn panel's edge from `p` to `q`, down to the leather it is sewn on.
static func _hem(k: KeeperMeshKit, slot: int, h: Vector3, p: Vector2, q: Vector2, middle: Vector2,
		front: bool) -> void:
	var a: float = _front(p) if front else _back(p)
	var b: float = _front(q) if front else _back(q)
	var proud: float = -_SEWN_M if front else _SEWN_M
	k.quad(slot, Vector3(p.x, h.y - p.y, a + proud), Vector3(q.x, h.y - q.y, b + proud),
			Vector3(q.x, h.y - q.y, b), Vector3(p.x, h.y - p.y, a), Vector3(middle.x, h.y - middle.y, a))


# How far out from the pocket's middle `at` is, 1 at the lips.
static func _out(at: Vector2) -> float:
	return minf(((at - Vector2(0.0, _POCKET_UP_M)) / _CUP_RADII).length(), 1.0)


# The palm's face: a bowl, its bottom where the puck comes to rest.
static func _front(at: Vector2) -> float:
	var out: float = _out(at)
	return KeeperGear.GLOVE_PALM_Z - _CUP_M * out * out


static func _back(at: Vector2) -> float:
	var hand: float = 1.0 - smoothstep(0.35, 1.0, ((at - _HAND_AT) / _HAND_RADII).length())
	return _front(at) + lerpf(_THICK_M, _LIP_THICK_M, _out(at)) + _HAND_M * hand


# ── Shutting ──────────────────────────────────────────────────────────────────

# The bones and weights of a vertex at `p` in the open glove, onto `bones` and
# `weights`: `glove` the glove's own bone, `first_fold` the first of the folds'.
static func bind(p: Vector3, h: Vector3, glove: int, first_fold: int, bones: PackedInt32Array,
		weights: PackedFloat32Array) -> void:
	var rolls: float = smoothstep(_ROLL_FROM_M, _ROLL_WHOLE_M, h.y - p.y) \
			* (1.0 - smoothstep(_HAND_FROM_Z, _HAND_WHOLE_Z, p.z))
	var out: float = absf(p.x) - _CLEAR_M * (1.0 - rolls)
	var side: int = first_fold + (0 if p.x < 0.0 else _LINKS)
	bones.append(glove)
	var before: float = 1.0
	for i: int in _LINKS:
		var past: float = clampf((out - _LINE_M[i] + _BEND_HALF_M) / (2.0 * _BEND_HALF_M), 0.0, 1.0)
		weights.append(before - past)
		bones.append(side + i)
		before = past
	weights.append(before)


# Where fold `f` has carried the open glove, in its box frame, `shut` of the
# way closed; `mirrored` for a right-catcher's, whose pieces are turned over
# on their own x.
static func fold(f: int, shut: float, mirrored: bool) -> Transform3D:
	var side: float = -1.0 if (f < _LINKS) != mirrored else 1.0
	var out := Transform3D.IDENTITY
	for i: int in f % _LINKS + 1:
		var line := Vector2(_LINE_M[i], _POCKET_UP_M)
		out *= _turn(Vector3(line.x * side, 0.0, _front(line)), _LINK_RAD[i] * shut * side)
	return out


# A turn of `angle` about the line down the glove through `at`.
static func _turn(at: Vector3, angle: float) -> Transform3D:
	var turn := Basis(Vector3.UP, angle)
	return Transform3D(turn, at - turn * at)
