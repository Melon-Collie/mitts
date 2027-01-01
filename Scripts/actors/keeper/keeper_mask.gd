class_name KeeperMask
extends RefCounted

# The keeper's mask: a shell in broad flat panels, as the skaters' helmets are
# (SkaterHelmetForm), its face opening cut out of it and spanned by a cage of a
# few square bars, his face behind that; and the guard round his neck. Built in
# the mask's box frame from sections in the head bone's (origin on the neck's line
# at chin height, −Z forward), inside the box.
#
# A grid of panels: columns run down the wall from the cap to the rim, and each
# column on the front half is joined over the cap to its opposite on the back.

const S := KeeperMeshKit.Slot

# One side's columns from the front, (degrees off dead front, how far proud (m)):
# a raised strip runs from the brow over the crown and down the back. Column i is
# joined over the cap to the i-th from the back.
const _COLUMNS: Array[Vector2] = [
	Vector2(17.0, 0.005), Vector2(21.0, 0.0), Vector2(44.0, 0.0), Vector2(80.0, 0.0),
	Vector2(112.0, 0.0), Vector2(142.0, 0.0), Vector2(159.0, 0.0), Vector2(163.0, 0.005),
]
# Each column's heights, crown down to the rim: the chin in front, the jaw cut up
# under the ear, the backplate down to the nape.
const _HEIGHTS: Array[Array] = [
	[0.238, 0.203, 0.140, 0.068, 0.018, -0.040], [0.238, 0.203, 0.140, 0.068, 0.018, -0.040],
	[0.238, 0.197, 0.140, 0.084, 0.022, -0.030], [0.238, 0.197, 0.145, 0.090, 0.045, 0.006],
	[0.238, 0.200, 0.155, 0.112, 0.075, 0.046], [0.238, 0.200, 0.155, 0.110, 0.070, 0.034],
	[0.238, 0.200, 0.155, 0.110, 0.068, 0.030], [0.238, 0.200, 0.155, 0.110, 0.068, 0.030],
]
# The wall's section by height, crown down: (height, depth to the front, half
# width, depth to the back).
const _SECTIONS: Array[Vector4] = [
	Vector4(0.238, 0.108, 0.092, 0.092), Vector4(0.200, 0.142, 0.113, 0.113),
	Vector4(0.140, 0.149, 0.119, 0.119), Vector4(0.070, 0.151, 0.114, 0.112),
	Vector4(0.018, 0.150, 0.094, 0.092), Vector4(-0.040, 0.132, 0.066, 0.070),
]
# How square it is seen from above (a superellipse's exponent).
const _SQUARENESS: float = 2.3
const _CROWN_Y: float = 0.2655
const _CROWN_FALL_M: float = 0.014
const _CAP_HALF_WIDTH_M: float = 0.092
const _CAP_ROW: int = -1
const _RIM_ROW: int = 5
# The face opening: out to this column either side, between these rows.
const _OPEN_COLUMN: int = 2
const _OPEN_ROWS := Vector2i(1, 3)
# The dark inside of the shell, behind the front of the face.
const _INSIDE_Z: float = -0.090
# The underside closes to a point here, flat across his chin and nape.
const _LINER_Y: float = 0.02

# A skater's head on the stock face (SkaterFaceMesh) inside the shell: narrowed
# and flattened to fit it, its eyes in the cage's eye openings.
const _FACE_SCALE := Vector3(0.85, 0.83, 0.75)
const _FACE_CENTER := Vector3(0.0, 0.147, -0.024)

