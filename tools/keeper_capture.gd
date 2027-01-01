extends SceneTree

# Renders the new keeper offscreen in every taught stance, from the front, the
# side and three-quarter, so his body can be SEEN without a game: each stance
# solved by KeeperSkeleton from KeeperPoses and drawn by the Keeper actor, with
# the save boxes overlaid (KEEPER_CAPTURE_BOXES=0 hides them). One contact sheet
# per stance — front, side, three-quarter, the shooter's view from the dot line,
# his back and the mouth as a shot straight on sees it (KeeperSeams: his body
# grey, where a puck cannot fit pale, its seams red) — plus one of every stance
# from the front. KEEPER_CAPTURE_STANCES names a
# comma-separated subset, which may include the reaches (_REACHES: a hand put up
# or out, as a save takes it); KEEPER_CAPTURE_SCALE enlarges the tiles;
# KEEPER_CAPTURE_FOCUS names a KeeperGear part (MASK, BLOCKER...) to look at up
# close from the same directions; KEEPER_CAPTURE_TEAM picks the team slot whose
# goalie he is, in its kit (KEEPER_CAPTURE_AWAY for its away kit); KEEPER_CAPTURE_RIGHT=1 draws a
# right-catcher; KEEPER_CAPTURE_SHUT (0 to 1) shuts his trapper that far on a
# puck in its pocket.
#
# `-- --baseline` records each sheet as the baseline (user://, per machine, per
# combination of those settings); a plain run diffs every sheet against it and
# prints what moved and where, an overlay of the changed pixels beside it.
#
# Needs a real (software) renderer: run it through .claude/hooks/render-keeper.sh,
# which wraps xvfb-run and the Compatibility backend. Writes .preview/keeper/.
#
# The keeper stands at the origin facing −Z, toward the camera's "front".

const BASE_TILE := Vector2i(360, 450)
const OUT_DIR: String = "res://.preview/keeper"
const BASELINE_DIR: String = "user://keeper_capture/baseline"
# Per-channel 0-255 delta below which two pixels count as equal: software
# rasterisation is not bit-exact run to run at silhouette edges.
const DIFF_TOLERANCE: int = 6
# From the dot line, 20 ft out: both posts and the crossbar in a portrait tile.
const SHOOTER_FOV_DEG: float = 28.0
# The goal line, behind the keeper's origin.
const POST_Z: float = 0.35
# A focused part fills about a third of the tile.
const FOCUS_DIST_PER_HALF: float = 6.0

var _camera: Camera3D = null
var _keeper: Keeper = null
var _pose := KeeperPose.new()
var _skel := KeeperSkeleton.new()
var _frames: int = 0
var _views: Array = []
var _stances: Array = []
var _focus: int = KeeperGear.Part.keys().find(OS.get_environment("KEEPER_CAPTURE_FOCUS"))
var _record_baseline: bool = OS.get_cmdline_user_args().has("--baseline")
var _shut: String = OS.get_environment("KEEPER_CAPTURE_SHUT")
var _puck: Node3D = null
var _right: bool = OS.get_environment("KEEPER_CAPTURE_RIGHT") == "1"


