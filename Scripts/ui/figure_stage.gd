class_name FigureStage
extends TextureRect

# Players standing in a row as themselves, for a broadcast graphic: each in the
# team kit, at a place across the stage given in its own pixels. A skater is the
# player screen's figure (LockerMannequin), a goalie the rink's keeper.
#
# The camera is level and long, so a pixel is the same length anywhere on the
# row and a figure stands exactly over the lettering laid out below it.

const _FOV_DEG: float = 12.0
# A figure rises past the stage's bottom edge as it turns to face front, settling
# a little toward its `inward` side.
const _ENTER_YAW: float = deg_to_rad(75.0)
const _REST_YAW: float = deg_to_rad(20.0)
const _TURN_TIME: float = 1.0
const _RISE_TIME: float = 0.55

# Where a celebrating goalie's hands are, in keeper space.
const _KEEPER_GLOVE_UP := Vector3(-0.50, 1.85, -0.15)
const _KEEPER_BLOCKER_UP := Vector3(0.50, 1.80, -0.15)

# A picture is drawn this much finer than the screen: it costs one frame, and a
# small one shows its edges.
const _STILL_OVERSAMPLE: float = 2.0

const _KEY_ENERGY: float = 1.2
const _FILL_ENERGY: float = 0.45
const _RIM_ENERGY: float = 1.6
const _AMBIENT := Color(0.62, 0.70, 0.85)
const _AMBIENT_ENERGY: float = 0.35

# A figure that has come on is drawn once more and left as a picture, for a
# screen that stays up: neither the stage nor its figures cost anything then.
var holds_still: bool = false

var _px_per_m: float = 100.0
var _viewport: SubViewport = null
# Figures still to come, each built as it comes on and FigurePacer allows.
var _waiting: Array[Dictionary] = []
var _figures: Array[Node3D] = []
# Runs while any figure waits; the delays are counted on it.
var _clock_s: float = 0.0


# `ground_px` is how far above the stage's bottom edge the skates stand;
# negative puts them out of frame, for a figure cut at the shin.
func _init(size_px: Vector2, px_per_m: float, ground_px: float) -> void:
	custom_minimum_size = size_px
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_px_per_m = px_per_m
	_viewport = SubViewport.new()
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.msaa_3d = Viewport.MSAA_4X
	_viewport.size = Vector2i(size_px)
	add_child(_viewport)
	_light()

	var height_m: float = size_px.y / px_per_m
	var camera := Camera3D.new()
	camera.fov = _FOV_DEG
	camera.position = Vector3(0.0, height_m * 0.5 - ground_px / px_per_m,
			-height_m * 0.5 / tan(deg_to_rad(_FOV_DEG * 0.5)))
	camera.rotation.y = PI
	_viewport.add_child(camera)


func _ready() -> void:
	texture = _viewport.get_texture()
	get_viewport().size_changed.connect(_match_screen)
	_match_screen()
	set_process(not _waiting.is_empty())


# Drawn at the screen's own resolution, not the 1080p the UI is laid out in.
func _match_screen() -> void:
	var oversample: float = _STILL_OVERSAMPLE if holds_still else 1.0
	_viewport.size = Vector2i(custom_minimum_size * oversample
			* get_viewport().get_screen_transform().get_scale())
	if _viewport.render_target_update_mode == SubViewport.UPDATE_DISABLED:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


# `pose` is a FigurePoses pose. `x_px` is measured from the stage's left edge. `inward` is the side the figure
# turns toward: 1 right, -1 left. It comes on `delay` seconds from now,
# `scale_up` times life size.
func add_figure(look: PlayerLook, is_goalie: bool, colors: Dictionary, pose: int,
		x_px: float, inward: float, delay: float = 0.0, scale_up: float = 1.0) -> void:
	_waiting.append({"look": look, "is_goalie": is_goalie, "colors": colors, "pose": pose,
			"x_px": x_px, "inward": inward, "at_s": _clock_s + delay, "scale_up": scale_up})
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	set_process(true)


