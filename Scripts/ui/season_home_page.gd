class_name SeasonHomePage
extends HBoxContainer
## Where a season stands at a glance: the next game and the club's latest results,
## the table, and the league's leaders over the last round's scores.

const _GAP_PX: int = 32
const _LEFT_PX: float = 640.0
const _TABLE_PX: float = 560.0
const _CREST_PX: float = 150.0
const _RESULTS_SHOWN: int = 6
const _ROW_PX: float = 40.0

var _card_title: Label = null
var _clubs: HBoxContainer = null
var _home: VBoxContainer = null
var _away: VBoxContainer = null
var _verdict: Label = null
var _results: VBoxContainer = null
var _table: StandingsPanel = null
var _leaders: SeasonLeaders = null
var _around: VBoxContainer = null


func _init() -> void:
	add_theme_constant_override(&"separation", _GAP_PX)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var left: VBoxContainer = _column(_LEFT_PX)
	left.add_child(_build_card())
	_results = VBoxContainer.new()
	_results.add_theme_constant_override(&"separation", 3)
	left.add_child(_results)
	var middle: VBoxContainer = _column(_TABLE_PX)
	_table = StandingsPanel.new(_TABLE_PX, StandingsLine.SHORT, false)
	middle.add_child(_table)
	var right: VBoxContainer = _column(0.0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_leaders = SeasonLeaders.new()
	right.add_child(_leaders)
	_around = VBoxContainer.new()
	_around.add_theme_constant_override(&"separation", 3)
	right.add_child(_around)


func show_season(season: SeasonState) -> void:
	_show_card(season)
	_show_results(season)
	_table.show_season(season)
	_leaders.show_season(season)
	_show_around(season)


static func heading(key: StringName) -> Label:
	var title: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM, MenuStyle.display_font_spaced())
	title.text = TournamentCopy.t(key)
	title.uppercase = true
	return title


# A row's ground.
static func plate(height_px: float, color: Color = MenuStyle.SURFACE_ELEV) -> PanelContainer:
	var made := PanelContainer.new()
	made.custom_minimum_size.y = height_px
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ground := StyleBoxFlat.new()
	ground.bg_color = color
	ground.content_margin_left = 16.0
	ground.content_margin_right = 16.0
	made.add_theme_stylebox_override(&"panel", ground)
	return made


static func empty(box: Container) -> void:
	for old: Node in box.get_children():
		box.remove_child(old)
		old.queue_free()


func _column(width_px: float) -> VBoxContainer:
	var made := VBoxContainer.new()
	made.custom_minimum_size.x = width_px
	made.add_theme_constant_override(&"separation", 16)
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(made)
	return made


func _build_card() -> PanelContainer:
	var card: PanelContainer = plate(320.0)
	var stack: VBoxContainer = LobbyRosterRow.column()
	stack.alignment = BoxContainer.ALIGNMENT_CENTER
	stack.add_theme_constant_override(&"separation", 14)
	card.add_child(stack)
	_card_title = LobbyRosterRow.label(30, MenuStyle.TEAL, MenuStyle.display_font_spaced())
	_card_title.uppercase = true
	_card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stack.add_child(_card_title)
	_clubs = HBoxContainer.new()
	_clubs.alignment = BoxContainer.ALIGNMENT_CENTER
	_clubs.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack.add_child(_clubs)
	_away = _side()
	_clubs.add_child(_away)
	var at: Label = LobbyRosterRow.label(40, MenuStyle.TEXT_DIM, MenuStyle.DISPLAY_FONT)
	at.text = TournamentCopy.t(&"SEASON_AT")
	_clubs.add_child(at)
	_home = _side()
	_clubs.add_child(_home)
	_verdict = LobbyRosterRow.label(32, MenuStyle.TEXT_BODY, MenuStyle.display_font_spaced())
	_verdict.uppercase = true
	_verdict.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(_verdict)
	return card


func _side() -> VBoxContainer:
	var side: VBoxContainer = LobbyRosterRow.column()
	side.custom_minimum_size.x = _LEFT_PX * 0.42
	side.add_theme_constant_override(&"separation", 4)
	return side


# The next game, or how the season ended.
func _show_card(season: SeasonState) -> void:
	var over: bool = SeasonRules.is_over(season)
	_clubs.visible = not over
	_verdict.visible = over
	if over:
		_card_title.text = tr(&"SEASON_TITLE")
		_verdict.text = SeasonCopy.status_line(season)
		return
	var table: Array[SeasonRecord] = SeasonRules.standings(season)
	var game: int = SeasonRules.player_game(season)
	if game != SeasonRules.NO_GAME:
		_card_title.text = SeasonCopy.game_number(season, game)
		_show_side(_home, table, SeasonRules.home_club(season, game))
		_show_side(_away, table, SeasonRules.away_club(season, game))
		return
	game = TournamentRules.player_game(season.cup)
	_card_title.text = tr(&"PLAYOFFS_LOBBY_TITLE") \
			% TournamentCopy.round_name(TournamentRules.round_of(game))
	_show_side(_home, table, TournamentRules.home_club(season.cup, game))
	_show_side(_away, table, TournamentRules.away_club(season.cup, game))