# The cage, flat across the front and folded back to the shell at each side:
# where it folds, and where it meets the shell, (half width, z). Its bars are
# square, half a side thick.
const _CAGE_FOLD := Vector2(0.046, -0.161)
const _CAGE_SIDE := Vector2(0.099, -0.106)
const _BAR_M: float = 0.0038
const _FRAME_M: float = 0.0050
# The frame's top and bottom, in the middle and at its sides.
const _CAGE_TOP := Vector2(0.207, 0.198)
const _CAGE_BOTTOM := Vector2(0.066, 0.084)
# The bars across: the one under the eyes, dipped at the nose, and one over the
# mouth, each (height in the middle, at the sides). The eyes look out over the
# first, either side of the middle bar.
const _CAGE_BARS: Array[Vector2] = [Vector2(0.126, 0.148), Vector2(0.095, 0.113)]

# The neck guard, a tube from inside the shell to inside the collar: (half width,
# half depth, height, z) at its top in the head's frame, and at its foot, its height down
# from the protector's top, in the chest box's.
const _NECK_TOP := Vector4(0.062, 0.058, 0.055, 0.030)
const _NECK_FOOT := Vector4(0.074, 0.062, -0.03, 0.0)
const _NECK_SIDES: int = 8

var _k: KeeperMeshKit = null
var _o := Vector3.ZERO


static func build(k: KeeperMeshKit, h: Vector3) -> void:
	var mask := KeeperMask.new()
	mask._k = k
	mask._o = head_origin(h)
	mask._shell()
	mask._inside()
	mask._cage()


# The head bone's origin in the mask's box frame.
static func head_origin(h: Vector3) -> Vector3:
	return Vector3(0.0, -h.y + KeeperGear.MASK_BELOW_CHIN_M, h.z - KeeperGear.MASK_BACK_M)


func _shell() -> void:
	var last: int = _COLUMNS.size() - 1
	for row: int in range(_CAP_ROW, _RIM_ROW):
		if not _open(0, row):
			_panel([_at(0, row, -1.0), _at(0, row, 1.0), _at(0, row + 1, 1.0), _at(0, row + 1, -1.0)])
		_panel([_at(last, row, 1.0), _at(last, row, -1.0), _at(last, row + 1, -1.0),
				_at(last, row + 1, 1.0)])
		for column: int in last:
			if _open(column + 1, row):
				continue
			for side: float in [1.0, -1.0]:
				_panel([_at(column, row, side), _at(column + 1, row, side),
						_at(column + 1, row + 1, side), _at(column, row + 1, side)])


# Whether the panel below `row`, in from `column`, is the face opening's.
static func _open(column: int, row: int) -> bool:
	return column <= _OPEN_COLUMN and row >= _OPEN_ROWS.x and row < _OPEN_ROWS.y


func _panel(c: Array[Vector3]) -> void:
	_k.quad(S.HELMET, c[0], c[1], c[2], c[3], _o + Vector3(0.0, 0.12, 0.0))


# A grid corner on the `side` (+1, −1) half, in the box's frame.
func _at(column: int, row: int, side: float) -> Vector3:
	var p: Vector3
	var proud: float = _COLUMNS[column].y
	if row == _CAP_ROW:
		p = (_wall(column, 0) + _wall(_COLUMNS.size() - 1 - column, 0)) * 0.5
		p.y = _CROWN_Y - _CROWN_FALL_M * pow(p.x / _CAP_HALF_WIDTH_M, 2.0) + proud
	else:
		p = _wall(column, row)
		p += (p - Vector3(0.0, 0.12, 0.0)).normalized() * proud
	return _o + Vector3(p.x * side, p.y, p.z)


static func _wall(column: int, row: int) -> Vector3:
	var off: float = deg_to_rad(_COLUMNS[column].x)
	var y: float = _HEIGHTS[column][row]
	var section: Vector4 = _SECTIONS[_SECTIONS.size() - 1]
	for i: int in _SECTIONS.size() - 1:
		if y >= _SECTIONS[i + 1].x:
			section = _SECTIONS[i].lerp(_SECTIONS[i + 1],
					inverse_lerp(_SECTIONS[i].x, _SECTIONS[i + 1].x, y))
			break
	var depth: float = section.y if cos(off) > 0.0 else section.w
	var out: float = pow(pow(absf(sin(off)) / section.z, _SQUARENESS)
			+ pow(absf(cos(off)) / depth, _SQUARENESS), -1.0 / _SQUARENESS)
	return Vector3(sin(off) * out, y, -cos(off) * out)


