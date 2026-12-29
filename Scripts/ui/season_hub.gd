class_name SeasonHub
extends VBoxContainer
## A season's lobby as tabs: its home, table, stats, schedule and bracket, and the
## lobby's own rosters as the last of them. Everybody in the lobby has their own;
## a guest's is drawn from the host's copy of the season.

signal watch_pressed(path: String)

enum Page { HOME, STANDINGS, STATS, SCHEDULE, BRACKET, LINEUP }

const _SURFACE := Color(0.024, 0.039, 0.071, 0.97)
const _TAB_PX: float = 300.0
const _MARGIN_PX: int = 56
const _TITLE_KEYS: Dictionary[Page, StringName] = {
	Page.HOME: &"SEASON_TAB_HOME",
	Page.STANDINGS: &"SEASON_STANDINGS",
	Page.STATS: &"SEASON_TAB_STATS",
	Page.SCHEDULE: &"SEASON_TAB_SCHEDULE",
	Page.BRACKET: &"TOURNAMENT_BRACKET",
	Page.LINEUP: &"SEASON_TAB_LINEUP",
}

# In tab order; the bracket has none until the playoffs' field is known.
var _pages: Array[Page] = []
var _controls: Dictionary[Page, Control] = {}
var _tabs: MenuTabs = null
var _surface: ColorRect = null
var _bracket: BracketPanel = null
var _schedule: SeasonSchedulePage = null
var _page: Page = Page.HOME


func _init(season: SeasonState, own_key: String, lineup: Control) -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 0)
	var titles: Array[String] = []
	for page: Page in _TITLE_KEYS:
		if page == Page.BRACKET and season.cup.clubs_by_seed.is_empty():
			continue
		_pages.append(page)
		titles.append(TournamentCopy.t(_TITLE_KEYS[page]))
	_tabs = MenuTabs.new(titles, _TAB_PX)
	_tabs.set_club(season.cup.player_club)
	_tabs.picked.connect(func(index: int) -> void: open(_pages[index]))
	add_child(_tabs)

	var holder := MarginContainer.new()
	holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)
	_surface = ColorRect.new()
	_surface.color = _SURFACE
	holder.add_child(_surface)
	_add_page(holder, Page.HOME, SeasonHomePage.new(season, own_key))
	_add_page(holder, Page.STANDINGS, StandingsPanel.new(season))
	_add_page(holder, Page.STATS, SeasonStatsPage.new(season, own_key))
	_schedule = SeasonSchedulePage.new(season)
	_schedule.watch_pressed.connect(watch_pressed.emit)
	_add_page(holder, Page.SCHEDULE, _schedule)
	if _pages.has(Page.BRACKET):
		_bracket = BracketPanel.new()
		_bracket.show_state(season.cup)
		_bracket.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_bracket.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_add_page(holder, Page.BRACKET, _bracket)
	holder.add_child(lineup)
	_controls[Page.LINEUP] = lineup
	open(Page.HOME)


func open(page: Page) -> void:
	_page = page
	for known: Page in _controls:
		_controls[known].visible = known == page
	# The rosters stand over the ice.
	_surface.visible = page != Page.LINEUP
	_tabs.select(_pages.find(page))
	if page == Page.BRACKET and is_inside_tree():
		_bracket.play_in()


func offer_replays(offered: bool) -> void:
	_schedule.offer_replays(offered)


# Back from a replay: the schedule, at the game it was of.
func open_on_replay(path: String) -> void:
	open(Page.SCHEDULE)
	_schedule.focus_replay(path)


# How many of the guests are ready, on the tab that says who they are. Nothing
# with nobody to wait for.
func show_ready(ready_count: int, guests: int) -> void:
	_tabs.button(_pages.find(Page.LINEUP)).set_note(
			"" if guests == 0 else "%d/%d" % [ready_count, guests])


func _add_page(holder: MarginContainer, page: Page, content: Control) -> void:
	var frame := MarginContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: StringName in [&"margin_left", &"margin_right"]:
		frame.add_theme_constant_override(side, _MARGIN_PX)
	for side: StringName in [&"margin_top", &"margin_bottom"]:
		frame.add_theme_constant_override(side, 24)
	frame.add_child(content)
	holder.add_child(frame)
	_controls[page] = frame


# Back goes to the season's home before it goes out of the lobby, and the bumpers
# turn the tabs. A popup over the lobby takes the focus from everything in it, and
# with that the bumpers.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") and _page != Page.HOME:
		get_viewport().set_input_as_handled()
		_turn_to(Page.HOME)
		return
	var delta: int = ControllerNav.bumper_tab_delta(event)
	if delta == 0 or _tabs.button(0).get_focus_mode_with_override() == Control.FOCUS_NONE:
		return
	get_viewport().set_input_as_handled()
	_turn_to(_pages[posmod(_pages.find(_page) + delta, _pages.size())])


func _turn_to(page: Page) -> void:
	open(page)
	ControllerNav.grab_focus(_tabs.button(_pages.find(page)))
