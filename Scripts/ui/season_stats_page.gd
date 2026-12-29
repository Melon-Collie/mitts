class_name SeasonStatsPage
extends VBoxContainer
## A season's statistics: skaters, goalies or clubs, the whole league's or the
## player's club's, over the schedule or the playoffs.

const Column := SeasonStatTable.Column

const _SKATERS: Array[SeasonStatTable.Column] = [
	Column.GAMES, Column.GOALS, Column.ASSISTS, Column.POINTS, Column.SHOTS, Column.SHOOTING,
	Column.GAME_WINNERS, Column.HITS, Column.BLOCKS, Column.TAKEAWAYS,
]
const _GOALIES: Array[SeasonStatTable.Column] = [
	Column.GAMES, Column.WINS, Column.SHOTS_AGAINST, Column.GOALS_AGAINST, Column.SAVE_SHARE,
	Column.GOALS_AGAINST_A_GAME, Column.SHUTOUTS,
]
const _CLUBS: Array[SeasonStatTable.Column] = [
	Column.GAMES, Column.GOALS_A_GAME, Column.GOALS_AGAINST_A_GAME, Column.SHOTS_A_GAME,
	Column.SHOTS_AGAINST_A_GAME, Column.SHOOTING, Column.SAVE_SHARE, Column.HITS_A_GAME,
]
const _SORTS: Array[SeasonStatTable.Column] = [
	Column.POINTS, Column.SAVE_SHARE, Column.GOALS_A_GAME,
]

var _season: SeasonState = null
var _kind: SeasonStatLine.Kind = SeasonStatLine.Kind.SKATER
var _own_club: bool = false
var _playoffs: bool = false
var _scopes: PickStrip = null
var _stages: PickStrip = null
var _table: SeasonStatTable = null
var _none: Label = null


func _init() -> void:
	add_theme_constant_override(&"separation", 12)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var picks := HBoxContainer.new()
	picks.add_theme_constant_override(&"separation", 28)
	add_child(picks)
	# In SeasonStatLine.Kind's order.
	var kinds := _strip(picks, [&"SEASON_SKATERS", &"SEASON_GOALIES", &"SEASON_TEAMS"], 480.0)
	kinds.picked.connect(func(index: int) -> void:
		_kind = index as SeasonStatLine.Kind
		_refresh())
	_scopes = _strip(picks, [&"SEASON_WHOLE_LEAGUE", &"SEASON_OWN_CLUB"], 320.0)
	_scopes.picked.connect(func(index: int) -> void:
		_own_club = index == 1
		_refresh())
	_stages = _strip(picks, [&"SEASON_REGULAR", &"SEASON_PLAYOFFS"], 380.0)
	_stages.picked.connect(func(index: int) -> void:
		_playoffs = index == 1
		_refresh())
	_table = SeasonStatTable.new()
	add_child(_table)
	_none = LobbyRosterRow.label(20, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_none.text = TournamentCopy.t(&"SEASON_NO_STATS")
	_none.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_none.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_none)


func show_season(season: SeasonState) -> void:
	_season = season
	_stages.visible = not season.playoff_stats.lines.is_empty()
	_playoffs = _playoffs and _stages.visible
	_stages.select(1 if _playoffs else 0)
	_refresh()


func _refresh() -> void:
	var stats: SeasonStats = _season.playoff_stats if _playoffs else _season.stats
	var lines: Array[SeasonStatLine] = stats.of_kind(_kind)
	_scopes.visible = _kind == SeasonStatLine.Kind.SKATER
	if _own_club and _scopes.visible:
		lines = lines.filter(func(line: SeasonStatLine) -> bool:
			return line.club == _season.cup.player_club)
	_table.visible = not lines.is_empty()
	_none.visible = lines.is_empty()
	_table.show_lines(lines, _columns(), _SORTS[_kind], _season.cup.player_club)


# Penalties and power plays have columns where the season's rules have them.
func _columns() -> Array[SeasonStatTable.Column]:
	var fouls: bool = PenaltyRules.calls_fouls(_season.cup.rule_set, false)
	var power_plays: bool = fouls and not PenaltyRules.awards_penalty_shot(_season.cup.team_size)
	match _kind:
		SeasonStatLine.Kind.GOALIE:
			return _GOALIES
		SeasonStatLine.Kind.CLUB:
			return _CLUBS + ([Column.POWER_PLAY, Column.PENALTY_KILL]
					as Array[SeasonStatTable.Column]) if power_plays else _CLUBS
	var columns: Array[SeasonStatTable.Column] = _SKATERS.duplicate()
	if power_plays:
		columns.append(Column.PP_GOALS)
	if fouls:
		columns.append(Column.PENALTY_TIME)
	return columns


static func _strip(row: HBoxContainer, keys: Array[StringName], width_px: float) -> PickStrip:
	var titles: Array[String] = []
	for key: StringName in keys:
		titles.append(TournamentCopy.t(key))
	var strip := PickStrip.new(titles, width_px)
	strip.select(0)
	row.add_child(strip)
	return strip
