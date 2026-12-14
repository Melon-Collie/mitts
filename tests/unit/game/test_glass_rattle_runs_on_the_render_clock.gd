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