func _init() -> void:
	var scale: float = maxf(OS.get_environment("KEEPER_CAPTURE_SCALE").to_float(), 1.0)
	DisplayServer.window_set_size(Vector2i(Vector2(BASE_TILE) * scale))
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.11, 0.14)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.57, 0.62)
	env.environment = e
	root.add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation = Vector3(deg_to_rad(-50.0), deg_to_rad(-30.0), 0.0)
	light.shadow_enabled = true
	root.add_child(light)
	var ice := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(20.0, 20.0)
	var ice_mat := StandardMaterial3D.new()
	ice_mat.albedo_color = Color(0.86, 0.90, 0.96)
	plane.material = ice_mat
	ice.mesh = plane
	root.add_child(ice)
	# The goal line and the posts, for scale.
	for x: float in [-GameRules.NET_HALF_WIDTH, GameRules.NET_HALF_WIDTH]:
		var post := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = GameRules.NET_POST_RADIUS
		cyl.bottom_radius = GameRules.NET_POST_RADIUS
		cyl.height = GameRules.NET_HEIGHT
		var red := StandardMaterial3D.new()
		red.albedo_color = Color(0.8, 0.1, 0.1)
		cyl.material = red
		post.mesh = cyl
		post.position = Vector3(x, GameRules.NET_HEIGHT * 0.5, POST_Z)
		root.add_child(post)
	_camera = Camera3D.new()
	_camera.fov = 40.0
	# The camera jumps between views: interpolated, it is drawn partway along
	# the jump while its fov has already changed.
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	root.add_child(_camera)
	_keeper = Keeper.new()
	_keeper.show_boxes = OS.get_environment("KEEPER_CAPTURE_BOXES") != "0"
	_keeper.skeleton.mirrored = _right
	_skel.mirrored = _right
	root.add_child(_keeper)
	# Once ready, which turns a node's processing on.
	_keeper.ready.connect(_keeper.set_process.bind(false))
	var team: int = OS.get_environment("KEEPER_CAPTURE_TEAM").to_int()
	_keeper.apply_uniform(TeamColorRegistry.get_colors(team, 1 if OS.has_environment("KEEPER_CAPTURE_AWAY") else 0))
	var goalie: Dictionary = BotIdentityRegistry.club_goalie(TeamColorRegistry.get_preset_name(team))
	_keeper.apply_jersey_info(goalie.name, goalie.number)
	_hold_a_puck()
	_views = [
		["front", Vector3(0.0, 1.0, -4.2)],
		["side", Vector3(-4.2, 1.0, 0.0)],
		["34", Vector3(-2.9, 1.3, -3.0)],
		["shooter", Vector3(0.0, 1.4, -(GameRules.GOAL_LINE_Z - GameRules.ICING_FACEOFF_DOT_Z))],
		["back", Vector3(0.0, 1.0, 4.2)],
	]
	_stances = [
		["upright", func(p: KeeperPose) -> void: KeeperPoses.upright(p)],
		["ready", func(p: KeeperPose) -> void: KeeperPoses.ready(p)],
		["low_ready", func(p: KeeperPose) -> void: KeeperPoses.low_ready(p)],
		["butterfly", func(p: KeeperPose) -> void: KeeperPoses.butterfly(p)],
	]
	# The one-sided stances, each named by the side its action is on.
	for side: float in [-1.0, 1.0]:
		var tag: String = "_glove" if side < 0.0 else "_blocker"
		_stances.append(["half_butterfly" + tag,
				func(p: KeeperPose) -> void: KeeperPoses.half_butterfly(p, side)])
		_stances.append(["extension" + tag,
				func(p: KeeperPose) -> void: KeeperPoses.butterfly_extension(p, side)])
		_stances.append(["kick" + tag, func(p: KeeperPose) -> void: KeeperPoses.kick(p, side)])
		# The RVH is drawn on its post, as the brain will place it.
		_stances.append(["rvh" + tag, func(p: KeeperPose) -> void: KeeperPoses.rvh(p, side),
				side])
	var only: String = OS.get_environment("KEEPER_CAPTURE_STANCES")
	if not only.is_empty():
		var keep: PackedStringArray = only.split(",")
		_stances.append_array(_REACHES.map(func(reach: Array) -> Array:
			return [reach[0], func(p: KeeperPose) -> void: _reach(p, reach[1], reach[2])]))
		_stances.append(["butterfly_hands_low", _hands_low])
		_stances = _stances.filter(func(st: Array) -> bool: return String(st[0]) in keep)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))


# Reaches, drawn only when KEEPER_CAPTURE_STANCES names them: the ready stance
# with a hand put where a save takes it (the glove's place, the blocker's or
# none), keeper space. No stance raises an arm, and a raised arm is where a
# sleeve's hang shows.
const _NO_HAND := Vector3.INF
const _REACHES: Array[Array] = [
	["reach_glove_high", Vector3(-0.55, 1.80, -0.15), _NO_HAND],
	["reach_glove_out", Vector3(-0.95, 1.30, -0.10), _NO_HAND],
	["reach_both_high", Vector3(-0.55, 1.80, -0.15), Vector3(0.55, 1.80, -0.15)],
]


# The butterfly with his hands set as low as they go (KeeperHandsLow), drawn
# only when KEEPER_CAPTURE_STANCES names it.
static func _hands_low(p: KeeperPose) -> void:
	KeeperPoses.butterfly(p)
	var hands := KeeperHandsLow.new()
	hands.asked = 0.0
	for i: int in 180:
		hands.step(1.0 / 90.0, true)
	hands.lay_over(p)


