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
	assert_eq(mode.start_text(), tr(&"SEASON_PLAY_GAME") % 4)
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
	assert_eq(mode.start_text(), tr(&"SEASON_PLAY_ROUND") % TournamentCopy.round_name(0))
	assert_gte(mode.roster_key(), season.game_count(), "never a regular-season game's number")


func test_missing_the_playoffs_keeps_the_last_game_up() -> void:
	var season: SeasonState = _season(11, false)
	var mode: LobbySeasonMode = _mode(season)
	assert_true(mode.is_over())
	assert_eq(mode.start_text(), tr(&"TOURNAMENT_FINISH"))
	var last: int = SeasonRules.last_player_game(season)
	assert_eq(mode.home_club(), SeasonRules.home_club(season, last))
	assert_eq(mode.away_club(), SeasonRules.away_club(season, last))


func _hub(season: SeasonState) -> SeasonHub:
	var hub := SeasonHub.new(season, SeasonStatLine.OWNER_KEY, Control.new())
	add_child_autofree(hub)
	hub.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return hub


func test_every_page_fits_its_screen_at_every_stage() -> void:
	var was: String = TranslationServer.get_locale()
	for locale: String in ["en", "es"]:
		TranslationServer.set_locale(locale)
		for season: SeasonState in [_season(0, true), _season(10, true), _season(11, true),
				_season(11, false), _season(44, true, 44)]:
			var hub: SeasonHub = _hub(season)
			for page: SeasonHub.Page in SeasonHub.Page.values():
				if not (hub.get("_pages") as Array).has(page):
					continue
				hub.open(page)
				await wait_process_frames(2)
				var needed: Vector2 = hub.get_combined_minimum_size()
				var where: String = "%s, page %d, %d played" % [locale, page,
						SeasonRules.rounds_played(season)]
				assert_lte(needed.x, 1920.0, where)
				# The lobby's bar is under it.
				assert_lte(needed.y, 1080.0 - 92.0, where)
			hub.hide()
	TranslationServer.set_locale(was)


func test_the_bracket_is_a_tab_once_there_is_one() -> void:
	assert_does_not_have(_hub(_season(3, true)).get("_pages"), SeasonHub.Page.BRACKET)
	assert_has(_hub(_season(11, true)).get("_pages"), SeasonHub.Page.BRACKET)


func test_only_the_lineup_tab_shows_the_rosters() -> void:
	var rosters := Control.new()
	var hub := SeasonHub.new(_season(3, true), SeasonStatLine.OWNER_KEY, rosters)
	add_child_autofree(hub)
	assert_false(rosters.visible, "a season opens on its home")
	hub.open(SeasonHub.Page.LINEUP)
	assert_true(rosters.visible)


func test_back_goes_home_before_it_leaves() -> void:
	var hub: SeasonHub = _hub(_season(3, true))
	hub.open(SeasonHub.Page.STATS)
	var back := InputEventAction.new()
	back.action = &"ui_cancel"
	back.pressed = true
	hub._unhandled_input(back)
	assert_eq(hub.get("_page"), SeasonHub.Page.HOME)


func test_the_stats_are_listed_by_the_column_picked() -> void:
	var season: SeasonState = _season(10, true)
	var page := SeasonStatsPage.new(season, SeasonStatLine.OWNER_KEY)
	add_child_autofree(page)
	page.show_view(SeasonStatsPage.View.GOALIES)
	page.call("_on_column_picked",
			SeasonStatRules.GOALIE_COLUMNS.find(SeasonStatRules.Column.SAVES))
	var leader: SeasonStatLine = SeasonStatRules.ranked(season.stats.goalies(),
			SeasonStatRules.Column.SAVES)[0]
	var first: LeagueTableLine = (page.get("_lines") as Control).get_child(0)
	assert_eq((first.get("_name") as Label).text, leader.player_name)


func test_every_stat_has_a_name() -> void:
	for column: SeasonStatRules.Column in SeasonStatRules.Column.values():
		assert_eq(SeasonCopy.stat_name(column).find("SEASON_"), -1, SeasonCopy.stat_name(column))


func test_the_schedule_and_results_agree_with_the_table() -> void:
	var season: SeasonState = _season(11, true)
	assert_eq(SeasonSchedule.player_games(season).size(), 12, "and the quarterfinal")
	assert_true(SeasonSchedule.next_game(season).in_playoffs)
	assert_eq(SeasonSchedule.latest_results(season, 6).size(), 6)
	assert_eq(SeasonSchedule.latest_results(season, 1)[0].round_index, 10, "newest first")
	assert_eq(SeasonSchedule.around_the_league(season).size(), 5)
	assert_true(SeasonSchedule.around_the_league(_season(0, true)).is_empty())
	assert_null(SeasonSchedule.next_game(_season(11, false)))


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


func test_a_game_is_watched_from_its_line_on_the_schedule() -> void:
	var id: String = "test-season-replay"
	var path: String = ReplayFileIndex.path_of(id)
	DirAccess.make_dir_recursive_absolute(ReplayFileIndex.REPLAY_DIR)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_buffer(ReplayFileWriter.MAGIC)
	file.store_8(ReplayFileWriter.FORMAT_VERSION)
	file.close()
	var season: SeasonState = _season(2, true)
	season.set_game_id(SeasonRules.last_player_game(season), id)
	season.set_game_id(SeasonRules.game_of(season, _PLAYER_CLUB, 0), "test-season-purged")
	var hub: SeasonHub = _hub(season)
	DirAccess.remove_absolute(path)
	watch_signals(hub)
	var buttons: Dictionary = (hub.get("_schedule") as SeasonSchedulePage).get("_watch_buttons")
	assert_eq(buttons.keys(), [path], "only the game whose replay is there")
	var watch: Button = buttons[path]
	watch.pressed.emit()
	assert_signal_emitted_with_parameters(hub, "watch_pressed", [path])
	hub.offer_replays(false)
	assert_true(watch.disabled)
	hub.open_on_replay(path)
	assert_eq(hub.get("_page"), SeasonHub.Page.SCHEDULE)
