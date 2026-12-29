class_name SeasonSchedulePage
extends VBoxContainer
## Every game of the player's club, with how the played ones went: the regular
## season in columns, and the playoffs under it. A game whose replay is on this
## machine can be watched from its line.

signal watch_pressed(path: String)

const _ROWS: int = 11
const _MOST_COLUMN_PX: float = 720.0
const _WIDTH_PX: float = 1800.0
const _GAP_PX: int = 20

# By the replay each one opens.
var _watch_buttons: Dictionary[String, Button] = {}


func _init(season: SeasonState) -> void:
	add_theme_constant_override(&"separation", 6)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var games: Array[SeasonGame] = SeasonSchedule.player_games(season)
	var columns: int = ceili(season.length / float(_ROWS))
	var column_px: float = minf(_MOST_COLUMN_PX, (_WIDTH_PX - _GAP_PX * (columns - 1)) / columns)
	var grid: HBoxContainer = _columns_row()
	add_child(grid)
	for column: int in columns:
		grid.add_child(_column(season, games.slice(column * _ROWS,
				mini((column + 1) * _ROWS, season.length)), column_px))
	var playoffs: Array[SeasonGame] = games.slice(season.length)
	if playoffs.is_empty():
			return
	var title: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM, MenuStyle.display_font_spaced())
	title.text = TournamentCopy.t(&"SEASON_STATS_PLAYOFFS")
	title.uppercase = true
	add_child(title)
	add_child(_column(season, playoffs, _MOST_COLUMN_PX))


# Leaving for a replay would close an online lobby on whoever is in it.
func offer_replays(offered: bool) -> void:
	for watch: Button in _watch_buttons.values():
		watch.disabled = not offered
		watch.tooltip_text = TournamentCopy.t(
				&"CAREER_WATCH" if offered else &"SEASON_WATCH_ONLINE")


# The line a replay was opened from, on the way back from it.
func focus_replay(path: String) -> void:
	if _watch_buttons.has(path):
		ControllerNav.grab_focus(_watch_buttons[path])


func _columns_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", _GAP_PX)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row


func _column(season: SeasonState, games: Array[SeasonGame], width_px: float) -> VBoxContainer:
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = width_px
	column.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override(&"separation", 4)
	var next: SeasonGame = SeasonSchedule.next_game(season)
	for game: SeasonGame in games:
		var is_next: bool = next != null and game.in_playoffs == next.in_playoffs \
				and game.round_index == next.round_index
		var line: SeasonGameLine = SeasonGameLine.own(game, season.cup.player_club, is_next)
		column.add_child(line)
		var replay: String = ReplayFileIndex.playable(game.game_id)
		var watch: Button = line.add_watch(not replay.is_empty())
		if watch != null:
			watch.tooltip_text = TournamentCopy.t(&"CAREER_WATCH")
			_watch_buttons[replay] = watch
			line.watch_pressed.connect(func() -> void: watch_pressed.emit(replay))
	return column
