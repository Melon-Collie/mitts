class_name KeeperMask
extends RefCounted

# The keeper's mask: a shell in broad flat panels, as the skaters' helmets are
# (SkaterHelmetForm), its face opening cut out of it and spanned by a cage of a
# few square bars, his face behind that; and the guard round his neck. Built in
# the mask's box frame from corners in the head bone's (origin on the neck's line
# at chin height, −Z forward), inside the box.
#
# A grid of panels: columns run down the wall from the cap to the rim, and each
# column on the front half is joined over the cap to its opposite on the back.

const S := KeeperMeshKit.Slot

# One side's columns from the front round to the back, each its corners from the
# crown down to the rim. The cheeks run flat from the ear in to a narrow chin,
# ahead of the brow at the opening and tapering back to a point below it; the rim
# climbs from there to under the ear, and the backplate comes down to the nape.
# Column i is joined over the cap to the i-th from the back. (Inside the opening, the corners are never drawn.)
const _COLUMNS: Array[Array] = [
	[Vector3(0.022, 0.246, -0.096), Vector3(0.026, 0.205, -0.146), Vector3.ZERO,
			Vector3(0.016, 0.077, -0.156), Vector3(0.014, 0.030, -0.157), Vector3(0.010, -0.043, -0.136)],
	[Vector3(0.056, 0.242, -0.084), Vector3(0.058, 0.202, -0.134), Vector3.ZERO,
			Vector3(0.046, 0.081, -0.138), Vector3(0.040, 0.026, -0.132), Vector3(0.030, -0.036, -0.120)],
	[Vector3(0.082, 0.232, -0.056), Vector3(0.088, 0.191, -0.109), Vector3(0.105, 0.146, -0.092),
			Vector3(0.082, 0.098, -0.108), Vector3(0.077, 0.036, -0.093), Vector3(0.056, -0.014, -0.086)],
	[Vector3(0.099, 0.225, -0.020), Vector3(0.112, 0.195, -0.050), Vector3(0.118, 0.148, -0.034),
			Vector3(0.114, 0.100, -0.049), Vector3(0.095, 0.050, -0.040), Vector3(0.082, 0.014, -0.040)],
	[Vector3(0.100, 0.225, 0.022), Vector3(0.115, 0.196, 0.022), Vector3(0.119, 0.152, 0.018),
			Vector3(0.112, 0.108, 0.014), Vector3(0.103, 0.074, 0.010), Vector3(0.095, 0.044, 0.006)],
	[Vector3(0.082, 0.231, 0.060), Vector3(0.099, 0.198, 0.074), Vector3(0.104, 0.155, 0.078),
			Vector3(0.100, 0.110, 0.074), Vector3(0.092, 0.074, 0.068), Vector3(0.084, 0.044, 0.062)],
	[Vector3(0.050, 0.240, 0.078), Vector3(0.063, 0.202, 0.104), Vector3(0.066, 0.155, 0.111),
			Vector3(0.064, 0.110, 0.108), Vector3(0.058, 0.070, 0.101), Vector3(0.052, 0.032, 0.092)],
	[Vector3(0.018, 0.244, 0.084), Vector3(0.022, 0.204, 0.115), Vector3(0.022, 0.155, 0.123),
			Vector3(0.022, 0.110, 0.120), Vector3(0.020, 0.070, 0.113), Vector3(0.018, 0.026, 0.104)],
]
const _CROWN_Y: float = 0.2655
const _CROWN_FALL_M: float = 0.014
const _CAP_HALF_WIDTH_M: float = 0.080
# How far in over the crown the cap's line comes from the corners beneath it.
const _CAP_IN: float = 0.8
const _CAP_ROW: int = -1
const _RIM_ROW: int = 5
# The face opening: out to this column either side, between these rows. Widest at
# the eyes, its sides come in to just under his mouth.
const _OPEN_COLUMN: int = 2
const _OPEN_ROWS := Vector2i(1, 3)
# The dark inside of the shell, behind the front of the face.
const _INSIDE_Z: float = -0.065
# The underside closes to a point here, flat across his chin and nape.
const _LINER_Y: float = 0.02

# A skater's head on the stock face (SkaterFaceMesh) inside the shell: narrowed
# and flattened to fit it, its eyes in the cage's eye openings.
const _FACE_SCALE := Vector3(0.85, 0.83, 0.75)
const _FACE_CENTER := Vector3(0.0, 0.147, -0.024)

