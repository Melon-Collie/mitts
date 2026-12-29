class_name StandingsPanel
extends VBoxContainer
## A season's table, with the playoff places ruled off.

const _WIDTH_PX: float = 1500.0
const _NUMBER_PX: float = 92.0
const _CUT_PX: float = 4.0
const _COLUMN_KEYS: Array[StringName] = [
	&"SEASON_COL_GAMES", &"SEASON_COL_WINS", &"SEASON_COL_LOSSES", &"SEASON_COL_OT_LOSSES",
	&"SEASON_COL_GOALS_FOR", &"SEASON_COL_GOALS_AGAINST", &"SEASON_COL_DIFFERENCE",
	&"SEASON_COL_POINTS",
]


func _init(season: SeasonState) -> void:
	custom_minimum_size.x = _WIDTH_PX
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 3)
	var titles: Array[String] = []
	for key: StringName in _COLUMN_KEYS:
		titles.append(TournamentCopy.t(key))
	add_child(LeagueTableLine.heading(titles, _NUMBER_PX))
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	for place: int in table.size():
		if place == TournamentState.CLUB_COUNT:
			var cut := ColorRect.new()
			cut.color = MenuStyle.TEAL
			cut.custom_minimum_size.y = _CUT_PX
			add_child(cut)
		var record: SeasonRecord = table[place]
		var line := LeagueTableLine.new(_COLUMN_KEYS.size(), _NUMBER_PX)
		line.show_line(place, record.club, TournamentCopy.club_name(record.club), "",
				_numbers(record), record.club == season.cup.player_club,
				place >= TournamentState.CLUB_COUNT)
		add_child(line)
	var note: Label = LobbyRosterRow.label(17, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	note.text = TournamentCopy.t(&"SEASON_TABLE_NOTE")
	add_child(note)


static func _numbers(record: SeasonRecord) -> Array[String]:
	var difference: int = record.goal_difference()
	return [str(record.games()), str(record.wins), str(record.losses),
			str(record.overtime_losses), str(record.goals_for), str(record.goals_against),
			"%+d" % difference if difference != 0 else "0", str(record.points())]
