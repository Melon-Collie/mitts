extends SceneTree

# Dev visualizer: a sheet of heads as the rink draws them (SkaterFaceMesh, the
# hair and beard shells, the helmet), so a face can be SEEN without launching the
# game. A row a feature, a column an option, the rest of the face stock; plus the
# presets, a sheet of random looks, and the face gear and the helmets from round about.
#
#   .claude/hooks/render-face.sh [sheets]      # comma list: features, marks,
#                                              # presets, random, hair, tones,
#                                              # gear, helmets
#
# FACE_PREVIEW_OUT (default user://face_preview), FACE_PREVIEW_BARE=1 takes the
# helmets off, FACE_PREVIEW_YAW (degrees off facing the camera, default 25),
# FACE_PREVIEW_PITCH (default 0), MITTS_SKIN, MITTS_HAIR_COLOR and MITTS_FACE (a
# GearModelRegistry FACE_* index) dress every head the same.

const _SHEETS: Array[String] = ["features", "marks", "presets", "random", "hair", "tones", "gear",
		"helmets"]
const _CELL_M := Vector2(0.36, 0.44)
const _CELL_PX := Vector2i(270, 330)
const _HELMET := Color(0.12, 0.20, 0.45)
const _FRAMES_A_SHEET: int = 5
# (yaw, pitch) in degrees the gear sheet is seen from; the last is the play camera's.
const _GEAR_TURNS: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(30.0, 0.0), Vector2(85.0, 0.0),
		Vector2(150.0, 0.0), Vector2(20.0, 50.0)]
const _RANDOM_SEED: int = 7

var _out_dir: String = "user://face_preview"
var _sheets: Array[String] = []
var _stage: Node3D = null
var _camera := Camera3D.new()
# Drawn off the window, which the project's stretch settings size.
var _view := SubViewport.new()
var _frame: int = 0
var _bare: bool = false


func _init() -> void:
	if OS.get_environment("FACE_PREVIEW_OUT") != "":
		_out_dir = OS.get_environment("FACE_PREVIEW_OUT")
	DirAccess.make_dir_recursive_absolute(_out_dir)
	_bare = OS.get_environment("FACE_PREVIEW_BARE") == "1"
	for raw: String in OS.get_environment("FACE_PREVIEW_SHEETS").split(",", false):
		if raw in _SHEETS:
			_sheets.append(raw)
	if _sheets.is_empty():
		_sheets = _SHEETS.duplicate()
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.msaa_3d = Viewport.MSAA_4X
	root.add_child(_view)
	var world := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.17, 0.19, 0.24)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.47, 0.52)
	world.environment = env
	_view.add_child(world)
	for sun: Array in [[Vector3(-35.0, 30.0, 0.0), 1.1], [Vector3(-10.0, -150.0, 0.0), 0.4]]:
		var light := DirectionalLight3D.new()
		light.rotation_degrees = sun[0]
		light.light_energy = sun[1]
		_view.add_child(light)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.keep_aspect = Camera3D.KEEP_HEIGHT
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_view.add_child(_camera)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	_frame += 1
	if _frame == 1:
		_lay_out(_rows_of(_sheets[0]))
	elif _frame > _FRAMES_A_SHEET:
		var path: String = _out_dir.path_join("face_%s%s.png" % [_sheets[0], "_bare" if _bare else ""])
		_view.get_texture().get_image().save_png(path)
		print("saved ", ProjectSettings.globalize_path(path))
		_sheets.remove_at(0)
		_stage.queue_free()
		_frame = 0
		if _sheets.is_empty():
			quit()