func _show_side(side: VBoxContainer, table: Array[SeasonRecord], club: int) -> void:
	empty(side)
	var crest := ClubCrest.new(_CREST_PX, club)
	crest.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	side.add_child(crest)
	var club_name: Label = LobbyRosterRow.label(28, MenuStyle.TEXT_BODY,
			MenuStyle.display_font_spaced())
	club_name.text = TournamentCopy.club_name(club)
	club_name.uppercase = true
	var place: int = SeasonRules.place_in(table, club)
	var record: Label = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	record.text = "#%d  ·  %s" % [place + 1, SeasonCopy.record_text(table[place])] \
			if table[place].games() > 0 else SeasonCopy.record_text(table[place])
	for label: Label in [club_name, record]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		side.add_child(label)


# The club's last few, newest first, the playoffs' numbered on from the season's.
func _show_results(season: SeasonState) -> void:
	empty(_results)
	var lines: Array[PanelContainer] = []
	var club: int = season.cup.player_club
	for round_index: int in SeasonRules.rounds_played(season):
		var game: int = SeasonRules.game_of(season, club, round_index)
		lines.append(_result_line(lines.size() + 1, club,
				[SeasonRules.home_club(season, game), SeasonRules.away_club(season, game)],
				[season.home_score(game), season.away_score(game)], season.went_to_overtime(game)))
	var cup: TournamentState = season.cup
	for game: int in TournamentState.GAME_COUNT:
		var clubs: Array[int] = [TournamentRules.home_club(cup, game),
				TournamentRules.away_club(cup, game)]
		if cup.is_played(game) and clubs.has(club):
			lines.append(_result_line(lines.size() + 1, club, clubs,
					[cup.home_score(game), cup.away_score(game)], cup.went_to_overtime(game)))
	if lines.is_empty():
		return
	_results.add_child(heading(&"SEASON_RESULTS"))
	lines.reverse()
	for i: int in lines.size():
		if i < _RESULTS_SHOWN:
			_results.add_child(lines[i])
		else:
			lines[i].free()


# `clubs` and `goals` are the home side's and then the visitors'.
func _result_line(nth: int, club: int, clubs: Array[int], goals: Array[int],
		overtime: bool) -> PanelContainer:
	var at_home: bool = clubs[0] == club
	var mine: int = goals[0 if at_home else 1]
	var theirs: int = goals[1 if at_home else 0]
	var opponent: int = clubs[1 if at_home else 0]
	var made: PanelContainer = plate(_ROW_PX)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	made.add_child(row)
	var ink: Color = MenuStyle.TEXT_BODY if mine > theirs else MenuStyle.TEXT_DIM
	var number: Label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	number.text = str(nth)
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
	if overtime:
		score.text = TournamentCopy.t(&"SEASON_SCORE_OT") % score.text
	row.add_child(score)
	return made


# The last round's other games. The playoffs' are the bracket's to show.
func _show_around(season: SeasonState) -> void:
	empty(_around)
	var played: int = SeasonRules.rounds_played(season)
	if played == 0 or not season.playoff_stats.lines.is_empty():
		return
	_around.add_child(heading(&"SEASON_AROUND"))
	var first: int = (played - 1) * season.games_a_round()
	for game: int in range(first, first + season.games_a_round()):
		if game != SeasonRules.game_of(season, season.cup.player_club, played - 1):
			_around.add_child(_score_line(season, game))


func _score_line(season: SeasonState, game: int) -> PanelContainer:
	var made: PanelContainer = plate(34.0, MenuStyle.PANEL_BG)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	made.add_child(row)
	var home_won: bool = season.home_score(game) > season.away_score(game)
	_add_scored(row, SeasonRules.away_club(season, game), season.away_score(game), not home_won)
	_add_scored(row, SeasonRules.home_club(season, game), season.home_score(game), home_won)
	var overtime: Label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	overtime.custom_minimum_size.x = 26.0
	overtime.text = (TournamentCopy.t(&"SEASON_SCORE_OT") % "").strip_edges() \
			if season.went_to_overtime(game) else ""
	row.add_child(overtime)
	return made


static func _add_scored(row: HBoxContainer, club: int, goals: int, won: bool) -> void:
	var ink: Color = MenuStyle.TEXT_BODY if won else MenuStyle.TEXT_DIM
	row.add_child(ClubCrest.new(24.0, club))
	var who: Label = LobbyRosterRow.label(17, ink, MenuStyle.display_font_spaced())
	who.text = TeamColorRegistry.get_preset_abbr(club)
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(who)
	var score: Label = LobbyRosterRow.label(20, ink, MenuStyle.DISPLAY_FONT)
	score.text = str(goals)
	score.custom_minimum_size.x = 32.0
	row.add_child(score)
