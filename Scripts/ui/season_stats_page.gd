class_name SeasonStatsPage
extends VBoxContainer
## The league's stats: every skater, goalie or club, ordered by the column
## picked.

enum View { SKATERS, GOALIES, TEAMS }

const _NUMBER_PX: float = 104.0
const _VIEW_PX: float = 540.0
const _PICK_PX: float = 380.0
const _VIEW_KEYS: Array[StringName] = [
	&"SEASON_STATS_SKATERS", &"SEASON_STATS_GOALIES", &"SEASON_STATS_TEAMS",
]

var _season: SeasonState = null
var _own_key: String = ""
var _view: View = View.SKATERS
var _own_club: bool = false
var _playoffs: bool = false
# The column each view is ordered by.
var _held: Dictionary[View, SeasonStatRules.Column] = {
	View.SKATERS: SeasonStatRules.Column.POINTS,
	View.GOALIES: SeasonStatRules.Column.SAVE_SHARE,
	View.TEAMS: SeasonStatRules.Column.GOALS_A_GAME,
}

var _view_strip: PickStrip = null
var _club_strip: PickStrip = null
var _heading: MarginContainer = null
var _scroll: ScrollContainer = null
var _lines: VBoxContainer = null
var _empty_note: Label = null


# `own_key` is the local player's line, picked out in the skaters' table.
func _init(season: SeasonState, own_key: String) -> void:
	_season = season
	_own_key = own_key
	_playoffs = not season.playoff_stats.is_empty()
	add_theme_constant_override(&"separation", 10)
	add_child(_build_picks())
	# Keeps the headings over their columns, beside the lines' scroll bar.
	_heading = MarginContainer.new()
	add_child(_heading)
	_empty_note = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_empty_note.text = TournamentCopy.t(&"SEASON_STATS_EMPTY")
	_empty_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_note.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_empty_note)
	_scroll = ScrollContainer.new()
	_scroll.follow_focus = true
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_scroll)
	_lines = VBoxContainer.new()
	_lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lines.add_theme_constant_override(&"separation", 3)
	_scroll.add_child(_lines)


func _ready() -> void:
	_heading.add_theme_constant_override(&"margin_right",
			ceili(_scroll.get_v_scroll_bar().get_combined_minimum_size().x))
	_show_table()


func show_view(view: View) -> void:
	_view = view
	_view_strip.select(view)
	_club_strip.visible = view != View.TEAMS
	_show_table()


func _build_picks() -> HBoxContainer:
	var picks := HBoxContainer.new()
	picks.add_theme_constant_override(&"separation", 24)
	_view_strip = _strip(_VIEW_KEYS, _VIEW_PX, _view)
	_view_strip.picked.connect(show_view)
	picks.add_child(_view_strip)
	_club_strip = _strip([&"SEASON_STATS_LEAGUE", &"SEASON_STATS_OWN_CLUB"], _PICK_PX, 0)
	_club_strip.picked.connect(func(index: int) -> void:
		_own_club = index == 1
		_show_table())
	picks.add_child(_club_strip)
	if _playoffs:
		var stretch: PickStrip = _strip([&"SEASON_STATS_REGULAR", &"SEASON_STATS_PLAYOFFS"],
				_PICK_PX, 1)
		stretch.picked.connect(func(index: int) -> void:
			_playoffs = index == 1
			_show_table())
		picks.add_child(stretch)
	return picks


func _strip(keys: Array[StringName], width_px: float, held: int) -> PickStrip:
	var titles: Array[String] = []
	for key: StringName in keys:
		titles.append(TournamentCopy.t(key))
	var strip := PickStrip.new(titles, width_px)
	strip.select(held)
	return strip


func _columns() -> Array[SeasonStatRules.Column]:
	match _view:
		View.GOALIES:
			return SeasonStatRules.GOALIE_COLUMNS
		View.TEAMS:
			return SeasonStatRules.TEAM_COLUMNS
	return SeasonStatRules.SKATER_COLUMNS


func _who() -> Array[SeasonStatLine]:
	var book: SeasonStatBook = _season.playoff_stats if _playoffs else _season.stats
	if _view == View.TEAMS:
		return SeasonStatRules.team_lines(book)
	var players: Array[SeasonStatLine] = book.goalies() if _view == View.GOALIES \
			else book.skaters()
	if not _own_club:
		return players
	return players.filter(func(line: SeasonStatLine) -> bool:
		return line.club == _season.cup.player_club)


func _show_table() -> void:
	var columns: Array[SeasonStatRules.Column] = _columns()
	var held: int = columns.find(_held[_view])
	var ranked: Array[SeasonStatLine] = SeasonStatRules.ranked(_who(), _held[_view])
	_show_heading(columns, held)
	_heading.visible = not ranked.is_empty()
	_scroll.visible = not ranked.is_empty()
	_empty_note.visible = ranked.is_empty()
	_scroll.scroll_vertical = 0
	while _lines.get_child_count() < ranked.size():
		var made := LeagueTableLine.new(columns.size(), _NUMBER_PX)
		made.make_reachable()
		_lines.add_child(made)
	for place: int in _lines.get_child_count():
		var line: LeagueTableLine = _lines.get_child(place)
		line.visible = place < ranked.size()
		if line.visible:
			_show_line(line, ranked[place], place, columns, held)


func _show_line(line: LeagueTableLine, who: SeasonStatLine, place: int,
		columns: Array[SeasonStatRules.Column], held: int) -> void:
	var numbers: Array[String] = []
	for column: SeasonStatRules.Column in columns:
		numbers.append(SeasonCopy.stat_text(who, column))
	if _view == View.TEAMS:
		line.show_line(place, who.club, TournamentCopy.club_name(who.club), "", numbers,
				who.club == _season.cup.player_club, false, held)
		return
	line.show_line(place, who.club, who.player_name, who.position, numbers, who.key == _own_key,
			false, held)


func _show_heading(columns: Array[SeasonStatRules.Column], held: int) -> void:
	var titles: Array[String] = []
	for column: SeasonStatRules.Column in columns:
		titles.append(SeasonCopy.stat_name(column))
	var had_focus: bool = false
	for old: Node in _heading.get_children():
		var focused: Control = ControllerNav.focus_owner(self)
		had_focus = focused != null and old.is_ancestor_of(focused)
		_heading.remove_child(old)
		old.queue_free()
	var strip: Control = LeagueTableLine.heading(titles, _NUMBER_PX, _on_column_picked, held)
	_heading.add_child(strip)
	# Rebuilt under the pad's own press.
	if had_focus:
		ControllerNav.grab_focus(strip.get_child(0).get_child(held + 1) as Control)


func _on_column_picked(index: int) -> void:
	_held[_view] = _columns()[index]
	_show_table()
