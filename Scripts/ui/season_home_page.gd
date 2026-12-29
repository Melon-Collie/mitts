class_name SeasonHomePage
extends HBoxContainer
## Where a season's lobby opens: the next game, how the player's club and the
## player are doing, and the league at a glance.

const _SIDE_PX: float = 620.0
const _GAP_PX: int = 32
const _RESULTS_SHOWN: int = 6
const _LEADERS_SHOWN: int = 3
const _TABLE_LINE_PX: float = 32.0
const _TABLE_NUMBER_PX: float = 74.0
const _LEADER_KEYS: Dictionary[SeasonStatRules.Column, StringName] = {
	SeasonStatRules.Column.POINTS: &"SEASON_LEADERS_POINTS",
	SeasonStatRules.Column.GOALS: &"SEASON_LEADERS_GOALS",
	SeasonStatRules.Column.SAVE_SHARE: &"SEASON_LEADERS_SAVES",
}
const _OWN_COLUMNS: Array[SeasonStatRules.Column] = [
	SeasonStatRules.Column.GAMES, SeasonStatRules.Column.GOALS, SeasonStatRules.Column.ASSISTS,
	SeasonStatRules.Column.POINTS, SeasonStatRules.Column.SHOTS, SeasonStatRules.Column.HITS,
	SeasonStatRules.Column.TAKEAWAYS,
]

var _season: SeasonState = null
# The playoffs' numbers from their first game on, the regular season's until then.
var _book: SeasonStatBook = null


func _init(season: SeasonState, own_key: String) -> void:
	_season = season
	var in_playoffs: bool = not season.playoff_stats.is_empty()
	_book = season.playoff_stats if in_playoffs else season.stats
	add_theme_constant_override(&"separation", _GAP_PX)
	var main: VBoxContainer = _column(24)
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(main)
	main.add_child(SeasonMatchupCard.new(season))
	main.add_child(_own_numbers(own_key))
	var games := HBoxContainer.new()
	games.add_theme_constant_override(&"separation", _GAP_PX)
	main.add_child(games)
	games.add_child(_results())
	games.add_child(_around_the_league())

	var side: VBoxContainer = _column(20)
	side.custom_minimum_size.x = _SIDE_PX
	add_child(side)
	side.add_child(_table())
	side.add_child(_leaders(&"SEASON_LEADERS_PLAYOFFS" if in_playoffs else &"SEASON_LEADERS"))


# The local player's own line, in big numbers: their playoffs' once they have
# played in them.
func _own_numbers(own_key: String) -> VBoxContainer:
	var line: SeasonStatLine = _season.playoff_stats.line_of(own_key)
	var box: VBoxContainer = _section(TournamentCopy.t(
			&"SEASON_YOUR_NUMBERS" if line == null else &"SEASON_YOUR_PLAYOFFS"))
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override(&"separation", 4)
	box.add_child(strip)
	if line == null:
		line = _season.stats.line_of(own_key)
	if line == null:
		line = SeasonStatLine.new()
	for column: SeasonStatRules.Column in _OWN_COLUMNS:
		var plate: PanelContainer = _plate()
		plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		strip.add_child(plate)
		var stack: VBoxContainer = _column(0)
		plate.add_child(stack)
		var number: Label = LobbyRosterRow.label(44, MenuStyle.TEXT_BODY, MenuStyle.DISPLAY_FONT)
		number.text = SeasonCopy.stat_text(line, column)
		var caption: Label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM,
				MenuStyle.name_font_spaced())
		caption.text = SeasonCopy.stat_name(column)
		for label: Label in [number, caption]:
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			stack.add_child(label)
	return box


func _results() -> VBoxContainer:
	var box: VBoxContainer = _section(TournamentCopy.t(&"SEASON_RESULTS"))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_stretch_ratio = 1.2
	for game: SeasonGame in SeasonSchedule.latest_results(_season, _RESULTS_SHOWN):
		box.add_child(SeasonGameLine.own(game, _season.cup.player_club))
	if box.get_child_count() == 1:
		box.add_child(_quiet(&"SEASON_NO_RESULTS"))
	return box


