extends Node

# How live play LOOKS: the real arena under its own lights and the Video defaults,
# with skaters in both kits, a keeper and a puck held still, and a period's worth
# of skate wear on the ice, from the cameras a match is played and shown through.
# Everything placed is seeded, so two runs differ only by the change between them.
#
# Each shot also prints what the ice, a skater's shadow and the crowd measure,
# because "too grey" is a number.
#
# MITTS_FACE and MITTS_HELMET (GearModelRegistry FACE_* and HELMET_* indices)
# dress every skater the same.

const OUT_DEFAULT: String = "user://look"
const DT: float = 1.0 / 90.0
const SETTLE_TICKS: int = 45
# Frames drawn before a shot: the scratch map paints, the probe captures, and the
# camera's own transform commits.
const SETTLE_FRAMES: int = 6
const SHOT_FRAMES: int = 3
# The GPU time printed is the fastest of these: on a software rasterizer it only
# compares one run with another on the same machine, not with a real card.
const TIMED_FRAMES: int = 6
const CELEBRATION_S: float = 2.0
const WEAR_SEED: int = 7
const WEAR_STROKES: int = 2600

const HOME: int = 1
const AWAY: int = 5

# at, facing, move, side, attributes height/weight.
const SKATERS: Array[Dictionary] = [
	{"at": Vector2(0.6, 17.5), "face": Vector2(0.2, 1.0), "move": Vector2(0.0, 1.0), "home": true, "name": "Player"},
	{"at": Vector2(-3.4, 20.0), "face": Vector2(0.7, 0.7), "move": Vector2(1.0, 0.0), "home": false, "name": "Ferro"},
	{"at": Vector2(4.8, 21.5), "face": Vector2(-0.6, 0.8), "move": Vector2.ZERO, "home": true, "name": "Vasko"},
	{"at": Vector2(1.6, 23.6), "face": Vector2(-0.1, -1.0), "move": Vector2.ZERO, "home": false, "name": "Dahl"},
	{"at": Vector2(-6.5, 12.0), "face": Vector2(0.3, 1.0), "move": Vector2(0.0, 1.0), "home": true, "name": "Kovac"},
]

const PUCK_AT: Vector3 = Vector3(0.9, 0.05, 18.6)

# "game" frames as GameCamera does (height over a point on the ice, the player's
# tilt); the rest are placed.
const SHOTS: Dictionary = {
	"play": {"height": 21.0, "over": Vector2(0.0, 19.0)},
	"close": {"height": 10.0, "over": Vector2(0.6, 19.5)},
	"hardcam": {"from": Vector3(20.0, 18.0, 13.0), "look_at": Vector3(0.0, 0.0, 19.0), "fov": 28.0},
	"scorer": {"scorer": 0},
	"scorer_boards": {"scorer": 4, "at": Vector2(-11.6, 20.0)},
	"net": {"from": Vector3(3.0, 1.9, 14.0), "look_at": Vector3(-0.6, 0.8, 24.0), "fov": 45.0},
}

var _arena: Node3D = null
var _camera: Camera3D = null
var _state: Node = null
var _skaters: Array[Skater] = []
var _controllers: Array[SkaterController] = []
var _close_up := ScorerCamera.new()


class StubGameState extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func is_faceoff_prep() -> bool:
		return false


func begin(args: PackedStringArray) -> void:
	var out: String = OUT_DEFAULT
	var wanted: PackedStringArray = PackedStringArray(SHOTS.keys())
	var tries := PackedStringArray()
	for arg: String in args:
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg.begins_with("--only="):
			wanted = arg.trim_prefix("--only=").split(",", false)
		elif arg.begins_with("--try="):
			tries.append(arg.trim_prefix("--try="))
	DirAccess.make_dir_recursive_absolute(out)
	RenderingServer.viewport_set_measure_render_time(get_tree().root.get_viewport_rid(), true)

	SkaterAnimationLod.detail = SkaterAnimationLod.DETAIL_FULL
	SkaterCameraCull.enabled = false
	_arena = (load("res://Scenes/RinkArena.tscn") as PackedScene).instantiate() as Node3D
	get_tree().root.add_child(_arena)
	get_tree().current_scene = _arena
	_state = StubGameState.new()
	add_child(_state)
	_camera = Camera3D.new()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_camera.make_current()
	add_child(_close_up)
	_frame(SHOTS[wanted[0]] as Dictionary)
	var puck: Puck = _place_puck()
	for spec: Dictionary in SKATERS:
		_place_skater(spec, puck)
	_place_goalie(puck)
	PlayerPrefs.apply_video()
	await get_tree().process_frame
	_wear_the_ice()
	await _draw(SETTLE_FRAMES)

	await _shoot(wanted, out, "")
	for spec: String in tries:
		_apply(spec.get_slice(":", 1))
		await _shoot(wanted, out, spec.get_slice(":", 0) + "_")
	get_tree().quit()


