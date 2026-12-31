class_name TournamentSetupPopup
extends Control
## Where a tournament is set up: the player picks a club and the match settings
## every game of it will use, on a full screen in that club's colors. Start hands
## back a draft TournamentState holding those; drawing the bracket is the
## caller's, and so is leaving this screen, which stays up behind any question.

signal start_pressed(draft: TournamentState)

const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)
const _GAP_PX: int = 16
const _PANEL_PAD_PX: int = 18
const _SETTINGS_PX: float = 640.0
const _CLUB_TILE := Vector2(274.0, 184.0)

var _draft: TournamentState = null
var _banner: PlayerBanner = null
var _clubs: ClubGrid = null
var _road: TournamentRoad = null
var _settings: LobbySettingsPanel = null
var _info: OptionsInfoPanel = null
var _settings_box: VBoxContainer = null
var _start_btn: Button = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build()
	visible = false


# Opens on the player's favorite club and the settings a new lobby would have.
func open() -> void:
	_draft = TournamentState.new()
	_draft.player_club = _favorite_club()
	_draft.team_size = PlayerPrefs.preferred_team_size
	_draft.bot_difficulty = PlayerPrefs.bot_difficulty
	_draft.goalie_difficulty = PlayerPrefs.goalie_difficulty
	_rebuild_settings()
	_wear_club()
	visible = true
	ControllerNav.grab_focus(_clubs.button(_draft.player_club))


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		visible = false
		get_viewport().set_input_as_handled()


func _favorite_club() -> int:
	var clubs: Array[int] = TeamColorRegistry.get_all_slots()
	if clubs.has(PlayerPrefs.preferred_color_slot):
		return PlayerPrefs.preferred_color_slot
	return TeamColorRegistry.DEFAULT_HOME_SLOT


func _build() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = MenuStyle.controller_focus_theme()
	theme.default_font = MenuStyle.UI_FONT
	var surface := ColorRect.new()
	surface.color = _SURFACE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(surface)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override(&"separation", 0)
	add_child(column)
	_banner = PlayerBanner.new()
	_banner.close_pressed.connect(hide)
	column.add_child(_banner)

	var page := MarginContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override(&"margin_left", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_right", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_top", _GAP_PX)
	page.add_theme_constant_override(&"margin_bottom", _GAP_PX)
	column.add_child(page)
	var body := HBoxContainer.new()
	body.add_theme_constant_override(&"separation", _GAP_PX)
	page.add_child(body)
	body.add_child(_build_club_side())
	body.add_child(_build_settings_side())
	column.add_child(_build_footer())


func _build_club_side() -> Control:
	var side: VBoxContainer = _side()
	side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var clubs: VBoxContainer = _section(side, &"TOURNAMENT_SETUP_CLUB")
	_clubs = ClubGrid.new(_CLUB_TILE)
	_clubs.picked.connect(_on_club_picked)
	clubs.add_child(_clubs)
	var way: VBoxContainer = _section(side, _way_key())
	(way.get_parent() as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_way(way)
	return side


func _title() -> String:
	return tr(&"TOURNAMENT_NEW")


func _start_text() -> String:
	return tr(&"TOURNAMENT_SETUP_START")


func _way_key() -> StringName:
	return &"TOURNAMENT_SETUP_ROAD"


# What there is to win and what it takes, under the clubs.
func _build_way(way: VBoxContainer) -> void:
	_road = TournamentRoad.new()
	way.add_child(_road)
	way.add_child(_way_note(tr(&"TOURNAMENT_SETUP_NOTE")))


func _way_note(text: String) -> Label:
	var note: Label = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	note.text = text
	return note


func _build_settings_side() -> Control:
	var side: VBoxContainer = _side()
	side.custom_minimum_size.x = _SETTINGS_PX
	_settings_box = _section(side, &"TOURNAMENT_SETUP_SETTINGS")
	_info = OptionsInfoPanel.new()
	_info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	side.add_child(_info)
	return side


func _build_footer() -> Control:
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override(&"panel",
			MenuStyle.broadcast_panel(PlayerBanner.SIDE_PX, 12))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override(&"separation", 12)
	strip.add_child(row)
	var cancel: Button = MenuStyle.popup_button(tr(&"EDITOR_CANCEL"))
	cancel.custom_minimum_size.x = 160.0
	cancel.pressed.connect(hide)
	row.add_child(cancel)
	_start_btn = MenuStyle.popup_button(_start_text())
	MenuStyle.apply_primary_cta(_start_btn)
	_start_btn.custom_minimum_size.x = 300.0
	_start_btn.pressed.connect(func() -> void: start_pressed.emit(_draft))
	row.add_child(_start_btn)
	return strip


func _side() -> VBoxContainer:
	var side := VBoxContainer.new()
	side.add_theme_constant_override(&"separation", _GAP_PX)
	return side


# A titled panel added to `side`; what it returns takes the contents.
func _section(side: VBoxContainer, title_key: StringName) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(_PANEL_PAD_PX, 14))
	side.add_child(panel)
	var contents := VBoxContainer.new()
	contents.add_theme_constant_override(&"separation", 10)
	panel.add_child(contents)
	var heading: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM,
			MenuStyle.display_font_spaced())
	heading.text = tr(title_key)
	contents.add_child(heading)
	return contents


# Rebuilt per open so its controls start from this draft.
func _rebuild_settings() -> void:
	if _settings != null:
		_settings.queue_free()
	_settings = LobbySettingsPanel.new(_draft.num_periods, _draft.period_duration, true,
			_draft.rule_set, true, _draft.team_size, _draft.bot_difficulty,
			_draft.goalie_difficulty, _draft.fighting, true)
	_settings.settings_changed.connect(_on_settings_changed)
	_settings.reached.connect(_info.show_row)
	_settings_box.add_child(_settings)
	_info.show_row(_settings.rows()[0])


func _on_club_picked(club: int) -> void:
	_draft.player_club = club
	_wear_club()


# The whole screen is in the colors of the club that would play.
func _wear_club() -> void:
	var club: int = _draft.player_club
	_clubs.select(club)
	_banner.show_title(club, _title())
	if _road != null:
		_road.set_club(club)
	_settings.set_mark(_banner.stripe_on(MenuStyle.SURFACE_ELEV))


func _on_settings_changed(num_periods: int, period_duration: float, _ot_enabled: bool,
		rule_set: int, team_size: int, bot_difficulty: int, goalie_difficulty: int,
		fighting: bool, _drop_in: bool) -> void:
	_draft.num_periods = num_periods
	_draft.period_duration = period_duration
	_draft.rule_set = rule_set
	_draft.team_size = team_size
	_draft.bot_difficulty = bot_difficulty
	_draft.goalie_difficulty = goalie_difficulty
	_draft.fighting = fighting
