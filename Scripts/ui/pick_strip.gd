class_name PickStrip
extends HBoxContainer

# A few choices side by side, the one that holds filled in.

signal picked(index: int)

const _HEIGHT_PX: float = 38.0
const _GAP_PX: int = 2
const _FONT_PX: int = 16

var _segments: Array[Button] = []


func _init(titles: Array[String], width_px: float) -> void:
	add_theme_constant_override(&"separation", _GAP_PX)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var gaps: float = _GAP_PX * (titles.size() - 1)
	for title: String in titles:
		var btn := Button.new()
		btn.text = title
		btn.custom_minimum_size = Vector2((width_px - gaps) / titles.size(), _HEIGHT_PX)
		btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
		btn.add_theme_font_size_override(&"font_size", _FONT_PX)
		MenuStyle.apply_focus_ring(btn)
		SoundManager.wire_button(btn)
		btn.pressed.connect(_on_pressed.bind(_segments.size()))
		_segments.append(btn)
		add_child(btn)


func select(index: int) -> void:
	for i: int in _segments.size():
		dress(_segments[i], i == index)


func segment(index: int) -> Button:
	return _segments[index]


func _on_pressed(index: int) -> void:
	select(index)
	picked.emit(index)


# `held`: it is the one picked.
static func dress(btn: Button, held: bool) -> void:
	var rest := StyleBoxFlat.new()
	rest.bg_color = MenuStyle.TEAL if held else MenuStyle.SURFACE_INPUT
	var hover := StyleBoxFlat.new()
	hover.bg_color = MenuStyle.TEAL if held else MenuStyle.BTN_HOVER
	for state: StringName in [&"normal", &"pressed", &"disabled"]:
		btn.add_theme_stylebox_override(state, rest)
	btn.add_theme_stylebox_override(&"hover", hover)
	var ink: Color = MenuStyle.ON_TEAL if held else MenuStyle.TEXT_DIM
	for state: StringName in [&"font_color", &"font_pressed_color", &"font_focus_color",
			&"font_disabled_color"]:
		btn.add_theme_color_override(state, ink)
	btn.add_theme_color_override(&"font_hover_color",
			MenuStyle.ON_TEAL if held else MenuStyle.TEXT_BODY)