# The dark lining: from the opening's edge back to a wall the face stands out of,
# and the underside.
func _inside() -> void:
	var edge: Array[Vector3] = []
	for side: float in [1.0, -1.0]:
		var half: Array[Vector3] = []
		for column: int in _OPEN_COLUMN + 1:
			half.append(_at(column, _OPEN_ROWS.x, side))
		for row: int in range(_OPEN_ROWS.x + 1, _OPEN_ROWS.y):
			half.append(_at(_OPEN_COLUMN, row, side))
		for column: int in range(_OPEN_COLUMN, -1, -1):
			half.append(_at(column, _OPEN_ROWS.y, side))
		if side < 0.0:
			half.reverse()
		edge.append_array(half)
	var middle := Vector3(0.0, _o.y + 0.137, _o.z + _INSIDE_Z)
	var behind: Vector3 = middle + Vector3.BACK
	for i: int in edge.size():
		var a: Vector3 = edge[i]
		var b: Vector3 = edge[(i + 1) % edge.size()]
		var a_in := Vector3(a.x, a.y, middle.z)
		var b_in := Vector3(b.x, b.y, middle.z)
		# The lining faces in, toward the opening's middle.
		var mid: Vector3 = (a + b) * 0.5
		_k.quad(S.STRAP, a, b, b_in, a_in, mid + (mid - middle))
		_k.tri(S.STRAP, a_in, b_in, middle, behind)
	var rim: Array[Vector3] = []
	for column: int in _COLUMNS.size():
		rim.append(_at(column, _RIM_ROW, 1.0))
	for column: int in range(_COLUMNS.size() - 1, -1, -1):
		rim.append(_at(column, _RIM_ROW, -1.0))
	for i: int in rim.size():
		_k.tri(S.STRAP, rim[i], rim[(i + 1) % rim.size()], _o + Vector3(0.0, _LINER_Y, 0.0),
				_o + Vector3(0.0, 0.25, 0.0))


func _cage() -> void:
	_bar_across(_CAGE_TOP, _FRAME_M)
	_bar_across(_CAGE_BOTTOM, _FRAME_M)
	for bar: Vector2 in _CAGE_BARS:
		_bar_across(bar, _BAR_M)
	_bar(Vector2(0.0, _CAGE_TOP.x), Vector2(0.0, _CAGE_BOTTOM.x), _BAR_M)
	for side: float in [-1.0, 1.0]:
		_bar(Vector2(side * _CAGE_SIDE.x, _CAGE_TOP.y), Vector2(side * _CAGE_SIDE.x, _CAGE_BOTTOM.y),
				_FRAME_M)
		_bar(Vector2(side * _CAGE_FOLD.x, _CAGE_BARS[0].x), Vector2(side * _CAGE_FOLD.x, _CAGE_BOTTOM.x),
				_BAR_M)


# A bar from side to side, its height `at` across the front (x) and at its ends
# (y).
func _bar_across(at: Vector2, half: float) -> void:
	_bar(Vector2(-_CAGE_FOLD.x, at.x), Vector2(_CAGE_FOLD.x, at.x), half)
	for side: float in [-1.0, 1.0]:
		_bar(Vector2(side * _CAGE_FOLD.x, at.x), Vector2(side * _CAGE_SIDE.x, at.y), half)


func _bar(a: Vector2, b: Vector2, half: float) -> void:
	_k.rod(S.CAGE, _on_cage(a), _on_cage(b), half)


func _on_cage(p: Vector2) -> Vector3:
	var back: float = clampf(inverse_lerp(_CAGE_FOLD.x, _CAGE_SIDE.x, absf(p.x)), 0.0, 1.0)
	return _o + Vector3(p.x, p.y, lerpf(_CAGE_FOLD.y, _CAGE_SIDE.y, back))


