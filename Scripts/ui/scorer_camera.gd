class_name ScorerCamera
extends Camera3D

# The goal close-up: a low broadcast cut to the scorer celebrating, held until
# the replay's wipe covers the screen. GameCamera owns it and keeps framing
# underneath, since the cursor is still read through that camera.

# After the goal's own beat (the puck meeting the net, the lamp), so the cut
# opens on the raised stick.
const CUT_DELAY_S: float = GoalReplayRules.POST_GOAL_TAIL + 0.1
# On the air this long with no replay to hand over to, it cuts back by itself.
const _MAX_ON_AIR_S: float = GameRules.GOAL_CELEBRATION_DURATION + 1.0
const _FOV_DEG: float = 29.0
# Below his chest, looking up at him; the raised stick may leave the frame.
const _EYE_HEIGHT_M: float = 0.95
const _LOOK_HEIGHT_M: float = 1.45
# A slow push in and drift round him, so the shot is never a still.
const _PUSH_IN: float = 0.82
const _DRIFT_RAD_PER_S: float = 0.10
# The crowd behind him goes soft, as through a long lens.
const _BLUR_START_M: float = 9.0
const _BLUR_RAMP_M: float = 10.0
const _BLUR_AMOUNT: float = 0.05

var _scorer: Skater = null
var _prev_camera: Camera3D = null
var _direction := Vector2.DOWN
var _on_air_s: float = 0.0


func _ready() -> void:
	top_level = true
	fov = _FOV_DEG
	# Posed afresh every rendered frame, so it is already continuous — see
	# GameCamera._ready.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var lens := CameraAttributesPractical.new()
	lens.dof_blur_far_enabled = true
	lens.dof_blur_far_distance = _BLUR_START_M
	lens.dof_blur_far_transition = _BLUR_RAMP_M
	lens.dof_blur_amount = _BLUR_AMOUNT
	attributes = lens
	set_process(false)


func _exit_tree() -> void:
	if is_on_air():
		GameManager.is_close_up_on_air = false


func is_on_air() -> bool:
	return _scorer != null


func cut_to(scorer: Skater, others: PackedVector2Array) -> void:
	if is_on_air():
		release()
	_scorer = scorer
	_on_air_s = 0.0
	var at: Vector3 = scorer.render_transform().origin
	_direction = ScorerShotRules.camera_direction(
			Vector2(at.x, at.z), scorer.get_facing(), others)
	_prev_camera = get_viewport().get_camera_3d()
	GameManager.is_close_up_on_air = true
	set_process(true)
	_frame()
	make_current()


# Hands the view back to the camera it cut from.
func release() -> void:
	if not is_on_air():
		return
	_scorer = null
	set_process(false)
	GameManager.is_close_up_on_air = false
	if current and is_instance_valid(_prev_camera):
		_prev_camera.make_current()
	_prev_camera = null


func _process(delta: float) -> void:
	_on_air_s += delta
	if not is_instance_valid(_scorer) or not current or _on_air_s > _MAX_ON_AIR_S:
		release()
		return
	_direction = _direction.rotated(_DRIFT_RAD_PER_S * delta)
	_frame()


func _frame() -> void:
	var at: Vector3 = _scorer.render_transform().origin
	var pushed: float = lerpf(1.0, _PUSH_IN,
			clampf(_on_air_s / GameRules.GOAL_CELEBRATION_DURATION, 0.0, 1.0))
	var scorer := Vector2(at.x, at.z)
	var camera: Vector2 = ScorerShotRules.camera_at(scorer, _direction, pushed)
	# A scorer skating into the lens against the boards is shot from over him.
	var lift: float = maxf(ScorerShotRules.MIN_DISTANCE_M - scorer.distance_to(camera), 0.0)
	global_position = Vector3(camera.x, _EYE_HEIGHT_M + 2.0 * lift, camera.y)
	look_at(Vector3(at.x, _LOOK_HEIGHT_M, at.z))