# The cage, one side of it, each bar its bends from end to end. Its frame lies
# on the shell round the opening's edge, half sunk in it.
const _CAGE_FRAME: Array[Vector3] = [
	Vector3(0.0, 0.209, -0.144), Vector3(0.027, 0.209, -0.144), Vector3(0.059, 0.205, -0.133),
	Vector3(0.090, 0.194, -0.109), Vector3(0.108, 0.146, -0.086), Vector3(0.085, 0.093, -0.107),
	Vector3(0.048, 0.076, -0.139), Vector3(0.017, 0.072, -0.158), Vector3(0.0, 0.072, -0.158)]
# The cat's eyes, seen from the front (x, y), from the middle out.
const _CAGE_BARS: Array[Array] = [
	# An arch over both eyes, down inside the frame's sides to its lower corners.
	[Vector2(0.0, 0.190), Vector2(0.044, 0.188), Vector2(0.074, 0.177), Vector2(0.088, 0.154),
			Vector2(0.091, 0.128), Vector2(0.089, 0.100)],
	# A bowl under them, hung from the frame's top.
	[Vector2(0.0, 0.116), Vector2(0.027, 0.119), Vector2(0.051, 0.129), Vector2(0.070, 0.147),
			Vector2(0.081, 0.171), Vector2(0.083, 0.196)],
	# A lower bowl across his mouth, hung from the arch.
	[Vector2(0.0, 0.087), Vector2(0.029, 0.089), Vector2(0.056, 0.097), Vector2(0.077, 0.112),
			Vector2(0.091, 0.132)],
	# A small arch up from the frame's bottom to the first bowl.
	[Vector2(0.0, 0.112), Vector2(0.018, 0.110), Vector2(0.034, 0.101), Vector2(0.044, 0.088),
			Vector2(0.048, 0.074)],
	# The bar down the middle, forked at the brow.
	[Vector2(0.013, 0.210), Vector2(0.0, 0.192), Vector2(0.0, 0.070)],
]
# How far ahead the bars stand, (x, z): bowed round his face to the frame's sides.
const _CAGE_BOW: Array[Vector2] = [
	Vector2(0.0, -0.155), Vector2(0.030, -0.150), Vector2(0.060, -0.132), Vector2(0.085, -0.109),
	Vector2(0.110, -0.082)]
# Above this height they lean back to the frame at the brow, by this much a metre.
const _CAGE_BROW_Y: float = 0.190
const _CAGE_BROW_LEAN: float = 0.5
# Its bars are square, half a side thick.
const _BAR_M: float = 0.0032
const _FRAME_M: float = 0.0045
# How far past a bend a length runs, of its half thickness.
const _PAST_BEND: float = 0.35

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
	if row == _CAP_ROW:
		var behind: Vector3 = _COLUMNS[_COLUMNS.size() - 1 - column][0]
		p = ((_COLUMNS[column][0] as Vector3) + behind) * 0.5
		p.x *= _CAP_IN
		p.y = _CROWN_Y - _CROWN_FALL_M * pow(p.x / _CAP_HALF_WIDTH_M, 2.0)
	else:
		p = _COLUMNS[column][row]
	return _o + Vector3(p.x * side, p.y, p.z)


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
	for side: float in [-1.0, 1.0]:
		_bar(_CAGE_FRAME, side, _FRAME_M)
		for bar: Array in _CAGE_BARS:
			var bends: Array[Vector3] = []
			for p: Vector2 in bar:
				bends.append(_on_cage(p))
			_bar(bends, side, _BAR_M)


static func _on_cage(p: Vector2) -> Vector3:
	var i: int = 0
	while i < _CAGE_BOW.size() - 2 and p.x > _CAGE_BOW[i + 1].x:
		i += 1
	return Vector3(p.x, p.y, remap(p.x, _CAGE_BOW[i].x, _CAGE_BOW[i + 1].x, _CAGE_BOW[i].y,
			_CAGE_BOW[i + 1].y) + maxf(p.y - _CAGE_BROW_Y, 0.0) * _CAGE_BROW_LEAN)


# Each length runs on a little past its bends, which closes the notch outside them.
func _bar(bends: Array[Vector3], side: float, half: float) -> void:
	var turn := Vector3(side, 1.0, 1.0)
	for i: int in bends.size() - 1:
		var a: Vector3 = _o + bends[i] * turn
		var b: Vector3 = _o + bends[i + 1] * turn
		var past: Vector3 = (b - a).normalized() * half * _PAST_BEND
		_k.rod(S.CAGE, a - past, b + past, half)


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