# Each head as [FaceConfig, GearStyleConfig, label].
func _rows_of(sheet: String) -> Array[Array]:
	var rows: Array[Array] = []
	match sheet:
		"features":
			for field: Array in [[&"shape", FaceStyleRegistry.SHAPE_NAME_KEYS],
					[&"eyes", FaceStyleRegistry.EYES_NAME_KEYS],
					[&"brows", FaceStyleRegistry.BROWS_NAME_KEYS],
					[&"nose", FaceStyleRegistry.NOSE_NAME_KEYS],
					[&"mouth", FaceStyleRegistry.MOUTH_NAME_KEYS]]:
				var row: Array = []
				for i: int in (field[1] as Array).size():
					row.append(_head({field[0]: i}, {}, str(field[1][i])))
				rows.append(row)
		"marks":
			var row: Array = []
			for i: int in FaceStyleRegistry.MARK_NAME_KEYS.size():
				row.append(_head({&"marks": 1 << i}, {}, str(FaceStyleRegistry.MARK_NAME_KEYS[i])))
			rows = [row.slice(0, 4), row.slice(4)]
		"presets":
			var row: Array = []
			for i: int in FacePresets.ALL.size():
				var one: Array = _head({}, {}, str(FacePresets.ALL[i].name))
				FacePresets.apply(i, one[0], one[1])
				row.append(one)
			rows = [row.slice(0, 3), row.slice(3)]
		"random":
			var rng := RandomNumberGenerator.new()
			rng.seed = _RANDOM_SEED
			for _r: int in 3:
				var row: Array = []
				for _c: int in 6:
					var one: Array = _head({}, {}, "")
					FacePresets.randomize_look(one[0], one[1], rng)
					row.append(one)
				rows.append(row)
		"hair":
			var hairs: Array = []
			for style: int in HairStyleRegistry.pickable_hair():
				hairs.append(_head({}, {&"hair_style": style}, str(HairStyleRegistry.HAIR_NAME_KEYS[style])))
			var beards: Array = []
			for style: int in HairStyleRegistry.facial_count():
				beards.append(_head({&"shape": style % FaceStyleRegistry.SHAPE_NAME_KEYS.size()},
						{&"facial_hair": style}, str(HairStyleRegistry.FACIAL_NAME_KEYS[style])))
			rows = [hairs.slice(0, 6), hairs.slice(6), beards.slice(0, 6), beards.slice(6)]
		"tones":
			var row: Array = []
			for i: int in SkinToneRegistry.DISPLAY_ORDER:
				row.append(_head({&"skin_tone": i, &"mouth": row.size() % 5},
						{&"hair_color": row.size()}, "tone %d" % i))
			rows = [row.slice(0, 6), row.slice(6)]
		"gear":
			for option: int in range(1, GearModelRegistry.face_count()):
				var row: Array = []
				for turn: Vector2 in _GEAR_TURNS:
					var one: Array = _head({}, {&"helmet_face": option},
							str(GearModelRegistry.FACE_NAME_KEYS[option]))
					one.append(turn)
					row.append(one)
				var bearded: Array = _head({&"shape": FaceStyleRegistry.Shape.HEAVY},
						{&"helmet_face": option, &"facial_hair": HairStyleRegistry.FACIAL_BEARD,
						&"hair_style": HairStyleRegistry.HAIR_SHAGGY}, "")
				row.append(bearded)
				rows.append(row)
		"helmets":
			for model: int in GearModelRegistry.helmet_count():
				var row: Array = []
				for turn: Vector2 in _GEAR_TURNS:
					var one: Array = _head({}, {&"helmet_model": model},
							str(GearModelRegistry.HELMET_NAME_KEYS[model]))
					one.append(turn)
					row.append(one)
				for option: int in range(1, GearModelRegistry.face_count()):
					row.append(_head({}, {&"helmet_model": model, &"helmet_face": option,
							&"hair_style": HairStyleRegistry.HAIR_FLOW}, ""))
				rows.append(row)
	return rows


