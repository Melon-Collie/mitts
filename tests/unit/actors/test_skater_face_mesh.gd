extends GutTest

# The face sits under the face gear, which stands only a centimetre or so off it,
# so a nose or a chin tuned to read better pokes through the visor, cage and
# fishbowl without anything else noticing.

const _GAP_M: float = 0.001


func _verts(mesh: ArrayMesh) -> PackedVector3Array:
	return mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


# The least any point of a mesh has between it and the face gear in front of it.
func _least_room(mesh: ArrayMesh) -> float:
	var least: float = INF
	for v: Vector3 in _verts(mesh):
		var out := Vector3(v.x, 0.0, v.z + SkaterMeshBuilder.HEAD_FORWARD_M).normalized()
		if out.z < 0.0:
			least = minf(least, SkaterMeshBuilder.face_gear_room(v, out))
	return least


func test_every_face_stays_inside_the_face_gear() -> void:
	for shape: int in FaceStyleRegistry.SHAPE_NAME_KEYS.size():
		for i: int in maxi(FaceStyleRegistry.NOSE_NAME_KEYS.size(),
				FaceStyleRegistry.MOUTH_NAME_KEYS.size()):
			var face := FaceConfig.new()
			face.shape = shape
			face.nose = mini(i, FaceStyleRegistry.NOSE_NAME_KEYS.size() - 1)
			face.brows = face.nose
			face.eyes = face.nose
			face.mouth = i
			face.marks = (1 << FaceStyleRegistry.MARK_NAME_KEYS.size()) - 1
			assert_gt(_least_room(SkaterFaceMesh.shared_head(face, 0, true)), _GAP_M,
					"shape %d, features %d" % [shape, i])


func test_the_picks_are_baked_into_the_colours() -> void:
	var face := FaceConfig.new()
	face.skin_tone = 5
	face.eye_color = FaceStyleRegistry.EYE_COLORS.size() - 1
	var colors: PackedColorArray = SkaterFaceMesh.shared_head(face, 4, true) \
			.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert_gt(_count(colors, SkinToneRegistry.color_for(5)), colors.size() / 4, "the skin")
	assert_gt(_count(colors, FaceStyleRegistry.eye_color(face.eye_color)), 0, "the irises")
	assert_gt(_count(colors, SkaterFaceMesh.EYE_WHITE), 0, "the whites")
	assert_gt(_count(colors, Color(HairStyleRegistry.color_for(4) * SkaterFaceMesh._BROW_SHADE,
			1.0)), 0, "the brows, in the hair's colour")
	assert_true(SkaterFaceMesh.make_material().vertex_color_use_as_albedo, "and are drawn")


func test_every_mark_and_feature_changes_the_head() -> void:
	var stock: int = _verts(SkaterFaceMesh.shared_head(FaceConfig.new(), 0, true)).size()
	for mark: int in FaceStyleRegistry.MARK_NAME_KEYS.size():
		var face := FaceConfig.new()
		face.set_mark(mark, true)
		assert_gt(_verts(SkaterFaceMesh.shared_head(face, 0, true)).size(), stock,
				"mark %d is drawn" % mark)
	for field: StringName in [&"shape", &"eyes", &"brows", &"nose", &"mouth"]:
		var seen: Array[PackedVector3Array] = []
		for i: int in FaceStyleRegistry.SHAPE_NAME_KEYS.size():
			var face := FaceConfig.new()
			face.set(field, i)
			var verts: PackedVector3Array = _verts(SkaterFaceMesh.shared_head(face, 0, true))
			assert_false(seen.has(verts), "%s %d is its own" % [field, i])
			seen.append(verts)


func test_the_strap_comes_off_with_the_helmet() -> void:
	var worn: ArrayMesh = SkaterFaceMesh.shared_head(FaceConfig.new(), 0, true, true)
	var off: ArrayMesh = SkaterFaceMesh.shared_head(FaceConfig.new(), 0, true, false)
	assert_gt(_verts(worn).size(), _verts(off).size())


# The body carries a plain core inside the head; one outside it would show
# through the face.
func test_the_bodys_core_is_inside_every_head() -> void:
	for shape: int in FaceStyleRegistry.SHAPE_NAME_KEYS.size():
		var form: SkaterHeadForm = SkaterHeadForm.of(shape)
		for row: int in form.rows.size() - 1:
			for column: int in form.column_count():
				assert_gt(form.vertex(column, row).length(), SkaterMeshBuilder.HEAD_RADIUS
						* SkaterMeshBuilder.HEAD_CORE_SHARE, "shape %d row %d" % [shape, row])


# A decal is placed by the facet it lands on, so the two readings of the grid
# must agree.
func test_a_point_on_the_form_is_on_its_own_facet() -> void:
	for shape: int in FaceStyleRegistry.SHAPE_NAME_KEYS.size():
		var form: SkaterHeadForm = SkaterHeadForm.of(shape)
		for x: float in [-0.05, -0.02, 0.0, 0.03, 0.06]:
			for y: float in [0.03, 0.0, -0.05, -0.08]:
				var p: Vector3 = form.surface(form.locate(form.theta_for_x(x, y)), y)
				assert_almost_eq(p.x, x, 0.0005)
				assert_almost_eq(p.y, y, 0.0005)


func _count(colors: PackedColorArray, want: Color) -> int:
	var n: int = 0
	for c: Color in colors:
		# Vertex colour is stored at 8 bits a channel.
		if absf(c.r - want.r) + absf(c.g - want.g) + absf(c.b - want.b) < 0.02:
			n += 1
	return n
