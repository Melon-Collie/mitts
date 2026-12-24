class_name GoalieVFX
extends Node3D

# Snow off the goalie: plowed ahead of his pads while he slides on them, a puff
# from under them as they land, chips behind a hard push on his feet, and frost
# knocked off his gear where a hard shot meets it. Read off his stance and his
# drawn position on this peer, so the host, a client and a replay all show it
# with nothing on the wire.

# Down on his pads and moving at least this fast, he plows snow.
const SLIDE_MIN_SPEED: float = 1.0
# On his feet, gaining speed this fast (m/s², smoothed) throws chips behind him.
const PUSH_MIN_ACCEL: float = 5.0
const PUSH_MIN_SPEED: float = 0.8
const ACCEL_SMOOTH_RATE: float = 10.0
# The plow is this far ahead of his centre, at the leading pad.
const SLIDE_LEAD_M: float = 0.35
# A shot this fast (m/s) first knocks frost off him, and at the higher speed
# all it will. Only a stop within reach of this goalie is his.
const SAVE_MIN_M_S: float = 8.0
const SAVE_FULL_M_S: float = 30.0
const SAVE_REACH_M: float = 2.5

var _controller: GoalieController = null
var _goalie: Goalie = null
var _slide: CPUParticles3D = null
var _push: CPUParticles3D = null
var _drop: CPUParticles3D = null
var _save: CPUParticles3D = null
var _prev_pos: Vector3 = Vector3.ZERO
var _prev_vel: Vector3 = Vector3.ZERO
var _accel_fwd_avg: float = 0.0
var _last_stance: int = -1


func _ready() -> void:
	_slide = _make_snow(false, 60, 0.3, 50.0)
	_slide.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_slide.emission_box_extents = Vector3(0.35, 0.0, 0.35)
	add_child(_slide)
	_push = _make_snow(false, 30, 0.28, 35.0)
	add_child(_push)
	_drop = _make_snow(true, 24, 0.3, 80.0)
	_drop.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_drop.emission_box_extents = Vector3(0.45, 0.0, 0.2)
	_drop.direction = Vector3.UP
	_drop.initial_velocity_min = 0.6
	_drop.initial_velocity_max = 2.0
	add_child(_drop)
	_save = _make_snow(true, 16, 0.3, 70.0)
	_save.gravity = Vector3(0.0, -14.0, 0.0)
	add_child(_save)


func setup(controller: GoalieController, goalie: Goalie) -> void:
	_controller = controller
	_goalie = goalie
	_prev_pos = goalie.global_position
	GameManager.goalie_stopped_puck.connect(_on_puck_stopped)


func _process(delta: float) -> void:
	if _goalie == null or delta <= 0.0:
		return
	var pos: Vector3 = _goalie.global_position
	var moved: Vector3 = pos - _prev_pos
	_prev_pos = pos
	var stance: int = _controller.stance()
	var pads_down: int = GoalieStateMachine.pads_on_ice(stance as GoalieStateMachine.State)
	var landed: bool = _last_stance != -1 and pads_down \
			> GoalieStateMachine.pads_on_ice(_last_stance as GoalieStateMachine.State)
	_last_stance = stance
	if CosmeticFreeze.vfx or moved.length() > IceVFX.TELEPORT_THRESHOLD:
		_prev_vel = Vector3.ZERO
		_accel_fwd_avg = 0.0
		_slide.emitting = false
		_push.emitting = false
		return

	var vel := Vector3(moved.x, 0.0, moved.z) / delta
	var speed: float = vel.length()
	var accel_fwd: float = 0.0
	if speed > 0.1:
		accel_fwd = (vel - _prev_vel).dot(vel / speed) / delta
	_accel_fwd_avg = lerpf(_accel_fwd_avg, accel_fwd, minf(delta * ACCEL_SMOOTH_RATE, 1.0))
	_prev_vel = vel

	if landed:
		_drop.global_position = Vector3(pos.x, IceVFX.ICE_Y, pos.z)
		_drop.restart()

	var sliding: bool = pads_down > 0 and speed > SLIDE_MIN_SPEED
	if sliding:
		_throw(_slide, pos + vel / speed * SLIDE_LEAD_M, vel / speed, 0.3)
	_slide.emitting = sliding

	var pushing: bool = pads_down == 0 and speed > PUSH_MIN_SPEED \
			and _accel_fwd_avg > PUSH_MIN_ACCEL
	if pushing:
		_throw(_push, pos, -vel / speed, 0.5)
	_push.emitting = pushing


# `emitter` on the ice at `at`, throwing along `flat_dir` (world, unit) with
# `lift` of upward.
func _throw(emitter: CPUParticles3D, at: Vector3, flat_dir: Vector3, lift: float) -> void:
	emitter.global_position = Vector3(at.x, IceVFX.ICE_Y, at.z)
	var world_dir: Vector3 = (flat_dir + Vector3(0.0, lift, 0.0)).normalized()
	emitter.direction = emitter.global_transform.basis.inverse() * world_dir


func _on_puck_stopped(at: Vector3, speed: float) -> void:
	if _goalie == null or CosmeticFreeze.vfx or speed < SAVE_MIN_M_S:
		return
	var away: Vector3 = at - _goalie.global_position
	away.y = 0.0
	if away.length() > SAVE_REACH_M:
		return
	var t: float = clampf(inverse_lerp(SAVE_MIN_M_S, SAVE_FULL_M_S, speed), 0.0, 1.0)
	_save.global_position = at
	# Off the gear and back out the way the shot came: away from the net behind him.
	var out_z: float = -signf(_goalie.global_position.z)
	_save.direction = _save.global_transform.basis.inverse() \
			* Vector3(0.0, 0.5, out_z).normalized()
	_save.amount = int(lerpf(8.0, 24.0, t))
	_save.initial_velocity_min = lerpf(1.0, 2.0, t)
	_save.initial_velocity_max = lerpf(2.5, 6.0, t)
	_save.restart()


func _make_snow(one_shot: bool, amount: int, lifetime: float, spread: float) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.emitting = false
	e.one_shot = one_shot
	e.amount = amount
	e.lifetime = lifetime
	e.explosiveness = 0.9 if one_shot else 0.0
	e.randomness = 0.4
	e.local_coords = false
	e.spread = spread
	e.initial_velocity_min = 1.0
	e.initial_velocity_max = 4.0
	e.gravity = Vector3(0.0, -25.0, 0.0)
	e.scale_amount_min = 0.025
	e.scale_amount_max = 0.055
	e.mesh = IceVFX.blob(IceVFX.snow(0.8))
	return e