# `--try=name:env.tonemap_mode=2;ice.subsurface_fade=0.05` shoots the set again
# with those values, so a sweep costs one launch. Tries stack: each starts from
# the one before. `env` is the Environment, `ice` and `crowd` shader parameters.
func _apply(settings: String) -> void:
	var env: Environment = (_arena.find_child("WorldEnvironment", true, false) as WorldEnvironment).environment
	var rink: HockeyRink = _arena.find_child("Rink", true, false) as HockeyRink
	for setting: String in settings.split(";", false):
		var path: String = setting.get_slice("=", 0)
		var value: Variant = str_to_var(setting.get_slice("=", 1))
		var param: String = path.get_slice(".", 1)
		match path.get_slice(".", 0):
			"env":
				env.set(param, value)
			"ice":
				rink._ice_material.set_shader_parameter(param, value)
			"crowd":
				ArenaCrowd.shared_material().set_shader_parameter(param, value)
			_:
				push_warning("unknown setting: %s" % path)


func _shoot(wanted: PackedStringArray, out: String, prefix: String) -> void:
	for shot: String in wanted:
		if not SHOTS.has(shot):
			push_warning("unknown shot: %s (have %s)" % [shot, ", ".join(SHOTS.keys())])
			continue
		_frame(SHOTS[shot] as Dictionary)
		if _close_up.is_on_air():
			# His rendered pose is kept a frame, and settling him outran it.
			await _draw(1)
			_close_up._frame()
		await _draw(SHOT_FRAMES)
		var gpu_ms: float = INF
		for _i: int in TIMED_FRAMES:
			await _draw(1)
			gpu_ms = minf(gpu_ms, RenderingServer.viewport_get_measured_render_time_gpu(
					get_tree().root.get_viewport_rid()))
		var image: Image = get_viewport().get_texture().get_image()
		image.save_png("%s/%s%s.png" % [out, prefix, shot])
		_measure(prefix + shot, image)
		print("[look] %-16s gpu %.0f ms" % [prefix + shot, gpu_ms])


func _draw(frames: int) -> void:
	for _i: int in frames:
		await get_tree().process_frame


# The goal close-up, on a skater holding his celebration.
func _cut_to_scorer(shot: Dictionary) -> void:
	var skater: Skater = _skaters[shot["scorer"] as int]
	var controller: SkaterController = _controllers[shot["scorer"] as int]
	var at: Vector2 = shot.get("at", Vector2(skater.global_position.x, skater.global_position.z))
	skater.global_position = Vector3(at.x, skater.global_position.y, at.y)
	controller.start_celebration(CELEBRATION_S)
	var input := InputState.new()
	input.delta = DT
	for _i: int in SETTLE_TICKS:
		input.host_timestamp += DT
		var face: Vector2 = skater.get_facing()
		input.mouse_world_pos = skater.global_position + Vector3(face.x, 0.0, face.y) * 2.0
		controller._process_input(input, DT)
		skater._process(DT)
	skater.global_position = Vector3(at.x, skater.global_position.y, at.y)
	var others := PackedVector2Array()
	for other: Skater in _skaters:
		if other != skater:
			others.append(Vector2(other.global_position.x, other.global_position.z))
	_close_up.cut_to(skater, others)
	# Held at the cut: a software renderer outlasts the shot's time on the air.
	_close_up.set_process(false)


func _frame(shot: Dictionary) -> void:
	_close_up.release()
	if shot.has("scorer"):
		# The first shot is framed once before anyone is on the ice.
		if not _skaters.is_empty():
			_cut_to_scorer(shot)
		return
	if shot.has("height"):
		var height: float = shot["height"]
		var over: Vector2 = shot["over"]
		var tilt: float = PlayerPrefs.camera_tilt_deg
		_camera.fov = PlayerPrefs.fov
		_camera.global_position = Vector3(
				over.x, height, over.y + height * tan(deg_to_rad(90.0 - tilt)))
		_camera.rotation_degrees = Vector3(-tilt, 0.0, 0.0)
		return
	_camera.fov = shot["fov"]
	_camera.global_position = shot["from"]
	_camera.look_at(shot["look_at"] as Vector3)


func _place_puck() -> Puck:
	var puck: Puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	puck.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(puck)
	puck.set_physics_process(false)
	puck.global_position = PUCK_AT
	return puck


