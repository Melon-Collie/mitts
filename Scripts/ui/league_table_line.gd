class_name LeagueTableLine
extends Control

# One line of a league's table, a club's or a player's: place, crest, name and
# numbers. A lit line is on its club's own colors; a line that is out of it is dim.

const HEIGHT_PX: float = 50.0

const _LEFT_PX: float = 18.0
const _RIGHT_PX: float = 14.0
const _GAP_PX: int = 10
const _PLACE_PX: float = 34.0
const _CREST_PX: float = 36.0
const _NOTE_PX: float = 60.0
const _HEADING_PX: float = 34.0
const _OUT_STRENGTH: float = 0.55

var _fill: ColorRect = null
var _crest: ClubCrest = null
var _place: Label = null
var _name: Label = null
var _note: Label = null
var _numbers: Array[Label] = []
var _ring: Panel = null


func _init(columns: int, number_px: float) -> void:
	custom_minimum_size.y = HEIGHT_PX
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill = ColorRect.new()
	_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fill)
	var row: HBoxContainer = _row()
	add_child(row)
	_place = LobbyRosterRow.label(20, Color.WHITE, MenuStyle.NAME_FONT)
	_place.custom_minimum_size.x = _PLACE_PX
	row.add_child(_place)
	_crest = ClubCrest.new(_CREST_PX)
	_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_crest)
	_name = LobbyRosterRow.label(25, Color.WHITE, MenuStyle.display_font_spaced())
	_name.uppercase = true
	_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_name)
	_note = LobbyRosterRow.label(18, Color.WHITE, MenuStyle.NAME_FONT)
	_note.custom_minimum_size.x = _NOTE_PX
	row.add_child(_note)
	for _i: int in columns:
		var number: Label = _number(25, number_px)
		_numbers.append(number)
		row.add_child(number)


# `held` is the column the table is ordered by, -1 for none worth picking out.
func show_line(place: int, club: int, title: String, note: String, numbers: Array[String],
		lit: bool, out: bool = false, held: int = -1) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_fill.color = colors["base"] if lit else MenuStyle.SURFACE_ELEV
	var ink: Color = MenuStyle.TEXT_DIM if out else MenuStyle.TEXT_BODY
	if lit:
		ink = colors["text"]
	for label: Label in [_place, _name, _note]:
		label.add_theme_color_override(&"font_color", ink)
	for i: int in _numbers.size():
		_numbers[i].text = numbers[i]
		_numbers[i].add_theme_color_override(&"font_color",
				ink if lit or held in [-1, i] else MenuStyle.TEXT_DIM)
	_crest.set_club(club)
	_crest.ground = _fill.color
	_crest.strength = _OUT_STRENGTH if out and not lit else 1.0
	_place.text = str(place + 1)
	_name.text = title
	_note.text = note
	_note.visible = not note.is_empty()


# Lets a pad walk the lines, which is how it scrolls a table longer than its page.
func make_reachable() -> void:
	focus_mode = Control.FOCUS_ALL
	_ring = Panel.new()
	_ring.add_theme_stylebox_override(&"panel", MenuStyle.focus_ring_box())
	_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ring.visible = false
	add_child(_ring)
	focus_entered.connect(_ring.show)
	focus_exited.connect(_ring.hide)


# The columns' names, over the numbers they head. With `pick`, each is a button
# that calls it with its index, and `held` is the one filled in.
static func heading(titles: Array[String], number_px: float, pick := Callable(),
		held: int = -1) -> Control:
	var strip := Control.new()
	strip.custom_minimum_size.y = _HEADING_PX
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row: HBoxContainer = _row()
	strip.add_child(row)
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(space)
	for i: int in titles.size():
		if pick.is_valid():
			var button := Button.new()
			button.text = titles[i]
			button.custom_minimum_size.x = number_px
			button.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
			button.add_theme_font_size_override(&"font_size", 16)
			MenuStyle.apply_focus_ring(button)
			SoundManager.wire_button(button)
			PickStrip.dress(button, i == held)
			button.pressed.connect(pick.bind(i))
			row.add_child(button)
			continue
		var label: Label = _number(16, number_px)
		label.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
		label.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
		label.text = titles[i]
		row.add_child(label)
	return strip


static func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", _GAP_PX)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = _LEFT_PX
	row.offset_right = -_RIGHT_PX
	return row


static func _number(font_px: int, width_px: float) -> Label:
	var label: Label = LobbyRosterRow.label(font_px, Color.WHITE, MenuStyle.DISPLAY_FONT)
	label.custom_minimum_size.x = width_px
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
