class_name LobbyRosterColumn
extends VBoxContainer

# One team down one edge of the lobby: its club across the top in its own color,
# then a row a seat, then the way to its options. The club is a button while the local player has a say in it.

signal club_pressed
signal seat_pressed(slot: int)
signal seat_acted(slot: int)
signal seat_pointed(slot: int, pointed: bool)
signal options_pressed

const _WIDTH: float = 420.0
const _HEADER_PX: float = 96.0
const _CREST_PX: float = 78.0
const _OPTIONS_PX: float = 40.0
const _PING_REFRESH_S: float = 2.0
# Top to bottom: the forwards as they line up, then the defense.
const _ROW_SLOTS: Array[int] = [1, 0, 2, 3, 4]

var _team_id: int = 0
var _club_btn: Button = null
var _club_style: StyleBoxFlat = null
var _crest: ClubCrest = null
var _side: Label = null
var _club_name: Label = null
var _offer: Label = null
var _stripe := Color.TRANSPARENT
var _open_seat: LobbyRosterRow = null
var _rows: Dictionary[int, LobbyRosterRow] = {}
var _options_btn: Button = null


func _init(team_id: int) -> void:
	_team_id = team_id
	custom_minimum_size.x = _WIDTH
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 5)
	add_child(_build_club())
	for slot: int in _ROW_SLOTS:
		var row := LobbyRosterRow.new(_is_mirrored())
		row.pressed.connect(func() -> void: seat_pressed.emit(slot))
		row.acted.connect(func() -> void: seat_acted.emit(slot))
		row.pointed_changed.connect(func(on: bool) -> void: seat_pointed.emit(slot, on))
		_rows[slot] = row
		add_child(row)
	add_child(_build_options())


func _ready() -> void:
	_side.text = tr(&"TEAM_HOME") if _team_id == 0 else tr(&"TEAM_AWAY")
	var timer := Timer.new()
	timer.wait_time = _PING_REFRESH_S
	timer.autostart = true
	timer.timeout.connect(func() -> void:
		for row: LobbyRosterRow in _rows.values():
			row.refresh_ping())
	add_child(timer)


# `offer` invites the local player to change the club; empty, the club is a sign.
func show_club(club: int, club_name: String, offer: String) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, _team_id)
	_stripe = TeamColorRegistry.get_score_stripe_pair(club, club)["home"]
	_club_style.bg_color = colors.base
	_club_style.border_color = colors.stripe
	_crest.set_club(club)
	_club_name.text = club_name
	_offer.text = offer
	_offer.visible = not offer.is_empty()
	_club_btn.disabled = offer.is_empty()
	_club_btn.focus_mode = Control.FOCUS_NONE if offer.is_empty() else Control.FOCUS_ALL
	_club_btn.mouse_default_cursor_shape = Control.CURSOR_ARROW if offer.is_empty() \
			else Control.CURSOR_POINTING_HAND
	for label: Label in [_side, _club_name, _offer]:
		label.add_theme_color_override(&"font_color", colors.text)


# `seats` by slot; a row with none is not fielded.
func show_seats(seats: Dictionary[int, LobbySeat], team_size: int) -> void:
	var is_5v5: bool = team_size > PlayerRules.FIRST_DEFENSE_SLOT
	_open_seat = null
	for slot: int in _rows:
		_rows[slot].visible = seats.has(slot)
		if seats.has(slot):
			if _open_seat == null and seats[slot].can_take:
				_open_seat = _rows[slot]
			_rows[slot].show_seat(seats[slot], tr(PositionLabels.badge_key(slot, is_5v5)), _stripe)


# `changed`: the side is not playing its club's own way.
func show_options(changed: bool) -> void:
	_options_btn.text = tr(&"TEAM_OPTIONS_CHANGED") if changed else tr(&"TEAM_OPTIONS")


# The first row the local player can move to, null with none.
func open_seat() -> Control:
	return _open_seat


func _is_mirrored() -> bool:
	return _team_id == 1


func _build_options() -> Button:
	_options_btn = MenuStyle.popup_button("")
	_options_btn.custom_minimum_size.y = _OPTIONS_PX
	var plate := StyleBoxFlat.new()
	plate.bg_color = MenuStyle.BROADCAST_BG
	plate.border_color = MenuStyle.TEXT_SEP
	plate.set_border_width_all(1)
	plate.set_corner_radius_all(4)
	_options_btn.add_theme_stylebox_override(&"normal", plate)
	_options_btn.pressed.connect(options_pressed.emit)
	return _options_btn


func _build_club() -> Button:
	_club_style = StyleBoxFlat.new()
	_club_style.set_corner_radius_all(4)
	_club_style.border_width_bottom = 4
	_club_btn = Button.new()
	_club_btn.custom_minimum_size.y = _HEADER_PX
	for state: StringName in [&"normal", &"hover", &"pressed", &"disabled"]:
		_club_btn.add_theme_stylebox_override(state, _club_style)
	MenuStyle.apply_focus_ring(_club_btn)
	SoundManager.wire_button(_club_btn)
	_club_btn.pressed.connect(club_pressed.emit)

	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT, Control.PRESET_MODE_MINSIZE, 10)
	row.add_theme_constant_override(&"separation", 14)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.layout_direction = Control.LAYOUT_DIRECTION_RTL if _is_mirrored() \
			else Control.LAYOUT_DIRECTION_LTR
	_club_btn.add_child(row)
	_crest = ClubCrest.new(_CREST_PX)
	_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(_crest)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lettering)
	_side = LobbyRosterRow.label(12, MenuStyle.TEXT_BODY, MenuStyle.name_font_spaced())
	lettering.add_child(_side)
	_club_name = LobbyRosterRow.label(32, MenuStyle.TEXT_BODY, MenuStyle.display_font_spaced())
	_club_name.uppercase = true
	lettering.add_child(_club_name)
	_offer = LobbyRosterRow.label(12, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	lettering.add_child(_offer)
	return _club_btn
