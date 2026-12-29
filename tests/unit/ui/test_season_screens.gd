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
	assert_eq(mode.back_text(), tr(&"SEASON_HOME"))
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
	assert_gte(mode.roster_key(), season.game_count(), "never a regular-season game's number")


func test_missing_the_playoffs_keeps_the_last_game_up() -> void:
	var season: SeasonState = _season(11, false)
	var mode: LobbySeasonMode = _mode(season)
	assert_true(mode.is_over())
	var last: int = SeasonRules.last_player_game(season)
	assert_eq(mode.home_club(), SeasonRules.home_club(season, last))
	assert_eq(mode.away_club(), SeasonRules.away_club(season, last))


func _hub(season: SeasonState) -> SeasonHub:
	SeasonStatRules.catch_up(season)
	var hub := SeasonHub.new()
	add_child_autofree(hub)
	hub.open(season)
	return hub


func test_every_page_fits_the_screen_at_every_stage() -> void:
	for season: SeasonState in [_season(0, true), _season(10, true), _season(11, true),
			_season(11, false), _season(44, true, 44)]:
		season.cup.rule_set = GameRules.RuleSet.NHL
		season.cup.team_size = 5
		var hub: SeasonHub = _hub(season)
		for tab: int in SeasonHub.Tab.size():
			hub.pick_tab(tab as SeasonHub.Tab)
			await wait_process_frames(2)
			var needed: Vector2 = (hub.get("_banner") as Control).get_parent_control() \
					.get_combined_minimum_size()
			assert_lte(needed.x, 1920.0, "tab %d" % tab)
			assert_lte(needed.y, 1080.0, "tab %d" % tab)
		hub.close()


func test_the_playoffs_have_a_tab_once_they_are_drawn() -> void:
	for season: SeasonState in [_season(3, true), _season(11, true)]:
		var tabs: MenuTabs = _hub(season).get("_tabs")
		assert_eq(tabs.button(SeasonHub.Tab.PLAYOFFS).visible,
				not season.cup.clubs_by_seed.is_empty())


func test_a_playoff_game_is_the_latest_result() -> void:
	var season: SeasonState = _season(11, true)
	var game: int = TournamentRules.player_game(season.cup)
	assert_true(TournamentRules.record(season.cup, game, 6, 5, false))
	var page := SeasonHomePage.new()
	add_child_autofree(page)
	page.show_season(season)
	var results: VBoxContainer = page.get("_results")
	assert_eq(results.get_child_count(), 1 + SeasonHomePage._RESULTS_SHOWN)
	var newest: Node = results.get_child(1).get_child(0)
	assert_eq((newest.get_child(0) as Label).text, "12")
	assert_string_contains((newest.get_child(3) as Label).text, "6-5")


func test_back_goes_home_and_then_out() -> void:
	var hub: SeasonHub = _hub(_season(3, true))
	watch_signals(hub)
	hub.pick_tab(SeasonHub.Tab.STATS)
	var back := InputEventAction.new()
	back.action = &"ui_cancel"
	back.pressed = true
	hub._unhandled_input(back)
	assert_eq(hub.get("_active"), SeasonHub.Tab.HOME)
	assert_signal_not_emitted(hub, "leave_pressed")
	hub._unhandled_input(back)
	assert_signal_emitted(hub, "leave_pressed")


func test_the_home_button_is_the_lobbys() -> void:
	var mode: LobbySeasonMode = _mode(_season(3, true))
	watch_signals(mode)
	var hub: SeasonHub = mode.get("_hub")
	var button: Button = hub.get("_main_btn")
	button.pressed.emit()
	assert_signal_emitted(mode, "main_pressed")
	mode.show_main("Start", false, true)
	assert_true(button.disabled, "it waits for the guests as the lobby's does")
	assert_true(mode.go_back(null), "the lobby's way back is the season's home")
	assert_true(hub.visible)


func _table(kind: SeasonStatLine.Kind, columns: Array[SeasonStatTable.Column],
		by: SeasonStatTable.Column) -> SeasonStatTable:
	var season: SeasonState = _season(6, true)
	SeasonStatRules.catch_up(season)
	var table := SeasonStatTable.new()
	add_child_autofree(table)
	table.show_lines(season.stats.of_kind(kind), columns, by, _PLAYER_CLUB)
	return table


# What a table's rows show in their last column, top to bottom.
func _last_column(table: SeasonStatTable) -> Array[float]:
	var shown: Array[float] = []
	for plate: Node in (table.get("_rows") as Node).get_children():
		var row: Node = plate.get_child(0)
		shown.append((row.get_child(-1) as Label).text.to_float())
	return shown


func test_a_heading_sorts_its_column_and_then_turns_it_round() -> void:
	var table: SeasonStatTable = _table(SeasonStatLine.Kind.SKATER,
			[SeasonStatTable.Column.GOALS, SeasonStatTable.Column.POINTS],
			SeasonStatTable.Column.POINTS)
	var best_first: Array[float] = _last_column(table)
	var sorted: Array[float] = best_first.duplicate()
	sorted.sort()
	sorted.reverse()
	assert_gt(best_first.size(), 20)
	assert_eq(best_first, sorted)
	table.heading(SeasonStatTable.Column.POINTS).pressed.emit()
	sorted.reverse()
	assert_eq(_last_column(table), sorted)


func test_the_best_goals_against_is_the_lowest() -> void:
	var shown: Array[float] = _last_column(_table(SeasonStatLine.Kind.GOALIE,
			[SeasonStatTable.Column.GOALS_AGAINST], SeasonStatTable.Column.GOALS_AGAINST))
	assert_lte(shown[0], shown[-1])


func test_every_column_has_a_heading_and_a_number() -> void:
	var line := SeasonStatLine.new()
	for column: SeasonStatTable.Column in SeasonStatTable.Column.values():
		var key: StringName = SeasonStatTable._KEYS[column]
		assert_ne(tr(key), String(key))
		assert_ne(SeasonStatTable.text_of(line, column), "")


func test_a_save_percentage_reads_as_hockey_writes_it() -> void:
	var goalie := SeasonStatLine.new(SeasonStatLine.Kind.GOALIE)
	goalie.add(SeasonStatLine.Stat.SHOTS_AGAINST, 1000)
	assert_eq(SeasonStatTable.text_of(goalie, SeasonStatTable.Column.SAVE_SHARE), "1.000")
	goalie.add(SeasonStatLine.Stat.GOALS_AGAINST, 88)
	assert_eq(SeasonStatTable.text_of(goalie, SeasonStatTable.Column.SAVE_SHARE), ".912")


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