static func _reach(p: KeeperPose, glove: Vector3, blocker: Vector3) -> void:
	KeeperPoses.ready(p)
	p.glove_from_chest = false
	p.glove_hand = glove
	p.glove_fingers = Vector3(-0.2, 1.0, 0.0)
	p.blocker_reach = blocker != _NO_HAND
	if p.blocker_reach:
		p.blocker_grip = blocker


func _hold_a_puck() -> void:
	if _shut.is_empty():
		return
	_keeper.shut = _shut.to_float()
	_puck = Node3D.new()
	var disc := MeshInstance3D.new()
	disc.name = "MeshInstance3D"
	_puck.add_child(disc)
	PuckMeshBuilder.apply_puck(_puck)
	_puck.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_keeper.add_child(_puck)


var _shots: Array[Image] = []
var _fronts: Array[Image] = []
var _stance_i: int = 0
var _view_i: int = 0


func _process(_delta: float) -> bool:
	_frames += 1
	# Four frames a shot: one to place the camera, two to draw it (a changed fov
	# can land a frame late), one to read it back.
	if _frames % 4 == 1:
		if _stance_i >= _stances.size():
			_save_sheet(_fronts, "all_front")
			return true
		var s: Array = _stances[_stance_i]
		(s[1] as Callable).call(_pose)
		_keeper.apply_pose(_pose)
		_keeper.draw_now()
		if _puck != null:
			_puck.position = KeeperGear.box(_keeper.skeleton, KeeperGear.Part.GLOVE) * KeeperGear.GLOVE_POCKET
		_keeper.acceleration = Vector3.ZERO
		for i: int in KeeperJerseyTail.SETTLE_STEPS:
			_keeper.step_cloth(1.0 / 60.0, i == KeeperJerseyTail.SETTLE_STEPS - 1)
		var post: float = _post_side(s, _skel)
		_keeper.position = _on_post(post)
		_keeper.reset_physics_interpolation()
		var v: Array = _stance_views(post)[_view_i]
		var at: Vector3 = v[2] if v.size() > 2 else Vector3(0.0, 0.62, 0.0)
		_camera.position = v[1]
		_camera.fov = SHOOTER_FOV_DEG if v[0] == "shooter" else 40.0
		if _focus >= 0:
			_skel.pose(_pose)
			var part: Vector3 = _keeper.position + KeeperGear.box(_skel, _focus).origin
			var h: Vector3 = KeeperGear.half_extents(_focus)
			_camera.position = part + (v[1] - at).normalized() \
					* FOCUS_DIST_PER_HALF * maxf(h.x, maxf(h.y, h.z))
			_camera.fov = 40.0
			at = part
		_camera.look_at(at, Vector3.UP)
	elif _frames % 4 == 0:
		var img: Image = root.get_viewport().get_texture().get_image()
		_shots.append(img)
		if _view_i == 0:
			_fronts.append(img)
		_view_i += 1
		if _view_i >= _stance_views(_post_side(_stances[_stance_i], _skel)).size():
			if _focus < 0:
				_shots.append(_mouth_tile(img.get_width(), img.get_height(), img.get_format()))
			_save_sheet(_shots, String(_stances[_stance_i][0]))
			_shots = []
			_view_i = 0
			_stance_i += 1
	return false


# The post a stance is drawn on, in keeper space.
static func _post_side(stance: Array, skel: KeeperSkeleton) -> float:
	return skel.world_side(float(stance[2])) if stance.size() > 2 else 0.0


# Where the keeper stands for a stance on `post`: KeeperGear.post_pad_contact on
# the post's inner face, on the goal line; the origin off the post.
func _on_post(post: float) -> Vector3:
	if post == 0.0:
		return Vector3.ZERO
	_skel.pose(_pose)
	var c: Vector3 = KeeperGear.post_pad_contact(_skel, post)
	return Vector3(post * (GameRules.NET_HALF_WIDTH - GameRules.NET_POST_RADIUS) - c.x, 0.0,
			POST_Z - c.z)


# On a post, one more view: a shooter at a sharp angle from that side, 15° off
# the goal line, the shot the stance is for.
func _stance_views(post: float) -> Array:
	if _focus >= 0 or post == 0.0:
		return _views
	var at := Vector3(_keeper.position.x, 0.5, _keeper.position.z + 0.2)
	return _views + [["sharp", Vector3(post * 4.5, 0.9, POST_Z - 4.5 * tan(deg_to_rad(15.0))), at]]