func clear() -> void:
	_waiting.clear()
	for figure: Node3D in _figures:
		figure.queue_free()
	_figures.clear()
	_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE


func figure_count() -> int:
	return _figures.size() + _waiting.size()


func _process(delta: float) -> void:
	_clock_s += delta
	for spot: Dictionary in _waiting:
		if _clock_s >= (spot["at_s"] as float):
			if FigurePacer.claim():
				_waiting.erase(spot)
				_bring_on(spot)
			break
	set_process(not _waiting.is_empty())


func _bring_on(spot: Dictionary) -> void:
	var look: PlayerLook = spot["look"]
	var colors: Dictionary = spot["colors"]
	var inward: float = spot["inward"]
	var pose: int = spot["pose"]
	var figure: Node3D = _keeper(look, colors, pose) if spot["is_goalie"] \
			else _skater(look, colors, pose)
	_figures.append(figure)
	figure.scale = Vector3.ONE * (spot["scale_up"] as float)
	# The camera looks along +Z, so the screen's right is the world's −X.
	figure.position = Vector3(
			-((spot["x_px"] as float) - custom_minimum_size.x * 0.5) / _px_per_m,
			-custom_minimum_size.y / _px_per_m, 0.0)
	figure.rotation.y = inward * _ENTER_YAW
	var tween: Tween = figure.create_tween().set_parallel()
	tween.tween_property(figure, "position:y", 0.0, _RISE_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(figure, "rotation:y", inward * _REST_YAW, _TURN_TIME) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if holds_still:
		tween.chain().tween_callback(_hold.bind(figure))


func _hold(figure: Node3D) -> void:
	figure.process_mode = Node.PROCESS_MODE_DISABLED
	var all_still: bool = _figures.all(func(f: Node3D) -> bool:
		return f.process_mode == Node.PROCESS_MODE_DISABLED)
	if _waiting.is_empty() and all_still:
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE


func _skater(look: PlayerLook, colors: Dictionary, pose: int) -> Node3D:
	var figure := LockerMannequin.new()
	_viewport.add_child(figure)
	figure.pose = pose
	figure.wear(look, colors)
	return figure


# The poses are written for a skater's arms: a goalie stands upright for a
# lineup pose and throws both hands up for any other.
func _keeper(look: PlayerLook, colors: Dictionary, pose: int) -> Node3D:
	var keeper := Keeper.new()
	keeper.apply_uniform(colors)
	keeper.apply_jersey_info(look.player_name, look.jersey_number)
	_viewport.add_child(keeper)
	var stance := KeeperPose.new()
	KeeperPoses.upright(stance)
	if not FigurePoses.LINEUP.has(pose):
		stance.glove_hand = _KEEPER_GLOVE_UP
		stance.glove_fingers = Vector3.UP
		stance.glove_palm = Vector3.FORWARD
		stance.blocker_reach = true
		stance.blocker_grip = _KEEPER_BLOCKER_UP
	keeper.apply_pose(stance)
	return keeper


func _light() -> void:
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = _AMBIENT
	env.ambient_light_energy = _AMBIENT_ENERGY
	var world := WorldEnvironment.new()
	world.environment = env
	_viewport.add_child(world)
	# From over the camera's shoulder, from low on the other side, and from
	# behind, which is the edge that lifts a dark kit off a dark panel.
	_lamp(Vector3(-38.0, 145.0, 0.0), _KEY_ENERGY, true)
	_lamp(Vector3(-10.0, -140.0, 0.0), _FILL_ENERGY, false)
	_lamp(Vector3(-35.0, -20.0, 0.0), _RIM_ENERGY, false)


func _lamp(degrees: Vector3, energy: float, shadows: bool) -> void:
	var lamp := DirectionalLight3D.new()
	lamp.rotation_degrees = degrees
	lamp.light_energy = energy
	lamp.shadow_enabled = shadows
	lamp.directional_shadow_max_distance = 40.0
	_viewport.add_child(lamp)