func _around_the_league() -> VBoxContainer:
	var box: VBoxContainer = _section(TournamentCopy.t(&"SEASON_AROUND"))
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for game: SeasonGame in SeasonSchedule.around_the_league(_season):
		box.add_child(SeasonGameLine.other(game))
	if box.get_child_count() == 1:
		box.add_child(_quiet(&"SEASON_NO_RESULTS"))
	return box


func _table() -> VBoxContainer:
	var box: VBoxContainer = _section(TournamentCopy.t(&"SEASON_STANDINGS"))
	box.add_theme_constant_override(&"separation", 2)
	var table: Array[SeasonRecord] = SeasonRules.standings(_season)
	for place: int in table.size():
		if place == TournamentState.CLUB_COUNT:
			var cut := ColorRect.new()
			cut.color = MenuStyle.TEAL
			cut.custom_minimum_size.y = 2.0
			box.add_child(cut)
		var record: SeasonRecord = table[place]
		box.add_child(_compact(place, record.club, TournamentCopy.club_name(record.club),
				[SeasonCopy.record_text(record), str(record.points())],
				record.club == _season.cup.player_club, place >= TournamentState.CLUB_COUNT))
	return box


func _leaders(title_key: StringName) -> VBoxContainer:
	var box: VBoxContainer = _section(TournamentCopy.t(title_key))
	box.add_theme_constant_override(&"separation", 2)
	if _book.is_empty():
		box.add_child(_quiet(&"SEASON_STATS_EMPTY"))
		return box
	for column: SeasonStatRules.Column in _LEADER_KEYS:
		var of: Array[SeasonStatLine] = _book.goalies() \
				if column == SeasonStatRules.Column.SAVE_SHARE else _book.skaters()
		var ranked: Array[SeasonStatLine] = SeasonStatRules.ranked(of, column)
		var caption: Label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM,
				MenuStyle.name_font_spaced())
		caption.text = TournamentCopy.t(_LEADER_KEYS[column])
		box.add_child(caption)
		for place: int in mini(_LEADERS_SHOWN, ranked.size()):
			var who: SeasonStatLine = ranked[place]
			box.add_child(_compact(place, who.club, who.player_name,
					[SeasonCopy.stat_text(who, column)], who.is_human))
	return box


# A line a third shorter than the tables' own.
func _compact(place: int, club: int, title: String, numbers: Array[String], lit: bool,
		out: bool = false) -> Control:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	var plate: PanelContainer = _plate(colors["base"] if lit else MenuStyle.SURFACE_ELEV)
	plate.custom_minimum_size.y = _TABLE_LINE_PX
	var ink: Color = MenuStyle.TEXT_DIM if out else MenuStyle.TEXT_BODY
	if lit:
		ink = colors["text"]
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 10)
	plate.add_child(row)
	var number: Label = LobbyRosterRow.label(15, ink, MenuStyle.NAME_FONT)
	number.text = str(place + 1)
	number.custom_minimum_size.x = 24.0
	row.add_child(number)
	var crest := ClubCrest.new(26.0, club)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crest)
	var named: Label = LobbyRosterRow.label(20, ink, MenuStyle.display_font_spaced())
	named.text = title
	named.uppercase = true
	named.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	named.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(named)
	for i: int in numbers.size():
		var last: bool = i == numbers.size() - 1
		var label: Label = LobbyRosterRow.label(22 if last else 16, ink,
				MenuStyle.DISPLAY_FONT if last else MenuStyle.NAME_FONT)
		label.text = numbers[i]
		label.custom_minimum_size.x = _TABLE_NUMBER_PX
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(label)
	return plate


static func _section(title: String) -> VBoxContainer:
	var box: VBoxContainer = _column(4)
	var heading: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM,
			MenuStyle.display_font_spaced())
	heading.text = title
	heading.uppercase = true
	box.add_child(heading)
	return box


static func _quiet(key: StringName) -> Label:
	var label: Label = LobbyRosterRow.label(20, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	label.text = TournamentCopy.t(key)
	return label


static func _column(gap_px: int) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override(&"separation", gap_px)
	return column


static func _plate(color: Color = MenuStyle.SURFACE_ELEV) -> PanelContainer:
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ground := StyleBoxFlat.new()
	ground.bg_color = color
	ground.content_margin_left = 14.0
	ground.content_margin_right = 14.0
	plate.add_theme_stylebox_override(&"panel", ground)
	return plate
