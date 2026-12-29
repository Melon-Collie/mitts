class_name BoardCheckVFX
extends Node3D

# What the boards do when a body is driven into them (GameManager.boards_checked):
# the glass rattles where he hit it (rink_glass.gdshader's rattle), and snow
# kicks up off the foot of the boards below. One emitter and one rattle at a
# time: a second check restarts both where it landed.
#
# A puck driven into the glass rattles the one pane it struck, on a rattle of
# its own, so it never cuts a check's short.

# How long the glass rattles, at full and at the softest heard check.
const RATTLE_TIME_HARD: float = 0.9
const RATTLE_TIME_SOFT: float = 0.5
const RATTLE_STRENGTH_SOFT: float = 0.35

# The puck's speed square into the glass (m/s) that first shakes a pane, and
# that shakes it all it will. A rim along the glass has next to none.
const PUCK_RATTLE_MIN_M_S: float = 9.0
const PUCK_RATTLE_FULL_M_S: float = 30.0
const PUCK_RATTLE_TIME_SOFT: float = 0.25
const PUCK_RATTLE_TIME_HARD: float = 0.55
const PUCK_RATTLE_STRENGTH_SOFT: float = 0.3

const PUFF_AMOUNT_SOFT: int = 28
const PUFF_AMOUNT_HARD: int = 70
const PUFF_SPEED_SOFT: float = 2.0
const PUFF_SPEED_HARD: float = 5.5
# Snow is thrown off the kickplate, into the rink and up.
const PUFF_LIFT: float = 0.7

var _glass: ShaderMaterial = null
var _puff: CPUParticles3D = null
# The rattle under way: how far through it is (0..1, done at 1) and how long it
# lasts. Stepped on RenderClock, so a held replay frame holds the glass too.
var _rattle_t: float = 1.0
var _rattle_span: float = RATTLE_TIME_HARD
var _puck_rattle_t: float = 1.0
var _puck_rattle_span: float = PUCK_RATTLE_TIME_HARD


func setup(glass: ShaderMaterial) -> void:
	_glass = glass
	_puff = _make_puff()
	add_child(_puff)
	set_process(false)


# `contact` is where he met the glass, in this node's frame (the rink's), and
# `t` how hard, 0..1 (SkaterVFX.check_intensity).
func fire(contact: Vector3, t: float) -> void:
	_rattle(contact, t)
	var out_xz: Vector2 = BoardCheckRules.outward_at(Vector2(contact.x, contact.z))
	var inward := Vector3(-out_xz.x, 0.0, -out_xz.y)
	_puff.position = Vector3(contact.x, IceVFX.ICE_Y + 0.15, contact.z) + inward * 0.25
	_puff.direction = (inward + Vector3.UP * PUFF_LIFT).normalized()
	_puff.amount = int(lerpf(PUFF_AMOUNT_SOFT, PUFF_AMOUNT_HARD, t))
	_puff.initial_velocity_min = lerpf(PUFF_SPEED_SOFT, PUFF_SPEED_HARD, t) * 0.4
	_puff.initial_velocity_max = lerpf(PUFF_SPEED_SOFT, PUFF_SPEED_HARD, t)
	_puff.restart()


# How hard a puck shakes the pane it strikes, 0..1, from its speed square into
# it; under zero is a touch that shakes nothing.
static func puck_rattle_intensity(impact: float) -> float:
	return inverse_lerp(PUCK_RATTLE_MIN_M_S, PUCK_RATTLE_FULL_M_S,
			minf(impact, PUCK_RATTLE_FULL_M_S))


# `contact` is where the puck met the glass, in this node's frame, `pane` the
# pane it met (HockeyRink.glass_pane_at) and `impact` its speed square into it.
func puck_struck_glass(contact: Vector3, pane: int, impact: float) -> void:
	var t: float = puck_rattle_intensity(impact)
	if t < 0.0 or _glass == null:
		return
	_glass.set_shader_parameter(&"puck_rattle_pos", to_global(contact))
	_glass.set_shader_parameter(&"puck_rattle_pane", float(pane) + 0.5)
	_glass.set_shader_parameter(&"puck_rattle_strength", lerpf(PUCK_RATTLE_STRENGTH_SOFT, 1.0, t))
	_puck_rattle_span = lerpf(PUCK_RATTLE_TIME_SOFT, PUCK_RATTLE_TIME_HARD, t)
	_set_puck_rattle(0.0)
	set_process(true)


func _rattle(contact: Vector3, t: float) -> void:
	if _glass == null:
		return
	_glass.set_shader_parameter(&"rattle_pos", to_global(contact))
	_glass.set_shader_parameter(&"rattle_strength", lerpf(RATTLE_STRENGTH_SOFT, 1.0, t))
	_rattle_span = lerpf(RATTLE_TIME_SOFT, RATTLE_TIME_HARD, t)
	_set_rattle(0.0)
	set_process(true)


func _process(delta: float) -> void:
	var step: float = delta * RenderClock.rate
	if _rattle_t < 1.0:
		_set_rattle(minf(_rattle_t + step / _rattle_span, 1.0))
	if _puck_rattle_t < 1.0:
		_set_puck_rattle(minf(_puck_rattle_t + step / _puck_rattle_span, 1.0))
	if _rattle_t >= 1.0 and _puck_rattle_t >= 1.0:
		set_process(false)


# The glass still at once: a replay's seek lands on a moment the rattle is not of.
func stop_rattle() -> void:
	if _glass == null:
		return
	_set_rattle(1.0)
	_set_puck_rattle(1.0)
	set_process(false)


func _set_rattle(v: float) -> void:
	_rattle_t = v
	_glass.set_shader_parameter(&"rattle_t", v)


func _set_puck_rattle(v: float) -> void:
	_puck_rattle_t = v
	_glass.set_shader_parameter(&"puck_rattle_t", v)


func _make_puff() -> CPUParticles3D:
	var e := CPUParticles3D.new()
	e.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	e.name = "BoardCheckPuff"
	e.emitting = false
	e.one_shot = true
	e.lifetime = 0.55
	e.explosiveness = 0.9
	e.randomness = 0.5
	e.local_coords = false
	e.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	e.emission_box_extents = Vector3(0.5, 0.15, 0.5)
	e.spread = 50.0
	e.gravity = Vector3(0.0, -12.0, 0.0)
	e.damping_min = 1.0
	e.damping_max = 3.0
	e.scale_amount_min = 0.06
	e.scale_amount_max = 0.14
	e.mesh = IceVFX.blob(IceVFX.snow(0.85))
	return e
