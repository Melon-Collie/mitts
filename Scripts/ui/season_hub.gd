class_name SeasonHub
extends CanvasLayer
## A season's home, over its lobby: where it stands, the table, the statistics and
## the playoffs in tabs, and along the foot the way into the next game. Everybody
## in the lobby has their own, over the host's season.

# The lobby's one loud button: Start for the host, Ready for a guest.
signal main_pressed
signal leave_pressed

enum Tab { HOME, STANDINGS, STATS, PLAYOFFS }

const _SURFACE := Color(0.024, 0.039, 0.071)
const _TAB_PX: float = 300.0
const _TABLE_PX: float = 1500.0
const _MAIN_PX: float = 320.0

var _season: SeasonState = null
var _root: Control = null
var _banner: PlayerBanner = null
var _tabs: MenuTabs = null
var _pages: Array[Control] = []
var _active: Tab = Tab.HOME
var _home: SeasonHomePage = null
var _standings: StandingsPanel = null
var _stats: SeasonStatsPage = null
var _bracket: BracketPanel = null
var _main_btn: Button = null
var _note: Label = null
var _focus_background: Control = null


func _ready() -> void:
	layer = 20
	_build()
	visible = false


# `background` is the lobby this covers, walled off from the pad while it is up.
func open(season: SeasonState, background: Control = null) -> void:
	_season = season
	_banner.show_title(season.cup.player_club, tr(&"SEASON_TITLE"), SeasonCopy.status_line(season))
	_tabs.set_club(season.cup.player_club)
	_home.show_season(season)
	_standings.show_season(season)
	_stats.show_season(season)
	var drawn: bool = not season.cup.clubs_by_seed.is_empty()
	_tabs.button(Tab.PLAYOFFS).visible = drawn
	if drawn:
		_bracket.show_state(season.cup)
	_focus_background = background
	visible = true
	_activate(Tab.HOME)
	ControllerNav.open_modal(_focus_background, self, _main_btn)


func close() -> void:
	if not visible:
		return
	visible = false
	ControllerNav.close_modal(_focus_background)
	_focus_background = null


# What a question asked over the hub walls the pad off from.
func focus_root() -> Control:
	return _root


# `note` says what the button waits for.
func show_main(text: String, pressable: bool, shown: bool, note: String) -> void:
	_main_btn.text = text.to_upper()
	_main_btn.disabled = not pressable
	_main_btn.modulate.a = 1.0 if pressable else 0.5
	_main_btn.visible = shown
	_note.text = note


func pick_tab(tab: Tab) -> void:
	_activate(tab)
	ControllerNav.grab_focus(_tabs.button(tab))


# Controller: LB / RB cycle tabs, unless a question over the hub has the pad.
func _input(event: InputEvent) -> void:
	if not visible or _root.focus_behavior_recursive == Control.FOCUS_BEHAVIOR_DISABLED:
		return
	var step: int = ControllerNav.bumper_tab_delta(event)
	if step == 0:
		return
	var shown: int = _pages.size() if _tabs.button(Tab.PLAYOFFS).visible else Tab.PLAYOFFS
	pick_tab(posmod(_active + step, shown) as Tab)
	get_viewport().set_input_as_handled()


# Back goes home first, and from there out of the season.
func _unhandled_input(event: InputEvent) -> void:
	if not visible or not event.is_action_pressed(&"ui_cancel"):
		return
	get_viewport().set_input_as_handled()
	if _active == Tab.HOME:
		leave_pressed.emit()
	else:
		_activate(Tab.HOME)
		ControllerNav.grab_focus(_main_btn)


func _activate(tab: Tab) -> void:
	_active = tab
	for i: int in _pages.size():
		_pages[i].visible = i == tab
	_tabs.select(tab)
	if tab == Tab.PLAYOFFS:
		_bracket.play_in()


func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = MenuStyle.controller_focus_theme()
	_root.theme.default_font = MenuStyle.UI_FONT
	add_child(_root)
	var surface := ColorRect.new()
	surface.color = _SURFACE
	surface.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(surface)
	var column := VBoxContainer.new()
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.add_theme_constant_override(&"separation", 0)
	_root.add_child(column)
	_banner = PlayerBanner.new()
	_banner.close_pressed.connect(leave_pressed.emit)
	column.add_child(_banner)
	_tabs = MenuTabs.new([tr(&"SEASON_HOME"), tr(&"SEASON_STANDINGS"), tr(&"SEASON_STATS"),
			tr(&"SEASON_PLAYOFFS")], _TAB_PX)
	_tabs.picked.connect(func(index: int) -> void: _activate(index as Tab))
	column.add_child(_tabs)

	var page := MarginContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	page.add_theme_constant_override(&"margin_left", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_right", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_top", 16)
	page.add_theme_constant_override(&"margin_bottom", 8)
	column.add_child(page)
	_home = SeasonHomePage.new()
	_standings = StandingsPanel.new(_TABLE_PX, StandingsLine.FULL, true)
	_stats = SeasonStatsPage.new()
	_bracket = BracketPanel.new()
	_pages = [_home, _standings, _stats, _bracket]
	for made: Control in _pages:
		page.add_child(made)
	column.add_child(_build_foot())


func _build_foot() -> PanelContainer:
	var foot := PanelContainer.new()
	foot.add_theme_stylebox_override(&"panel",
			MenuStyle.broadcast_panel(PlayerBanner.SIDE_PX, 12))
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 20)
	foot.add_child(row)
	_note = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_note)
	var lineup: Button = MenuStyle.popup_button(tr(&"SEASON_LINEUP"))
	lineup.pressed.connect(close)
	row.add_child(lineup)
	_main_btn = MenuStyle.popup_button("")
	_main_btn.custom_minimum_size.x = _MAIN_PX
	MenuStyle.apply_primary_cta(_main_btn)
	_main_btn.pressed.connect(main_pressed.emit)
	row.add_child(_main_btn)
	return foot
