extends GutTest

# A season's screens over real state: the lobby's season mode through all three
# of its phases, the table, the setup screen, and that every line of copy has the
# arguments it is given in both languages.

const _CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
const _PLAYER_CLUB: int = 4


func _season(games: int, win: bool, length: int = 11) -> SeasonState:
	var state := SeasonState.new()
	state.rng_seed = 9
	state.length = length
	state.cup.player_club = _PLAYER_CLUB
	state.clubs = SeasonRules.draw(9, _PLAYER_CLUB, _CLUBS)
	state.clear_results()
	for _i: int in games:
		var at_home: bool = SeasonRules.home_club(state, SeasonRules.player_game(state)) \
				== _PLAYER_CLUB
		assert_true(SeasonRules.record(state, 9 if at_home == win else 1,
				1 if at_home == win else 9, false))
	return state


func _mode(season: SeasonState) -> LobbySeasonMode:
	var mode: LobbySeasonMode = LobbySeasonMode.for_season(season)
	add_child_autofree(mode)
	return mode


func test_the_schedule_picks_the_regular_seasons_clubs() -> void:
	var season: SeasonState = _season(3, true)
	var mode: LobbySeasonMode = _mode(season)
	var game: int = SeasonRules.player_game(season)
	assert_eq(mode.home_club(), SeasonRules.home_club(season, game))
	assert_eq(mode.away_club(), SeasonRules.away_club(season, game))
	assert_false(mode.is_over())
	assert_true(mode.may_seat(mode.club_side()))
	assert_false(mode.may_seat(1 - mode.club_side()))
	assert_string_starts_with(mode.club_label(_PLAYER_CLUB), "#1 ")
	assert_eq(mode.boards().keys(), [&"SEASON_STANDINGS"])
	var config: Dictionary = {}
	mode.apply_to_config(config)
	assert_eq(config["home_color_slot"], mode.home_club())
	assert_true(config["ot_enabled"])


func test_the_bracket_takes_over_in_the_playoffs() -> void:
	var season: SeasonState = _season(11, true)
	var mode: LobbySeasonMode = _mode(season)
	assert_eq(mode.home_club(), _PLAYER_CLUB, "the first seed is at home")
	assert_eq(mode.away_club(), season.cup.clubs_by_seed[7])
	assert_false(mode.is_over())
	assert_eq(mode.header_text(), tr(&"PLAYOFFS_LOBBY_TITLE") % TournamentCopy.round_name(0))
	assert_has(mode.boards(), &"TOURNAMENT_BRACKET")
	assert_gte(mode.roster_key(), season.game_count(), "never a regular-season game's number")


func test_missing_the_playoffs_keeps_the_last_game_up() -> void:
	var season: SeasonState = _season(11, false)
	var mode: LobbySeasonMode = _mode(season)
	assert_true(mode.is_over())
	var last: int = SeasonRules.last_player_game(season)
	assert_eq(mode.home_club(), SeasonRules.home_club(season, last))
	assert_eq(mode.away_club(), SeasonRules.away_club(season, last))


func test_the_table_fits_its_screen_at_every_stage() -> void:
	var overlay := StandingsOverlay.new()
	add_child_autofree(overlay)
	for season: SeasonState in [_season(0, true), _season(10, true), _season(11, true),
			_season(11, false), _season(44, true, 44)]:
		overlay.open(season)
		await wait_process_frames(2)
		var column := (overlay.get("_banner") as Control).get_parent_control()
		var needed: Vector2 = column.get_combined_minimum_size()
		assert_lte(needed.x, 1920.0)
		assert_lte(needed.y, 1080.0)
	overlay.close()


func test_every_line_of_copy_takes_its_arguments_in_both_languages() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["en", "es"]:
		TranslationServer.set_locale(locale)
		for season: SeasonState in [_season(4, true), _season(11, true), _season(11, false)]:
			var lines: Array[String] = [SeasonCopy.status_line(season),
					SeasonCopy.outcome_line(season, SeasonRules.last_player_game(season)),
					SeasonCopy.intro_title(season, 0), SeasonCopy.playoff_intro_title(0),
					SeasonCopy.browser_note("7/22"), SeasonCopy.browser_note("1")]
			for line: String in lines:
				assert_ne(line, "")
				assert_eq(line.find("%"), -1, line)
				assert_eq(line.find("SEASON_"), -1, line)
	TranslationServer.set_locale(was)


func test_an_outcome_waits_for_its_result() -> void:
	var season: SeasonState = _season(4, true)
	assert_eq(SeasonCopy.outcome_line(season, SeasonRules.player_game(season)), "")


func test_the_browser_ignores_a_tag_it_cannot_read() -> void:
	for tag: String in ["", "x", "7/", "/22", "1/2/3"]:
		assert_eq(SeasonCopy.browser_note(tag), "")


func test_setup_hands_back_the_length_picked() -> void:
	var popup := SeasonSetupPopup.new()
	add_child_autofree(popup)
	popup.open()
	assert_eq(popup.length, SeasonRules.DEFAULT_LENGTH)
	for i: int in SeasonRules.LENGTHS.size():
		(popup.get("_lengths") as PickStrip).segment(i).pressed.emit()
		assert_eq(popup.length, SeasonRules.LENGTHS[i])
	(popup.get("_clubs") as ClubGrid).button(7).pressed.emit()
	watch_signals(popup)
	(popup.get("_start_btn") as Button).pressed.emit()
	var draft: TournamentState = get_signal_parameters(popup, "start_pressed")[0]
	assert_eq(draft.player_club, 7)
	popup.open()
	assert_eq(popup.length, SeasonRules.DEFAULT_LENGTH)


func test_the_setup_fits_the_screen() -> void:
	var popup := SeasonSetupPopup.new()
	add_child_autofree(popup)
	popup.open()
	await wait_process_frames(2)
	var needed: Vector2 = (popup.get("_banner") as Control).get_parent_control() \
			.get_combined_minimum_size()
	assert_lte(needed.x, 1920.0)
	assert_lte(needed.y, 1080.0)