func _head(face_picks: Dictionary, gear_picks: Dictionary, label: String) -> Array:
	var face := FaceConfig.new()
	face.skin_tone = _env_int("MITTS_SKIN", SkinToneRegistry.DEFAULT_INDEX)
	for key: StringName in face_picks:
		face.set(key, face_picks[key])
	var gear := GearStyleConfig.new()
	gear.hair_color = _env_int("MITTS_HAIR_COLOR", 0)
	gear.helmet_face = _env_int("MITTS_FACE", GearModelRegistry.FACE_NONE)
	for key: StringName in gear_picks:
		gear.set(key, gear_picks[key])
	return [face, gear, label]


func _lay_out(rows: Array[Array]) -> void:
	var columns: int = 0
	for row: Array in rows:
		columns = maxi(columns, row.size())
	_view.size = Vector2i(_CELL_PX.x * columns, _CELL_PX.y * rows.size())
	_camera.size = _CELL_M.y * rows.size()
	_camera.position = Vector3(_CELL_M.x * (columns - 1) * 0.5,
			-_CELL_M.y * (rows.size() - 1) * 0.5 - 0.02, 2.0)
	_stage = Node3D.new()
	_view.add_child(_stage)
	for r: int in rows.size():
		for c: int in rows[r].size():
			_place(Vector3(_CELL_M.x * c, -_CELL_M.y * r, 0.0), rows[r][c])


func _place(at: Vector3, one: Array) -> void:
	var face: FaceConfig = one[0]
	var gear: GearStyleConfig = one[1]
	var head := Node3D.new()
	head.position = at
	var turn := Vector2(_env_int("FACE_PREVIEW_YAW", 25), _env_int("FACE_PREVIEW_PITCH", 0))
	if one.size() > 3:
		turn = one[3]
	head.basis = Basis(Vector3.RIGHT, deg_to_rad(turn.y)) \
			* Basis(Vector3.UP, PI + deg_to_rad(turn.x))
	_stage.add_child(head)
	var body := MeshInstance3D.new()
	body.mesh = SkaterMeshBuilder.shared_helmet_assembly()
	# The assembly's shell is the one the head is fitted to, not the one worn.
	var plain := StandardMaterial3D.new()
	plain.albedo_color = Color.TRANSPARENT
	plain.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	body.set_surface_override_material(SkaterMeshBuilder.HELMET_SURF_SHELL, plain)
	if not _bare:
		var shell := MeshInstance3D.new()
		shell.mesh = SkaterHelmetForm.shared(gear.helmet_model)
		shell.material_override = HelmetDecal.shell_material(_helmet_paint())
		head.add_child(shell)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = SkinToneRegistry.color_for(face.skin_tone)
	skin.roughness = 0.85
	body.set_surface_override_material(SkaterMeshBuilder.HELMET_SURF_SKIN, skin)
	head.add_child(body)
	for piece: SkaterHeadPieces.Piece in SkaterHeadPieces.Piece.values():
		var node := MeshInstance3D.new()
		node.mesh = SkaterHeadPieces.mesh(piece, face, gear, _bare)
		if node.mesh != null:
			node.material_override = SkaterHeadPieces.material(piece, gear)
		head.add_child(node)
	var label := Label3D.new()
	label.text = one[2]
	label.pixel_size = 0.0007
	label.font_size = 28
	label.position = at + Vector3(0.0, -0.225, 0.3)
	_stage.add_child(label)


func _env_int(key: String, fallback: int) -> int:
	var raw: String = OS.get_environment(key)
	return int(raw) if raw.is_valid_int() else fallback


# The shell's paint as a player's is (HelmetDecal), without his number: the
# helmet's colour over its trim strip.
func _helmet_paint() -> Texture2D:
	var image := Image.create_empty(4, HelmetDecal.SIZE.y, false, Image.FORMAT_RGB8)
	image.fill(_HELMET)
	image.fill_rect(Rect2i(0, HelmetDecal.SIZE.y - HelmetDecal._TRIM_PX, 4, HelmetDecal._TRIM_PX),
			HelmetDecal._TRIM)
	return ImageTexture.create_from_image(image)
