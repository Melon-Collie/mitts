class_name BladeSprayVFX
extends Node3D

# Snow off a stick's blade: a puff where it lands on the puck (the catch), a
# flick off it as it lets the puck go (the release), a scrape from the toe
# through a toe drag, and the chips a slapshot's swing cuts out of the ice. Thrown along the way the hands move the puck, harder the
# harder the stroke. Cosmetic, per machine, off the carry events every peer
# raises for every carrier.

# A catch or release at this stroke speed (m/s) throws its full burst.
const FULL_STROKE_M_S: float = 4.0
# Bursts can overlap a hard dangle's strokes, so they round-robin a few
# one-shot emitters rather than restarting one mid-burst.
const BURST_POOL: int = 3
# A toe drag scrapes once it is this far in (Skater.get_toe_drag_factor) and the
# puck moves at least this fast off the body (m/s).
const SCRAPE_MIN_DRAG: float = 0.5
const SCRAPE_MIN_SPEED: float = 0.8
# Where along the blade the toe scrapes, heel 0 to toe 1.
const TOE_U: float = 0.9
# A slapshot's strike throws this many chips at no charge and at full.
const STRIKE_AMOUNT_SOFT: int = 14
const STRIKE_AMOUNT_HARD: int = 40
const STRIKE_SPEED_SOFT: float = 2.5
const STRIKE_SPEED_HARD: float = 7.0

var _skater: Skater = null
var _bursts: Array[CPUParticles3D] = []
var _next_burst: int = 0
var _scrape: CPUParticles3D = null
var _strike: CPUParticles3D = null
var _last_shot_state: int = -1
# The charge as last seen in a wind-up: it is spent by the frame the swing shows.
var _wound_charge: float = 0.0


func _ready() -> void:
	for _i: int in BURST_POOL:
		var b: CPUParticles3D = _make_emitter(true)
		add_child(b)
		_bursts.append(b)
	_scrape = _make_emitter(false)
	add_child(_scrape)
	_strike = _make_emitter(true)
	_strike.spread = 30.0
	_strike.lifetime = 0.35
	_strike.scale_amount_max = 0.045
	add_child(_strike)


func watch(skater: Skater) -> void:
	_skater = skater
	skater.carry_caught.connect(_on_caught)
	skater.carry_face_changed.connect(_on_face_changed)


func _on_caught(stroke_speed: float) -> void:
	_burst(0.5, stroke_speed, 1.0)


func _on_face_changed(cause: int, speed: float, _travel_m: float) -> void:
	if cause == CarryStrokeState.Cause.RELEASE:
		_burst(TOE_U, speed, 0.6)


func _burst(u: float, stroke_speed: float, share: float) -> void:
	if CosmeticFreeze.vfx or _skater == null or _skater.is_ghost:
		return
	var strength: float = clampf(stroke_speed / FULL_STROKE_M_S, 0.0, 1.0) * share
	if strength < 0.15:
		return
	var e: CPUParticles3D = _bursts[_next_burst]
	_next_burst = (_next_burst + 1) % BURST_POOL
	_aim(e, u)
	e.initial_velocity_min = 0.6 * strength
	e.initial_velocity_max = 2.4 * strength
	e.restart()


func _process(_delta: float) -> void:
	if _skater == null:
		return
	_watch_for_strike()
	var scraping: bool = not CosmeticFreeze.vfx and not _skater.is_ghost \
			and _skater.current_shot_state == SkaterStateMachine.State.SKATING_WITH_PUCK \
			and _skater.get_toe_drag_factor() >= SCRAPE_MIN_DRAG \
			and _skater.carry_hands_velocity.length() >= SCRAPE_MIN_SPEED
	if scraping:
		_aim(_scrape, TOE_U)
	_scrape.emitting = scraping


# A slapshot is struck on the frame a wind-up gives way to the follow-through,
# on every peer: the shot state is replicated.
func _watch_for_strike() -> void:
	var state: int = _skater.current_shot_state
	var winding: bool = state == SkaterStateMachine.State.SLAPPER_CHARGE_WITH_PUCK \
			or state == SkaterStateMachine.State.SLAPPER_CHARGE_WITHOUT_PUCK
	if winding:
		_wound_charge = _skater.shot_charge
	var was_winding: bool = \
			_last_shot_state == SkaterStateMachine.State.SLAPPER_CHARGE_WITH_PUCK \
			or _last_shot_state == SkaterStateMachine.State.SLAPPER_CHARGE_WITHOUT_PUCK
	_last_shot_state = state
	if was_winding and state == SkaterStateMachine.State.FOLLOW_THROUGH:
		_strike_ice(clampf(_wound_charge, 0.0, 1.0))


# Chips off the ice under the blade, thrown the way the blade is swinging.
func _strike_ice(charge: float) -> void:
	if CosmeticFreeze.vfx or _skater.is_ghost:
		return
	var at: Vector3 = _skater.drawn_blade_point(0.5)
	_strike.global_position = Vector3(at.x, IceVFX.ICE_Y, at.z)
	var swing: Vector3 = _skater.blade_world_velocity
	swing.y = 0.0
	if swing.length_squared() < 0.0001:
		swing = -_skater.global_transform.basis.z
	var world_dir: Vector3 = (swing.normalized() + Vector3(0.0, 0.45, 0.0)).normalized()
	_strike.direction = _strike.global_transform.basis.inverse() * world_dir
	_strike.amount = int(lerpf(STRIKE_AMOUNT_SOFT, STRIKE_AMOUNT_HARD, charge))
	var speed: float = lerpf(STRIKE_SPEED_SOFT, STRIKE_SPEED_HARD, charge)
	_strike.initial_velocity_min = speed * 0.4
	_strike.initial_velocity_max = speed
	_strike.restart()


# At the drawn blade's sole, thrown up and along the puck's motion off the body.
func _aim(e: CPUParticles3D, u: float) -> void:
	var at: Vector3 = _skater.drawn_blade_point(u)
	e.global_position = Vector3(at.x, IceVFX.ICE_Y, at.z)
	var along: Vector3 = _skater.carry_hands_velocity
	var world_dir: Vector3 = Vector3.UP
	if along.length_squared() > 0.0001:
		world_dir = (along.normalized() + Vector3(0.0, 0.8, 0.0)).normalized()
	e.direction = e.global_transform.basis.inverse() * world_dir


func _make_emitter(one_shot: bool) -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.emitting = false
	e.one_shot = one_shot
	e.amount = 14 if one_shot else 10
	e.lifetime = 0.3
	e.explosiveness = 0.9 if one_shot else 0.0
	e.randomness = 0.4
	e.local_coords = false
	e.spread = 40.0
	e.initial_velocity_min = 0.4
	e.initial_velocity_max = 1.2
	e.gravity = Vector3(0.0, -20.0, 0.0)
	e.scale_amount_min = 0.012
	e.scale_amount_max = 0.03
	e.mesh = IceVFX.blob(IceVFX.snow(0.8))
	return e
