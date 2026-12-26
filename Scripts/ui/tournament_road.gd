class_name TournamentRoad
extends HBoxContainer

# The way to the cup: a plate for each round, then the champions' in the colors
# of the club setting out.

const _HEIGHT_PX: float = 92.0
const _GAP_PX: int = 8
const _SLEEVE_PX: float = 260.0
const _STRIPE_PX: float = 5.0
const _PAD_PX: int = 18

var _cup: ClubBanner = null
var _cup_caption: Label = null
var _cup_club: Label = null


func _init() -> void:
	add_theme_constant_override(&"separation", _GAP_PX)
	for round_index: int in TournamentRules.ROUND_COUNT:
		if round_index > 0:
			add_child(_step())
		add_child(_round_plate(round_index))
	add_child(_step())
	_cup = SleeveBanner.new(SleeveStripes.new(_SLEEVE_PX), _STRIPE_PX)
	_cup.custom_minimum_size.y = _HEIGHT_PX
	_cup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cup.size_flags_stretch_ratio = 1.5
	var words: VBoxContainer = LobbyRosterRow.column()
	words.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	words.offset_left = _PAD_PX
	_cup.add_child(words)
	_cup_caption = _caption(TournamentCopy.t(&"TOURNAMENT_CHAMPIONS"))
	words.add_child(_cup_caption)
	_cup_club = _name("")
	words.add_child(_cup_club)
	add_child(_cup)


func set_club(club: int) -> void:
	_cup.set_club(club)
	_cup_club.text = TournamentCopy.club_name(club)
	for label: Label in [_cup_caption, _cup_club]:
		label.add_theme_color_override(&"font_color", _cup.ink())


func _round_plate(round_index: int) -> PanelContainer:
	var plate := PanelContainer.new()
	plate.custom_minimum_size.y = _HEIGHT_PX
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = MenuStyle.broadcast_panel(_PAD_PX, 8)
	style.bg_color = MenuStyle.SURFACE_ELEV
	style.set_corner_radius_all(0)
	plate.add_theme_stylebox_override(&"panel", style)
	var words: VBoxContainer = LobbyRosterRow.column()
	plate.add_child(words)
	words.add_child(_caption(TournamentCopy.t(&"TOURNAMENT_SETUP_GAME") % (round_index + 1)))
	words.add_child(_name(TournamentCopy.round_name(round_index)))
	return plate


func _caption(text: String) -> Label:
	var label: Label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
	label.text = text
	label.uppercase = true
	return label


func _name(text: String) -> Label:
	var label: Label = LobbyRosterRow.label(28, MenuStyle.BROADCAST_CREAM,
			MenuStyle.display_font_spaced())
	label.text = text
	label.uppercase = true
	return label


func _step() -> Label:
	var label: Label = LobbyRosterRow.label(30, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	label.text = "›"
	return label
