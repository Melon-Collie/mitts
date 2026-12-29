class_name OnOffSwitch
extends Button

# A toggle that says which way it is: OFF and ON side by side, the one that holds
# filled in.

const _SEGMENT := Vector2(66.0, 36.0)
const _FONT_PX: int = 16
const _OFF_FILL := Color(0.24, 0.29, 0.37)


func _init(on: bool) -> void:
	toggle_mode = true
	custom_minimum_size = Vector2(_SEGMENT.x * 2.0, _SEGMENT.y)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		add_theme_stylebox_override(state, StyleBoxEmpty.new())
	MenuStyle.apply_focus_ring(self)
	set_pressed_no_signal(on)
	SoundManager.wire_button(self)


func _draw() -> void:
	_draw_segment(0.0, tr(&"OPTIONS_OFF"), not button_pressed, _OFF_FILL, MenuStyle.TEXT_BODY)
	_draw_segment(_SEGMENT.x, tr(&"OPTIONS_ON"), button_pressed, MenuStyle.TEAL, MenuStyle.ON_TEAL)


func _draw_segment(x: float, lettering: String, held: bool, fill: Color, ink: Color) -> void:
	draw_rect(Rect2(Vector2(x, 0.0), _SEGMENT), fill if held else MenuStyle.SURFACE_INPUT)
	var font: Font = MenuStyle.name_font_spaced()
	var baseline: float = (_SEGMENT.y + font.get_ascent(_FONT_PX) - font.get_descent(_FONT_PX)) * 0.5
	draw_string(font, Vector2(x, baseline), lettering.to_upper(), HORIZONTAL_ALIGNMENT_CENTER,
			_SEGMENT.x, _FONT_PX, ink if held else MenuStyle.TEXT_MUTED)
