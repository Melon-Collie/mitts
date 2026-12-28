class_name StandingsPanel
extends HBoxContainer
## A season on one screen: the table with the playoff places ruled off, and
## beside it the player's next game and their latest results.

const _TABLE_PX: float = 1130.0
const _SIDE_PX: float = 620.0
const _GAP_PX: int = 48
const _CUT_PX: float = 4.0
const _CREST_PX: float = 130.0
const _RESULTS_SHOWN: int = 8

var _lines: VBoxContainer = null
var _status: Label = null
var _next: HBoxContainer = null
var _next_home: ClubCrest = null
var _next_away: ClubCrest = null
var _results_heading: Label = null
var _results: VBoxContainer = null


func _init() -> void:
	add_theme_constant_override(&"separation", _GAP_PX)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var table := VBoxContainer.new()
	table.custom_minimum_size.x = _TABLE_PX
	table.add_theme_constant_override(&"separation", 4)
	add_child(table)
	table.add_child(StandingsLine.heading())
	_lines = VBoxContainer.new()
	_lines.add_theme_constant_override(&"separation", 3)
	table.add_child(_lines)
	var note: Label = LobbyRosterRow.label(17, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	note.text = TournamentCopy.t(&"SEASON_TABLE_NOTE")
	table.add_child(note)
	_build_side()


func show_season(season: SeasonState) -> void:
	_show_table(season)
	_status.text = SeasonCopy.status_line(season)
	_show_next(season)
	_show_results(season)


func _build_side() -> void:
	var side := VBoxContainer.new()
	side.custom_minimum_size.x = _SIDE_PX
	side.add_theme_constant_override(&"separation", 14)
	add_child(side)
	_status = LobbyRosterRow.label(32, MenuStyle.BROADCAST_CREAM, MenuStyle.display_font_spaced())
	_status.uppercase = true
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	side.add_child(_status)
	_next = HBoxContainer.new()
	_next.add_theme_constant_override(&"separation", 28)
	side.add_child(_next)
	_next_away = ClubCrest.new(_CREST_PX)
	_next.add_child(_next_away)
	var at: Label = LobbyRosterRow.label(40, MenuStyle.TEXT_DIM, MenuStyle.DISPLAY_FONT)
	at.text = TournamentCopy.t(&"SEASON_AT")
	_next.add_child(at)
	_next_home = ClubCrest.new(_CREST_PX)
	_next.add_child(_next_home)
	_results_heading = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM,
			MenuStyle.display_font_spaced())
	_results_heading.text = TournamentCopy.t(&"SEASON_RESULTS")
	_results_heading.uppercase = true
	side.add_child(_results_heading)
	_results = VBoxContainer.new()
	_results.add_theme_constant_override(&"separation", 3)
	side.add_child(_results)


func _show_table(season: SeasonState) -> void:
	_empty(_lines)
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	for place: int in table.size():
		if place == TournamentState.CLUB_COUNT:
			var cut := ColorRect.new()
			cut.color = MenuStyle.TEAL
			cut.custom_minimum_size.y = _CUT_PX
			_lines.add_child(cut)
		var line := StandingsLine.new()
		line.show_record(table[place], place, table[place].club == season.cup.player_club)
		_lines.add_child(line)


# The playoffs' next game is the bracket's to show.
func _show_next(season: SeasonState) -> void:
	var game: int = SeasonRules.player_game(season)
	_next.visible = game != SeasonRules.NO_GAME
	if _next.visible:
		_next_home.set_club(SeasonRules.home_club(season, game))
		_next_away.set_club(SeasonRules.away_club(season, game))


# Newest first.
func _show_results(season: SeasonState) -> void:
	_empty(_results)
	var played: int = SeasonRules.rounds_played(season)
	_results_heading.visible = played > 0
	for round_index: int in range(played - 1, maxi(played - _RESULTS_SHOWN, 0) - 1, -1):
		_results.add_child(_result_line(season,
				SeasonRules.game_of(season, season.cup.player_club, round_index)))


func _result_line(season: SeasonState, game: int) -> PanelContainer:
	var at_home: bool = SeasonRules.home_club(season, game) == season.cup.player_club
	var mine: int = season.home_score(game) if at_home else season.away_score(game)
	var theirs: int = season.away_score(game) if at_home else season.home_score(game)
	var opponent: int = SeasonRules.away_club(season, game) if at_home \
			else SeasonRules.home_club(season, game)
	var plate := PanelContainer.new()
	var ground := StyleBoxFlat.new()
	ground.bg_color = MenuStyle.SURFACE_ELEV
	ground.set_content_margin_all(5)
	ground.content_margin_left = 16.0
	ground.content_margin_right = 16.0
	plate.add_theme_stylebox_override(&"panel", ground)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	plate.add_child(row)
	var ink: Color = MenuStyle.TEXT_BODY if mine > theirs else MenuStyle.TEXT_DIM
	var number: Label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	number.text = str(SeasonRules.round_of(season, game) + 1)
	number.custom_minimum_size.x = 28.0
	row.add_child(number)
	row.add_child(ClubCrest.new(30.0, opponent))
	var who: Label = LobbyRosterRow.label(20, ink, MenuStyle.display_font_spaced())
	who.text = TournamentCopy.t(&"SEASON_HOSTED" if at_home else &"SEASON_VISITED") \
			% TournamentCopy.club_name(opponent)
	who.uppercase = true
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(who)
	var score: Label = LobbyRosterRow.label(24, ink, MenuStyle.DISPLAY_FONT)
	score.text = TournamentCopy.t(&"SEASON_WON_SCORE" if mine > theirs else &"SEASON_LOST_SCORE") \
			% [mine, theirs]
	if season.went_to_overtime(game):
		score.text = TournamentCopy.t(&"SEASON_SCORE_OT") % score.text
	row.add_child(score)
	return plate


static func _empty(box: Container) -> void:
	for old: Node in box.get_children():
		box.remove_child(old)
		old.queue_free()
