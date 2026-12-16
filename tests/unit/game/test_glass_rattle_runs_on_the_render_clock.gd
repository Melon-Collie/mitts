extends GutTest

# The glass's rattle after a body meets the boards is stepped on RenderClock, so
# a paused replay holds it mid-rattle, and a seek stills it.

var _vfx: BoardCheckVFX = null
var _glass: ShaderMaterial = null


func before_each() -> void:
	_glass = ShaderMaterial.new()
	_glass.shader = load("res://Shaders/rink_glass.gdshader") as Shader
	_vfx = BoardCheckVFX.new()
	add_child_autofree(_vfx)
	_vfx.setup(_glass)


func after_each() -> void:
	RenderClock.rate = 1.0


func _shown() -> float:
	return _glass.get_shader_parameter(&"rattle_t")


func test_a_held_clock_holds_the_rattle_where_it_is() -> void:
	_vfx.fire(Vector3(13.0, 1.35, 0.0), 1.0)
	_vfx._process(0.2)
	var mid: float = _shown()
	assert_between(mid, 0.05, 0.95, "the control: caught mid-rattle")
	RenderClock.rate = 0.0
	_vfx._process(0.2)
	assert_eq(_shown(), mid, "held")
	RenderClock.rate = 1.0
	_vfx._process(0.2)
	assert_gt(_shown(), mid, "released, it carries on")


func test_it_runs_out_and_stops() -> void:
	_vfx.fire(Vector3(13.0, 1.35, 0.0), 1.0)
	_vfx._process(BoardCheckVFX.RATTLE_TIME_HARD + 0.1)
	assert_eq(_shown(), 1.0)
	assert_false(_vfx.is_processing(), "nothing left to step")


func test_a_seek_stills_the_glass() -> void:
	_vfx.fire(Vector3(13.0, 1.35, 0.0), 1.0)
	_vfx._process(0.2)
	_vfx.stop_rattle()
	assert_eq(_shown(), 1.0)
	assert_false(_vfx.is_processing())


# ── A puck into the glass ─────────────────────────────────────────────────────

func _puck_shown() -> float:
	return _glass.get_shader_parameter(&"puck_rattle_t")


func test_a_puck_driven_into_the_glass_rings_its_pane() -> void:
	_vfx.puck_struck_glass(Vector3(13.0, 1.6, 0.0), 12, BoardCheckVFX.PUCK_RATTLE_FULL_M_S)
	assert_eq(_puck_shown(), 0.0)
	assert_eq(_glass.get_shader_parameter(&"puck_rattle_pane"), 12.5, "the middle of pane 12")
	_vfx._process(BoardCheckVFX.PUCK_RATTLE_TIME_HARD + 0.1)
	assert_eq(_puck_shown(), 1.0)
	assert_false(_vfx.is_processing())


func test_a_soft_touch_rings_nothing() -> void:
	_vfx.puck_struck_glass(Vector3(13.0, 1.6, 0.0), 12, BoardCheckVFX.PUCK_RATTLE_MIN_M_S - 0.5)
	assert_false(_vfx.is_processing())


func test_a_harder_puck_rings_harder_and_longer() -> void:
	var soft: float = BoardCheckVFX.puck_rattle_intensity(BoardCheckVFX.PUCK_RATTLE_MIN_M_S + 1.0)
	var hard: float = BoardCheckVFX.puck_rattle_intensity(BoardCheckVFX.PUCK_RATTLE_FULL_M_S - 1.0)
	assert_gt(hard, soft)
	assert_eq(BoardCheckVFX.puck_rattle_intensity(BoardCheckVFX.PUCK_RATTLE_FULL_M_S * 2.0), 1.0)


func test_a_puck_does_not_cut_a_checks_rattle_short() -> void:
	_vfx.fire(Vector3(13.0, 1.35, 0.0), 1.0)
	_vfx._process(0.2)
	var mid: float = _shown()
	_vfx.puck_struck_glass(Vector3(13.0, 1.6, 0.5), 12, BoardCheckVFX.PUCK_RATTLE_FULL_M_S)
	assert_eq(_shown(), mid, "the check's rattle carries on from where it was")
	_vfx._process(BoardCheckVFX.PUCK_RATTLE_TIME_HARD + 0.05)
	assert_eq(_puck_shown(), 1.0)
	assert_true(_vfx.is_processing(), "the check's is still running")