# ── His face ──────────────────────────────────────────────────────────────────

# The head and any facial hair of the man called `wearer`, as surfaces' arrays
# with every colour baked in, for the SKIN slot; `head_place` seats them. His name
# is all a client or a replay is told of him, and the face a bot of that name
# would have follows from it.
static func head_surfaces(wearer: String) -> Array[Array]:
	var face: FaceConfig = FaceConfig.from_code(BotIdentityRegistry.fallback_face_code(wearer))
	var gear: GearStyleConfig = GearStyleConfig.from_code(
			BotIdentityRegistry.fallback_gear_style_code(wearer))
	var found: Array[Array] = [SkaterFaceMesh.shared_head(face, gear.hair_color, false, false)
			.surface_get_arrays(0)]
	var beard: ArrayMesh = SkaterHeadPieces.mesh(SkaterHeadPieces.Piece.FACIAL_HAIR, face, gear)
	if beard != null:
		var color: Color = HairStyleRegistry.color_for(gear.hair_color)
		# The body's surface is opaque: stubble is its shade on his skin.
		if SkaterHairMesh.is_translucent(gear.facial_hair):
			color = SkinToneRegistry.color_for(face.skin_tone).lerp(color, SkaterHairMesh.STUBBLE_ALPHA)
		var arrays: Array = beard.surface_get_arrays(0)
		var colors := PackedColorArray()
		colors.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
		colors.fill(color)
		arrays[Mesh.ARRAY_COLOR] = colors
		found.append(arrays)
	return found


# Where a head's meshes sit in the mask's box frame. They are laid out about the
# helmet's centre, behind the head's.
static func head_place() -> Transform3D:
	return Transform3D(Basis.from_scale(_FACE_SCALE),
			head_origin(KeeperGear.half_extents(KeeperGear.Part.MASK)) + _FACE_CENTER
			+ Vector3(0.0, 0.0, SkaterMeshBuilder.HEAD_FORWARD_M * _FACE_SCALE.z))


# ── The neck guard ────────────────────────────────────────────────────────────

# The guard as a skinned surface's arrays: its top rides the mask's bone and its
# foot the chest's, each corner authored in its own bone's box frame, so it
# follows his head round on his shoulders.
static func neck_arrays() -> Array:
	var head: Vector3 = head_origin(KeeperGear.half_extents(KeeperGear.Part.MASK))
	var chest_top: float = KeeperGear.half_extents(KeeperGear.Part.CHEST).y
	var top: PackedVector3Array = KeeperMeshKit.ellipse(1, head + Vector3(0.0, _NECK_TOP.z, _NECK_TOP.w),
			_NECK_TOP.x, _NECK_TOP.y, _NECK_SIDES, PI / _NECK_SIDES)
	var foot: PackedVector3Array = KeeperMeshKit.ellipse(1,
			Vector3(0.0, chest_top + _NECK_FOOT.z, _NECK_FOOT.w), _NECK_FOOT.x, _NECK_FOOT.y,
			_NECK_SIDES, PI / _NECK_SIDES)
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i: int in _NECK_SIDES:
		var j: int = (i + 1) % _NECK_SIDES
		var out: Vector3 = Vector3(top[i].x + top[j].x, 0.0, 0.0) \
				+ Vector3(0.0, 0.0, foot[i].z + foot[j].z)
		for corner: Array in [[top, i], [top, j], [foot, j], [top, i], [foot, j], [foot, i]]:
			var ring: PackedVector3Array = corner[0]
			verts.append(ring[corner[1]])
			normals.append(out.normalized())
			bones.append_array([KeeperGear.Part.MASK if ring == top else KeeperGear.Part.CHEST, 0, 0, 0])
			weights.append_array([1.0, 0.0, 0.0, 0.0])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	return arrays
