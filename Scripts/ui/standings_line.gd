class_name StandingsLine
extends Control

# One club's line in a season's table: place, crest, name and numbers. The
# player's club is on its own colors; a club out of the playoff places is dim.

const HEIGHT_PX: float = 52.0
# The numbers' columns, in the order NUMBER_KEYS names them.
const NUMBER_KEYS: Array[StringName] = [
	&"SEASON_COL_GAMES", &"SEASON_COL_WINS", &"SEASON_COL_LOSSES", &"SEASON_COL_OT_LOSSES",
	&"SEASON_COL_DIFFERENCE", &"SEASON_COL_POINTS",
]

const _LEFT_PX: float = 18.0
const _RIGHT_PX: float = 14.0
const _PLACE_PX: float = 34.0
const _CREST_PX: float = 38.0
const _NUMBER_PX: float = 78.0
const _OUT_STRENGTH: float = 0.55

var _fill: ColorRect = null
var _crest: ClubCrest = null
var _place: Label = null
var _name: Label = null
var _numbers: Array[Label] = []


func _init() -> void:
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
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_name)
	for _key: StringName in NUMBER_KEYS:
		var number: Label = _number(26, Color.WHITE, MenuStyle.DISPLAY_FONT)
		_numbers.append(number)
		row.add_child(number)


func show_record(line: SeasonRecord, place: int, is_player: bool) -> void:
	var through: bool = place < TournamentState.CLUB_COUNT
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(line.club, 0)
	_fill.color = colors["base"] if is_player else MenuStyle.SURFACE_ELEV
	var ink: Color = MenuStyle.TEXT_BODY if through else MenuStyle.TEXT_DIM
	if is_player:
		ink = colors["text"]
	for label: Label in [_place, _name] + _numbers:
		label.add_theme_color_override(&"font_color", ink)
	_crest.set_club(line.club)
	_crest.ground = _fill.color
	_crest.strength = 1.0 if through or is_player else _OUT_STRENGTH
	_place.text = str(place + 1)
	_name.text = TournamentCopy.club_name(line.club)
	var difference: int = line.goal_difference()
	var shown: Array[String] = [str(line.games()), str(line.wins), str(line.losses),
			str(line.overtime_losses), "%+d" % difference if difference != 0 else "0",
			str(line.points())]
	for i: int in _numbers.size():
		_numbers[i].text = shown[i]


# The columns' names, over the numbers they head.
static func heading() -> Control:
	var strip := Control.new()
	strip.custom_minimum_size.y = 30.0
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row: HBoxContainer = _row()
	strip.add_child(row)
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(space)
	for key: StringName in NUMBER_KEYS:
		var label: Label = _number(16, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
		label.text = TournamentCopy.t(key)
		row.add_child(label)
	return strip


static func _row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = _LEFT_PX
	row.offset_right = -_RIGHT_PX
	return row


static func _number(font_px: int, color: Color, font: Font) -> Label:
	var label: Label = LobbyRosterRow.label(font_px, color, font)
	label.custom_minimum_size.x = _NUMBER_PX
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
