extends GutTest

# Each helmet model is laid over the plain shell the head, the hair and the face
# gear are fitted to (SkaterMeshBuilder.helmet_shell_triangles).

const _CENTRE := Vector3(0.0, 0.03, 0.0)


func _verts(model: int) -> PackedVector3Array:
	return SkaterHelmetForm.shared(model).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]


# The model's own colour, off its trim (the vents and the liner).
func _shell(model: int) -> PackedVector3Array:
	var uvs: PackedVector2Array = SkaterHelmetForm.shared(model).surface_get_arrays(0)[
			Mesh.ARRAY_TEX_UV]
	var verts: PackedVector3Array = _verts(model)
	var out := PackedVector3Array()
	for t: int in range(0, verts.size(), 3):
		if not uvs[t].is_equal_approx(HelmetDecal.TRIM_UV):
			out.append_array([verts[t], verts[t + 1], verts[t + 2]])
	return out


# How far the shell stands from `from` along `dir`; INF where it is not there.
func _reach(shell: PackedVector3Array, from: Vector3, dir: Vector3) -> float:
	for t: int in range(0, shell.size(), 3):
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, dir, shell[t], shell[t + 1],
				shell[t + 2])
		if hit != null:
			return (hit as Vector3).distance_to(from)
	return INF


func test_every_model_covers_the_shell_the_hair_is_fitted_to() -> void:
	var plain: PackedVector3Array = SkaterMeshBuilder.helmet_shell_triangles()
	for model: int in GearModelRegistry.helmet_count():
		var shell: PackedVector3Array = _shell(model)
		var worst: float = INF
		for t: int in range(0, plain.size(), 3):
			for p: Vector3 in [plain[t], (plain[t] + plain[t + 1]) * 0.5,
					(plain[t] + plain[t + 1] + plain[t + 2]) / 3.0]:
				var dir: Vector3 = (p - _CENTRE).normalized()
				worst = minf(worst, _reach(shell, _CENTRE, dir) - p.distance_to(_CENTRE))
		assert_gt(worst, 0.0, "model %d" % model)


func test_no_hair_comes_through_the_shell() -> void:
	for model: int in GearModelRegistry.helmet_count():
		var shell: PackedVector3Array = _shell(model)
		for style: int in HairStyleRegistry.pickable_hair():
			var hair: ArrayMesh = SkaterHairMesh.shared_hair(style)
			if hair == null:
				continue
			var verts: PackedVector3Array = hair.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			var through: int = 0
			for i: int in range(0, verts.size(), 7):
				var p: Vector3 = verts[i]
				if p.y < SkaterMeshBuilder.helmet_rim_y(atan2(p.x, p.z)):
					continue
				if _reach(shell, _CENTRE, (p - _CENTRE).normalized()) < p.distance_to(_CENTRE):
					through += 1
			assert_eq(through, 0, "model %d, style %d" % [model, style])


# A panel wound the wrong way is a hole. The risers beside a raised strip face
# across the shell, so only a face turned clearly inward counts.
func test_every_panel_faces_outward() -> void:
	for model: int in GearModelRegistry.helmet_count():
		var shell: PackedVector3Array = _shell(model)
		var inward: int = 0
		for t: int in range(0, shell.size(), 3):
			var n: Vector3 = (shell[t + 2] - shell[t]).cross(shell[t + 1] - shell[t])
			var out: Vector3 = (shell[t] + shell[t + 1] + shell[t + 2]) / 3.0 - _CENTRE
			if n.length() > 1e-7 and n.normalized().dot(out.normalized()) < -0.1:
				inward += 1
		assert_eq(inward, 0, "model %d" % model)


# A vent is drawn on one panel's two triangles.
func test_every_vent_is_inside_one_panel() -> void:
	for model: int in GearModelRegistry.helmet_count():
		for vent: Array in SkaterHelmetForm._VENTS[model]:
			for corner: Vector2 in vent:
				assert_eq(corner.floor(), (vent[0] as Vector2).floor(), "model %d" % model)
			assert_lt((vent[0] as Vector2).x,
					float(SkaterHelmetForm._COLUMNS[model].size() - 1))


# Column i is joined over the cap to the i-th from the back.
func test_the_columns_pair_up_front_to_back() -> void:
	for columns: Array in SkaterHelmetForm._COLUMNS:
		assert_eq(columns.size() % 2, 0)
		for i: int in columns.size() - 1:
			assert_lt((columns[i] as Vector2).x, (columns[i + 1] as Vector2).x)


# The visor, cage and fishbowl bolt to the outside of every model.
func test_the_face_gear_hangs_outside_the_shell() -> void:
	for model: int in GearModelRegistry.helmet_count():
		var shell: PackedVector3Array = _shell(model)
		for option: int in range(1, GearModelRegistry.face_count()):
			var gear: Array = SkaterFaceGear.shared(option).surface_get_arrays(0)
			var verts: PackedVector3Array = gear[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = gear[Mesh.ARRAY_NORMAL]
			var buried: int = 0
			for i: int in range(0, verts.size(), 5):
				var p: Vector3 = verts[i]
				var out := Vector3(p.x, 0.0, p.z).normalized()
				# A bar's inner side and a block's foot may bite into the shell.
				if p.y < 0.0 or normals[i].dot(out) < 0.7:
					continue
				var reach: float = _reach(shell, Vector3(0.0, p.y, 0.0), out)
				if reach < INF and reach > Vector2(p.x, p.z).length():
					buried += 1
			assert_eq(buried, 0, "model %d, face option %d" % [model, option])


func test_a_forged_model_is_the_stock_one() -> void:
	for model: int in [-1, 99]:
		assert_same(SkaterHelmetForm.shared(model),
				SkaterHelmetForm.shared(GearModelRegistry.HELMET_CLASSIC))
