extends GutTest

# OpenGame: a game's row on the Open Games screen, as its host writes it on the
# Steam lobby and a stranger reads it back.


func _mid_game() -> OpenGame:
	var game := OpenGame.new()
	game.team_size = 5
	game.rule_set = GameRules.RuleSet.ARCADE
	game.num_periods = 2
	game.period_duration = 420.0
	game.bot_difficulty = BotSkillProfile.Difficulty.HARD
	game.stage = OpenGame.Stage.PLAYING
	game.period = 3
	game.home_score = 4
	game.away_score = 1
	game.humans = 6
	game.open_seats = 2
	game.watch_seats = 3
	game.side_seats = [0, 2]
	game.goes_on = true
	return game


func test_a_reader_gets_what_the_host_wrote() -> void:
	var written: OpenGame = _mid_game()
	var read: OpenGame = OpenGame.from_text(written.to_text())
	for property: Dictionary in written.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			assert_eq(read.get(property.name), written.get(property.name), property.name)


func test_a_default_listing_reads_back() -> void:
	assert_not_null(OpenGame.from_text(OpenGame.new().to_text()))


func test_what_no_host_would_write_is_no_listing() -> void:
	for text: String in ["", "x", "[]", "{}", "7"]:
		assert_null(OpenGame.from_text(text), text)
	var good: Dictionary = JSON.parse_string(_mid_game().to_text())
	for key: String in good:
		for bad: Variant in [null, -1, 1e12, "3", [], {}]:
			var d: Dictionary = good.duplicate(true)
			d[key] = bad
			assert_null(OpenGame.from_text(JSON.stringify(d)), "%s: %s" % [key, bad])
	good["size"] = 4
	assert_null(OpenGame.from_text(JSON.stringify(good)), "there is no 4v4")


func test_a_name_stays_on_one_line() -> void:
	assert_eq(OpenGame.clean_name(" Jo's\ngame\t"), "Jo's game")
	assert_eq(OpenGame.clean_name("x".repeat(500)).length(), 48)


func _listed(id: int, open: int, watch: int, humans: int, ping: int) -> OpenGame:
	var game := OpenGame.new()
	game.lobby_id = id
	game.open_seats = open
	game.watch_seats = watch
	game.humans = humans
	game.ping_ms = ping
	return game


func test_the_games_to_play_in_come_first_then_the_fullest_then_the_nearest() -> void:
	var games: Array[OpenGame] = [
		_listed(6, 0, 0, 6, 10), _listed(5, 0, 2, 6, 10),
		_listed(4, 3, 4, 2, OpenGame.UNKNOWN_PING), _listed(3, 3, 4, 2, 90),
		_listed(2, 3, 4, 2, 30), _listed(1, 1, 4, 5, 200),
	]
	games.sort_custom(OpenGame.comes_before)
	assert_eq(games.map(func(g: OpenGame) -> int: return g.lobby_id), [1, 2, 3, 4, 5, 6])


func test_only_our_own_servers_and_players_can_be_joined_by_address() -> void:
	assert_eq(OpenGame.game_address("a1b2c3d4e5f6.pr.edgegap.net:30123"),
			"a1b2c3d4e5f6.pr.edgegap.net:30123")
	for raw: String in ["", "10.0.0.1:24600", "evil.com:80", "a.edgegap.net.evil.com:80",
			"steam:", "steam:1", "steam:76561197960265729:80", "steam:76561197960265729\n",
			"edgegap.net:80", "a.edgegap.net", "a.edgegap.net:80:81", "a.edgegap.net:80\n"]:
		assert_eq(OpenGame.game_address(raw), "", raw)


func test_a_player_is_an_address_of_his_own() -> void:
	const PLAYER: int = 76561197960265729
	var address: String = OpenGame.player_address(PLAYER)
	assert_eq(OpenGame.game_address(address), address)
	assert_eq(OpenGame.player_at(address), PLAYER)
	assert_eq(OpenGame.player_at("a1b2c3d4e5f6.pr.edgegap.net:30123"), 0)
	assert_eq(OpenGame.player_address(0), "", "no Steam")
