class_name CareerStatsScreen
extends Control

# The player's career under their club's banner, in three tabs: lifetime totals
# (CareerTotalsTab), past games (CareerGamesTab) and the trophy case
# (TrophyCaseTab). Every tab refreshes on open() and shows its own loading,
# empty and gated states.

enum Tab { TOTALS, GAMES, TROPHIES }

const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)
const _TAB_PX: float = 340.0

var _player: PlayerDraft = PlayerDraft.new()
var _banner: PlayerBanner = null
var _tabs: MenuTabs = null
var _pages: Array[Control] = []
var _active: Tab = Tab.TOTALS
var _totals: CareerTotalsTab = null
var _games: CareerGamesTab = null
var _trophies: TrophyCaseTab = null


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	theme = MenuStyle.ui_theme()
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
	_tabs = MenuTabs.new([tr(&"CAREER_TAB_TOTALS"), tr(&"CAREER_TAB_GAMES"),
			tr(&"MENU_TROPHY_CASE")], _TAB_PX)
	_tabs.picked.connect(_activate)
	column.add_child(_tabs)

	var page := MarginContainer.new()
	page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_theme_constant_override(&"margin_left", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_right", PlayerBanner.SIDE_PX)
	page.add_theme_constant_override(&"margin_top", 20)
	page.add_theme_constant_override(&"margin_bottom", 24)
	column.add_child(page)
	var reporter := CareerStatsReporter.new()
	_totals = CareerTotalsTab.new(reporter)
	_totals.summarized.connect(_on_summarized)
	_games = CareerGamesTab.new(reporter, self)
	_trophies = TrophyCaseTab.new()
	_pages = [_totals, _games, _trophies]
	for tab: Control in _pages:
		page.add_child(tab)
	_activate(Tab.TOTALS)
	hide()


# `watched` is the replay just come back from: it opens on the games, at that one.
func open(watched: String = "") -> void:
	show()
	_player = PlayerDraft.from_prefs()
	_banner.show_player(_player)
	_tabs.set_club(_player.color_slot)
	_totals.refresh()
	_games.refresh(watched)
	_trophies.refresh()
	_tabs.button(Tab.TROPHIES).set_note(_trophies.tally())
	# Without stat sharing the totals are only a notice; replays are listed anyway.
	_activate(Tab.TOTALS if PlayerPrefs.share_gameplay_stats and watched.is_empty()
			else Tab.GAMES)
	if watched.is_empty():
		_focus_page()


# Controller: LB / RB cycle tabs. Only while on screen, so it never touches the
# game's LB during play.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var step: int = ControllerNav.bumper_tab_delta(event)
	if step != 0:
		_activate(posmod(_active + step, _pages.size()) as Tab)
		_focus_page()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		hide()
		get_viewport().set_input_as_handled()


func _activate(tab: Tab) -> void:
	_active = tab
	for i: int in _pages.size():
		_pages[i].visible = i == tab
	_tabs.select(tab)


# A page with nothing on it to press leaves the pad on its tab.
func _focus_page() -> void:
	ControllerNav.grab_focus(_tabs.button(_active))
	ControllerNav.focus_first(_pages[_active])


func _on_summarized(career: String) -> void:
	_banner.show_player(_player, career)
