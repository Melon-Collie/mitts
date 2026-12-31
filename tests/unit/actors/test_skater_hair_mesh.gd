extends GutTest

# Hair rides between two shells it must not cross: the head under it and the
# helmet and face gear over it. A style tuned to read better pokes through the
# visor or the shell without anything else noticing.

const _CENTRE := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)


func _verts(mesh: ArrayMesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


func _scalps() -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for style: int in HairStyleRegistry.hair_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_hair(style)
		if mesh != null:
			out.append(mesh)
	return out


func _facials(shape: int = 0, open_mouth: bool = false) -> Array[ArrayMesh]:
	var out: Array[ArrayMesh] = []
	for style: int in HairStyleRegistry.facial_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_facial_hair(style, shape, open_mouth)
		if mesh != null:
			out.append(mesh)
	return out


func test_every_style_but_the_bare_ones_has_geometry() -> void:
	for style: int in HairStyleRegistry.hair_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_hair(style)
		if style == HairStyleRegistry.HAIR_BALD:
			assert_null(mesh, "bald grows nothing")
		else:
			assert_not_null(mesh, "hair style %d has a shell" % style)
			assert_gt(_verts(mesh).size(), 0)
	for style: int in HairStyleRegistry.facial_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_facial_hair(style)
		if style == HairStyleRegistry.FACIAL_NONE:
			assert_null(mesh, "no facial hair grows nothing")
		else:
			assert_not_null(mesh, "facial style %d has a shell" % style)
	assert_eq(SkaterHairMesh.shared_hair(HairStyleRegistry.HAIR_LONG),
			SkaterHairMesh.shared_hair(HairStyleRegistry.HAIR_SHAGGY),
			"a retired style is drawn as its stand-in")
	assert_null(SkaterHairMesh.shared_hair(99), "a forged index renders bald")
	assert_null(SkaterHairMesh.shared_facial_hair(-1),
			"a forged index renders clean")


# Under the helmet the scalp fills the room between the head and the shell, and
# no further: along the ray from the helmet's centre through any vertex above
# the rim, the shell is farther out than the hair. (Below the rim hair may
# flip out past the shell's radius; the shell is not there.)
func test_the_scalp_stays_inside_the_helmet_shell() -> void:
	var shell: PackedVector3Array = SkaterMeshBuilder.helmet_shell_triangles()
	for mesh: ArrayMesh in _scalps():
		var covered: int = 0
		var worst: float = INF
		for v: Vector3 in _verts(mesh):
			if v.y < SkaterMeshBuilder.helmet_rim_y(atan2(v.x, v.z)):
				continue
			var dir: Vector3 = v.normalized()
			var room: float = INF
			for i: int in range(0, shell.size(), 3):
				var hit: Variant = Geometry3D.ray_intersects_triangle(Vector3.ZERO, dir,
						shell[i], shell[i + 1], shell[i + 2])
				if hit != null:
					room = minf(room, (hit as Vector3).length())
			if room == INF:
				continue
			covered += 1
			worst = minf(worst, room - v.length())
		assert_gt(covered, 0, "the scalp carries on under the shell")
		assert_gt(worst, 0.001, "the scalp comes within %.4f m of the shell" % worst)


# Corners inside the shell are not enough: a face whose upper corner is tucked
# under the rim and whose lower one flips out below it cuts through the shell's
# lowest band. No edge of any scalp triangle may cross a face of the shell.
func test_no_scalp_edge_crosses_the_helmet_shell() -> void:
	var shell: PackedVector3Array = SkaterMeshBuilder.helmet_shell_triangles()
	for style: int in HairStyleRegistry.hair_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_hair(style)
		if mesh == null or HairStyleRegistry.is_retired_hair(style):
			continue
		var tris: PackedVector3Array = _verts(mesh)
		var crossings: int = 0
		var first := ""
		for t: int in range(0, tris.size(), 3):
			for e: int in 3:
				var a: Vector3 = tris[t + e]
				var b: Vector3 = tris[t + (e + 1) % 3]
				for s: int in range(0, shell.size(), 3):
					if Geometry3D.segment_intersects_triangle(a, b,
							shell[s], shell[s + 1], shell[s + 2]) != null:
						crossings += 1
						if first.is_empty():
							first = "%s to %s" % [a, b]
		assert_eq(crossings, 0, "hair style %d crosses the shell %d times, first %s"
				% [style, crossings, first])


# The face gear stands a centimetre or so off the head (the same bound
# test_skater_face_mesh.gd holds the face to), down to its lower edge. Facial
# hair may hang out below that; scalp hair only meets it at the sideburns.
func test_hair_stays_inside_the_face_gear() -> void:
	for shape: int in FaceStyleRegistry.SHAPE_NAME_KEYS.size():
		var facials: Array[ArrayMesh] = _facials(shape)
		for i: int in facials.size():
			assert_gt(_least_room(facials[i]), 0.0005, "facial shell %d on shape %d" % [i, shape])
	var scalps: Array[ArrayMesh] = _scalps()
	for i: int in scalps.size():
		assert_gt(_least_room(scalps[i]), 0.0005, "scalp %d" % i)


func _least_room(mesh: ArrayMesh) -> float:
	var least: float = INF
	for v: Vector3 in _verts(mesh):
		var out := Vector3(v.x, 0.0, v.z - _CENTRE.z).normalized()
		if out.z < 0.0:
			least = minf(least, SkaterMeshBuilder.face_gear_room(v, out))
	return least


func test_facial_hair_leaves_the_mouth_bare() -> void:
	for open: bool in [false, true]:
		var mouth: Rect2 = SkaterFaceMesh.mouth_rect(open).grow(-0.001)
		var facials: Array[ArrayMesh] = _facials(FaceStyleRegistry.Shape.HEAVY, open)
		for i: int in facials.size():
			var covering: int = 0
			for v: Vector3 in _verts(facials[i]):
				if mouth.has_point(Vector2(v.x, v.y)) and v.z < 0.0:
					covering += 1
			assert_eq(covering, 0, "facial shell %d keeps off the mouth" % i)


# With the helmet off a style is the same hair, stood up.
func test_a_bare_headed_scalp_stands_no_lower_than_a_helmeted_one() -> void:
	for style: int in HairStyleRegistry.pickable_hair():
		var worn: ArrayMesh = SkaterHairMesh.shared_hair(style)
		if worn == null:
			continue
		assert_true(_top(SkaterHairMesh.shared_hair(style, true)) >= _top(worn) - 0.0005,
				"hair style %d" % style)


func _top(mesh: ArrayMesh) -> float:
	var best: float = -INF
	for v: Vector3 in _verts(mesh):
		best = maxf(best, v.y)
	return best


# Where the hair shows it must stand off the skin, or the head shows through it.
# Sampled where each style is fullest: the nape on the scalp, the chin on a beard.
func test_visible_hair_stands_off_the_head() -> void:
	var head_far: float = 0.0
	for v: Vector3 in _verts(_head(FaceStyleRegistry.Shape.OVAL)):
		if v.z > 0.05 and v.y < -0.105:
			head_far = maxf(head_far, v.z - _CENTRE.z)
	for style: int in [HairStyleRegistry.HAIR_SHORT, HairStyleRegistry.HAIR_MEDIUM,
			HairStyleRegistry.HAIR_MULLET,
			HairStyleRegistry.HAIR_SHAGGY]:
		var reach: float = 0.0
		for v: Vector3 in _verts(SkaterHairMesh.shared_hair(style)):
			if absf(v.x) < 0.01 and v.y < -0.105 and v.y > -0.118:
				reach = maxf(reach, v.z - _CENTRE.z)
		assert_gt(reach, head_far, "style %d covers the nape" % style)


# Without its ears, which stand out through a cut that shows them, or the strap,
# which is worn over a beard.
func _head(shape: int) -> ArrayMesh:
	var face := FaceConfig.new()
	face.shape = shape
	face.nose = FaceStyleRegistry.Nose.BUTTON
	return SkaterFaceMesh.shared_head(face, 0, false, false)


func _tris(mesh: ArrayMesh, offset: Vector3) -> PackedVector3Array:
	var arrays: Array = mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var out := PackedVector3Array()
	if arrays[Mesh.ARRAY_INDEX] == null:
		for v: Vector3 in verts:
			out.append(v + offset)
	else:
		for i: int in arrays[Mesh.ARRAY_INDEX]:
			out.append(verts[i] + offset)
	return out


# The ray from the head's centre that meets its sphere at height y.
func _toward(theta: float, y: float) -> Vector3:
	var r: float = SkaterMeshBuilder.HEAD_RADIUS
	var across: float = sqrt(r * r - y * y)
	return Vector3(sin(theta) * across, y, cos(theta) * across).normalized()


# Farthest hit along the ray from the head's centre, or 0 for a miss.
func _reach(tris: PackedVector3Array, dir: Vector3) -> float:
	var best: float = 0.0
	for i: int in range(0, tris.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(_CENTRE, dir,
				tris[i], tris[i + 1], tris[i + 2])
		if hit != null:
			best = maxf(best, ((hit as Vector3) - _CENTRE).length())
	return best


# Wherever a sheet shows, the skin under it must not: along every ray from the
# head's centre that meets the sheet, the sheet is farther out than the head and
# the face's features. A grid row that spans a facet crease cuts into the ridge
# and fails this as a row of teeth; a chin the beard does not rise over fails it
# as a bare patch.
func test_no_skin_shows_through_the_facial_hair() -> void:
	var skin: PackedVector3Array = _tris(_head(FaceStyleRegistry.Shape.OVAL), Vector3.ZERO)
	var facials: Array[ArrayMesh] = _facials()
	for style: int in facials.size():
		var sheet: PackedVector3Array = _tris(facials[style], Vector3.ZERO)
		var hits: int = 0
		for i: int in 24:
			for j: int in 12:
				var theta: float = PI + deg_to_rad(lerpf(-58.0, 58.0, float(i) / 23.0))
				var y: float = lerpf(-0.002, -0.125, float(j) / 11.0)
				var dir: Vector3 = _toward(theta, y)
				var hair: float = _reach(sheet, dir)
				if hair == 0.0:
					continue
				hits += 1
				assert_gt(hair, _reach(skin, dir),
						"facial shell %d clears the skin at θ %.2f, y %.3f" % [style, theta, y])
		assert_gt(hits, 2, "facial shell %d was sampled" % style)


# Every style but bald is a whole head of hair, as it would be with the helmet
# off: from the crown down past the rim all round the back and sides, but for the
# ears a cut leaves out.
func test_no_skin_shows_through_the_scalp() -> void:
	var skin: PackedVector3Array = _tris(_head(FaceStyleRegistry.Shape.OVAL), Vector3.ZERO)
	for style: int in HairStyleRegistry.hair_count():
		var mesh: ArrayMesh = SkaterHairMesh.shared_hair(style)
		if mesh == null:
			continue
		var sheet: PackedVector3Array = _tris(mesh, Vector3.ZERO)
		var hits: int = 0
		for i: int in 24:
			for j: int in 12:
				var theta: float = deg_to_rad(lerpf(-177.3, 177.3, float(i) / 23.0))
				var y: float = lerpf(0.13, -0.02, float(j) / 11.0)
				var below_rim: bool = y < SkaterMeshBuilder.helmet_rim_y(theta) - 0.004
				# The crown all round, and below it the back and sides.
				if y < 0.09 and absf(wrapf(theta, -PI, PI)) > deg_to_rad(110.0):
					continue
				var round_ear: bool = absf(absf(theta) - deg_to_rad(90.0)) < deg_to_rad(16.0)
				if y < 0.03 and round_ear and SkaterHairMesh.shows_ears(style):
					continue
				var dir: Vector3 = _toward(theta, y)
				var hair: float = _reach(sheet, dir)
				var head: float = _reach(skin, dir)
				if head == 0.0:
					continue
				hits += 1
				assert_gt(hair, head, "hair style %d covers the skin at θ %.2f, y %.3f%s"
						% [style, theta, y, " (below the rim)" if below_rim else ""])
		assert_gt(hits, 100, "hair style %d was sampled" % style)


func test_stubble_and_a_buzz_are_translucent_and_hair_is_not() -> void:
	var hair: StandardMaterial3D = SkaterHairMesh.make_material(1, false)
	assert_eq(hair.transparency, BaseMaterial3D.TRANSPARENCY_DISABLED, "hair is opaque")
	assert_eq(hair.cull_mode, BaseMaterial3D.CULL_DISABLED, "hair sheets render two-sided")
	var stubble: StandardMaterial3D = SkaterHairMesh.make_material(1, true)
	assert_eq(stubble.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA)
	assert_almost_eq(stubble.albedo_color.a, SkaterHairMesh.STUBBLE_ALPHA, 0.001)
	assert_true(SkaterHairMesh.is_translucent(HairStyleRegistry.FACIAL_STUBBLE))
	assert_false(SkaterHairMesh.is_translucent(HairStyleRegistry.FACIAL_BEARD))
	assert_true(SkaterHairMesh.is_scalp_translucent(HairStyleRegistry.HAIR_BUZZ))
	assert_false(SkaterHairMesh.is_scalp_translucent(HairStyleRegistry.HAIR_SHORT))
