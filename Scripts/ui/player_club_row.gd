class_name PlayerClubRow
extends RefCounted

# The player screen's club pick: the club worn now, crest and name in its own
# colors, opening the club picker.

const _CREST_PX: float = 34.0

var _btn: Button = null
var _style: StyleBoxFlat = null
var _crest: ClubCrest = null
var _name: Label = null
var _picker: ClubPickerPopup = null
var _club: int = -1


# `screen` is what the picker opens over; `on_pick` takes a club.
func _init(parent: Container, screen: Control, on_pick: Callable) -> void:
	_picker = ClubPickerPopup.new()
	_picker.layer = 21  # over the side menu this screen belongs to
	_picker.picked.connect(on_pick)
	screen.add_child(_picker)

	_style = StyleBoxFlat.new()
	_style.set_corner_radius_all(4)
	_style.border_width_left = 8
	_btn = Button.new()
	_btn.custom_minimum_size = Vector2(PlayerRowKit.FIELD_W, PlayerRowKit.CONTROL_H)
	_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for state: StringName in [&"normal", &"hover", &"pressed"]:
		_btn.add_theme_stylebox_override(state, _style)
	MenuStyle.apply_focus_ring(_btn)
	SoundManager.wire_button(_btn)
	_btn.pressed.connect(func() -> void:
		_picker.open(TrophyCopy.t(&"PLAYER_TEAM_LABEL"), "", _club, screen))
	parent.add_child(_btn)

	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 12)
	line.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 20.0
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_btn.add_child(line)
	_crest = ClubCrest.new(_CREST_PX)
	_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_crest)
	_name = LobbyRosterRow.label(24, Color.WHITE, MenuStyle.display_font_spaced())
	line.add_child(_name)


func select(club: int) -> void:
	if club == _club:
		return
	_club = club
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_style.bg_color = colors["base"]
	_style.border_color = colors["stripe"]
	_crest.set_club(club)
	_name.text = TournamentCopy.club_name(club).to_upper()
	_name.add_theme_color_override(&"font_color", colors["text"])


func button() -> Button:
	return _btn


func picker() -> ClubPickerPopup:
	return _picker
