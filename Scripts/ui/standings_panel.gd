class_name StandingsPanel
extends VBoxContainer
## A season's table, the playoff places ruled off.

const _CUT_PX: float = 4.0

var _columns: Array[StringName] = []
var _lines: VBoxContainer = null


# `columns` is one of StandingsLine's sets, and `note` says how the points and the
# places work.
func _init(width_px: float, columns: Array[StringName], note: bool) -> void:
	_columns = columns
	custom_minimum_size.x = width_px
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 4)
	add_child(StandingsLine.heading(columns))
	_lines = VBoxContainer.new()
	_lines.add_theme_constant_override(&"separation", 3)
	add_child(_lines)
	if note:
		var small: Label = LobbyRosterRow.label(17, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
		small.text = TournamentCopy.t(&"SEASON_TABLE_NOTE")
		add_child(small)


func show_season(season: SeasonState) -> void:
	for old: Node in _lines.get_children():
		_lines.remove_child(old)
		old.queue_free()
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	for place: int in table.size():
		if place == TournamentState.CLUB_COUNT:
			var cut := ColorRect.new()
			cut.color = MenuStyle.TEAL
			cut.custom_minimum_size.y = _CUT_PX
			_lines.add_child(cut)
		var line := StandingsLine.new(_columns)
		line.show_record(table[place], place, table[place].club == season.cup.player_club)
		_lines.add_child(line)