const _MOUTH_COLORS: Array[Color] = [
	Color(0.97, 0.97, 0.98), Color(0.32, 0.34, 0.40), Color(0.78, 0.80, 0.84), Color(0.90, 0.12, 0.12),
]


# The mouth as a shot straight on sees him, cell by cell, fitted to a tile.
func _mouth_tile(w: int, h: int, format: Image.Format) -> Image:
	_skel.pose(_pose)
	var step: float = KeeperSeams.STEP_M
	var cells: PackedByteArray = KeeperSeams.classify(_skel, step)
	var nx: int = KeeperSeams.columns(step)
	var ny: int = KeeperSeams.rows(step)
	var mouth := Image.create(nx, ny, false, format)
	# Drawn from the shooter's side, as the front view is: his +X on the left.
	for j: int in ny:
		for i: int in nx:
			mouth.set_pixel(nx - 1 - i, ny - 1 - j, _MOUTH_COLORS[cells[j * nx + i]])
	var scale: float = minf(float(w) / float(nx), float(h) / float(ny))
	mouth.resize(int(nx * scale), int(ny * scale), Image.INTERPOLATE_NEAREST)
	var tile := Image.create(w, h, false, format)
	tile.fill(Color(0.10, 0.11, 0.14))
	tile.blit_rect(mouth, Rect2i(Vector2i.ZERO, mouth.get_size()),
			Vector2i((w - mouth.get_width()) / 2, (h - mouth.get_height()) / 2))
	return tile


func _save_sheet(imgs: Array[Image], name: String) -> void:
	if imgs.is_empty():
		return
	var w: int = imgs[0].get_width()
	var h: int = imgs[0].get_height()
	var cols: int = mini(imgs.size(), 7)
	var rows: int = ceili(float(imgs.size()) / float(cols))
	var sheet := Image.create(w * cols, h * rows, false, imgs[0].get_format())
	for i: int in imgs.size():
		sheet.blit_rect(imgs[i], Rect2i(0, 0, w, h), Vector2i((i % cols) * w, (i / cols) * h))
	var path: String = ProjectSettings.globalize_path("%s/%s.png" % [OUT_DIR, name])
	sheet.save_png(path)
	print("[keeper_capture] ", path)
	_check_baseline(sheet, name)


# Records the sheet as the baseline, or diffs it against the one recorded.
func _check_baseline(sheet: Image, name: String) -> void:
	var base: String = "%s/%s/%s.png" % [BASELINE_DIR, _settings_key(), name]
	if _record_baseline:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(base.get_base_dir()))
		sheet.save_png(base)
		return
	if not FileAccess.file_exists(base):
		print("[keeper_capture]   %s: no baseline (run with -- --baseline first)" % name)
		return
	var report: Dictionary = ImageDiff.compare(Image.load_from_file(base), sheet, DIFF_TOLERANCE)
	var count: int = report["count"]
	if count == 0:
		print("[keeper_capture]   %s: matches the baseline" % name)
		return
	if count < 0:
		print("[keeper_capture]   %s: drawn at another size than its baseline (another set of stances?)"
				% name)
		return
	var box: Rect2i = report["box"]
	var diff: String = ProjectSettings.globalize_path("%s/%s_diff.png" % [OUT_DIR, name])
	(report["overlay"] as Image).save_png(diff)
	print("[keeper_capture]   %s: %d px changed (worst delta %d), box %dx%d at (%d,%d): %s"
			% [name, count, int(report["worst"]), box.size.x, box.size.y, box.position.x,
			box.position.y, diff])


# The settings a sheet was drawn with, so a baseline is only ever compared with
# a sheet drawn the same way.
static func _settings_key() -> String:
	var shut: String = OS.get_environment("KEEPER_CAPTURE_SHUT")
	return "focus-%s_team-%s%s%s_boxes-%s_scale-%s%s" % [
		OS.get_environment("KEEPER_CAPTURE_FOCUS"), OS.get_environment("KEEPER_CAPTURE_TEAM"),
		"_away" if OS.has_environment("KEEPER_CAPTURE_AWAY") else "",
		"_right" if OS.get_environment("KEEPER_CAPTURE_RIGHT") == "1" else "",
		OS.get_environment("KEEPER_CAPTURE_BOXES"), OS.get_environment("KEEPER_CAPTURE_SCALE"),
		"" if shut.is_empty() else "_shut-" + shut]
