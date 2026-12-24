class_name ClubGrid
extends GridContainer

# Every club as a button, its crest and name, with the chosen one outlined.

signal picked(club: int)

const _COLUMNS: int = 4
const _BUTTON_SIZE: Vector2 = Vector2(150.0, 44.0)
const _CREST_PX: float = 30.0

var _buttons: Dictionary[int, Button] = {}
var _styles: Dictionary[int, StyleBoxFlat] = {}


func _init() -> void:
	columns = _COLUMNS
	add_theme_constant_override(&"h_separation", 8)
	add_theme_constant_override(&"v_separation", 8)
	for club: int in TeamColorRegistry.get_all_slots():
		add_child(_build_button(club))


func select(chosen: int) -> void:
	for club: int in _styles:
		_styles[club].border_color = MenuStyle.TEAL if club == chosen else MenuStyle.SURFACE_ELEV


func button(club: int) -> Button:
	return _buttons.get(club)


func _build_button(club: int) -> Button:
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.SURFACE_ELEV
	style.set_corner_radius_all(4)
	style.set_border_width_all(2)
	style.set_content_margin_all(6)

	var btn := Button.new()
	btn.custom_minimum_size = _BUTTON_SIZE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.add_theme_stylebox_override(&"normal", style)
	btn.add_theme_stylebox_override(&"hover", style)
	btn.add_theme_stylebox_override(&"pressed", style)
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	btn.pressed.connect(func() -> void: picked.emit(club))

	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(row)
	var crest := ClubCrest.new(_CREST_PX, club)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crest)
	var name_label := Label.new()
	name_label.text = TournamentCopy.club_name(club)
	name_label.add_theme_font_size_override(&"font_size", 15)
	name_label.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	name_label.add_theme_color_override(&"font_color", MenuStyle.TEXT_BODY)
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(name_label)

	_buttons[club] = btn
	_styles[club] = style
	return btn