func _place_skater(spec: Dictionary, puck: Puck) -> void:
	var home: bool = spec["home"]
	var skater: Skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	skater.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(skater)
	skater.set_physics_process(false)
	var at: Vector2 = spec["at"]
	var attrs := PlayerAttributes.new(72, 195, 1, 1, 1, 1)
	skater.global_position = Vector3(at.x, GameRules.FACEOFF_SPAWN_HEIGHT, at.y)
	var gear := GearStyleConfig.new()
	var face_gear: String = OS.get_environment("MITTS_FACE")
	if face_gear.is_valid_int():
		gear.helmet_face = int(face_gear)
	var helmet: String = OS.get_environment("MITTS_HELMET")
	if helmet.is_valid_int():
		gear.helmet_model = int(helmet)
	skater.set_gear_style(gear)
	skater.set_uniform(TeamColorRegistry.get_colors(HOME if home else AWAY, 0 if home else 1))
	skater.set_jersey_info(spec["name"] as String, 10 + _skaters.size())
	skater.set_player_name(spec["name"] as String)
	skater.apply_appearance(attrs)
	var controller := SkaterController.new()
	add_child(controller)
	controller.setup(skater, puck, _state)
	controller.apply_attributes(attrs)
	var face: Vector2 = (spec["face"] as Vector2).normalized()
	controller._pose.facing = face
	skater.set_facing(face)
	var input := InputState.new()
	input.delta = DT
	input.move_vector = spec["move"]
	for _i: int in SETTLE_TICKS:
		input.host_timestamp += DT
		input.mouse_world_pos = skater.global_position + Vector3(face.x, 0.0, face.y) * 2.0
		controller._process_input(input, DT)
		skater._process(DT)
	skater.global_position = Vector3(at.x, skater.global_position.y, at.y)
	_skaters.append(skater)
	_controllers.append(controller)


func _place_goalie(puck: Puck) -> void:
	var goalie: Goalie = (load("res://Scenes/Goalie.tscn") as PackedScene).instantiate() as Goalie
	goalie.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(goalie)
	var controller := KeeperController.new()
	add_child(controller)
	controller.setup(goalie, puck, GameRules.GOAL_LINE_Z, true)
	goalie.apply_uniform(TeamColorRegistry.get_colors(HOME, 0))


# Skate cuts as a period leaves them: long shallow arcs up and down the sheet,
# thicker toward this end.
func _wear_the_ice() -> void:
	var map: IceScratchMap = _arena.find_child("IceScratchMap", true, false) as IceScratchMap
	if map == null:
		push_warning("no IceScratchMap")
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = WEAR_SEED
	var px: float = map.px_per_meter
	for _stroke: int in WEAR_STROKES:
		var at := Vector2(rng.randf_range(1.0, 25.0), rng.randf_range(28.0, 58.0))
		var heading: float = rng.randfn(PI * 0.5, 0.7)
		var turn: float = rng.randfn(0.0, 0.10)
		for _step: int in rng.randi_range(4, 14):
			var next: Vector2 = at + Vector2.from_angle(heading) * 0.35
			map._pending_segments.push_back(at * px)
			map._pending_segments.push_back(next * px)
			map._pending_alpha.push_back(rng.randf_range(0.04, 0.10))
			at = next
			heading += turn


func _measure(shot: String, image: Image) -> void:
	var ice := PackedVector3Array()
	var crowd := PackedVector3Array()
	var size: Vector2i = image.get_size()
	var space := Plane(Vector3.UP, 0.0)
	for y: int in range(0, size.y, 9):
		for x: int in range(0, size.x, 9):
			var screen := Vector2(x, y)
			var hit: Variant = space.intersects_ray(
					_camera.project_ray_origin(screen), _camera.project_ray_normal(screen))
			if hit == null:
				continue
			var at: Vector3 = hit
			var c: Color = image.get_pixel(x, y)
			if absf(at.x) < 12.0 and absf(at.z) < 26.0:
				ice.append(Vector3(c.r, c.g, c.b))
			elif absf(at.x) > 16.0 and absf(at.z) < 30.0:
				crowd.append(Vector3(c.r, c.g, c.b))
	print("[look] %-16s ice %s   bowl %s" % [shot, _summary(ice), _summary(crowd)])


# Median luma and the 5th..95th percentile spread (0..255), and mean saturation.
static func _summary(samples: PackedVector3Array) -> String:
	if samples.is_empty():
		return "-"
	var luma := PackedFloat32Array()
	var chroma: float = 0.0
	for s: Vector3 in samples:
		luma.append(255.0 * (s.x * 0.2126 + s.y * 0.7152 + s.z * 0.0722))
		chroma += Color(s.x, s.y, s.z).s
	luma.sort()
	return "luma %3.0f (%3.0f..%3.0f) sat %.2f" % [luma[luma.size() / 2],
			luma[luma.size() / 20], luma[luma.size() * 19 / 20], chroma / samples.size()]
