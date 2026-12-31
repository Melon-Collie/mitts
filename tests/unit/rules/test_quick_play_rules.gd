extends GutTest

# QuickPlayRules: which open game Quick Play joins.

const SERVER: String = "a.pr.edgegap.net:30000"


# A 3v3 in its first period with a seat for two on either side.
func _game(humans: int = 2, ping: int = 40) -> OpenGame:
	var game := OpenGame.new()
	game.stage = OpenGame.Stage.PLAYING
	game.rule_set = GameRules.RuleSet.NHL
	game.humans = humans
	game.ping_ms = ping
	game.open_seats = 4
	game.side_seats = [2, 2]
	return game


func test_the_fullest_game_then_the_nearest() -> void:
	var near: OpenGame = _game(2, 20)
	var far: OpenGame = _game(2, 90)
	var full: OpenGame = _game(3, 100)
	assert_eq(QuickPlayRules.pick([far, near], 1, 3), near)
	assert_eq(QuickPlayRules.pick([far, near, full], 1, 3), full)
	assert_null(QuickPlayRules.pick([], 1, 3))


func test_the_size_asked_for_or_any() -> void:
	assert_false(QuickPlayRules.fits(_game(), 1, 5))
	assert_true(QuickPlayRules.fits(_game(), 1, QuickPlayRules.ANY_SIZE))


func test_the_party_has_to_fit_on_one_side() -> void:
	assert_true(QuickPlayRules.fits(_game(), 2, 3))
	assert_false(QuickPlayRules.fits(_game(), 3, 3), "there are four seats, two a side")


func test_not_a_lobby_nor_a_game_nearly_over() -> void:
	var game: OpenGame = _game()
	game.period = 2
	assert_true(QuickPlayRules.fits(game, 1, 3))
	for period: int in [3, 4]:
		game.period = period
		game.goes_on = false
		assert_false(QuickPlayRules.fits(game, 1, 3))
		game.goes_on = true
		assert_true(QuickPlayRules.fits(game, 1, 3), "the next one follows")
	game = _game()
	game.stage = OpenGame.Stage.LOBBY
	assert_false(QuickPlayRules.fits(game, 1, 3))


func test_a_game_that_is_over_only_if_the_next_one_follows() -> void:
	var game: OpenGame = _game()
	game.stage = OpenGame.Stage.OVER
	game.period = 3
	assert_false(QuickPlayRules.fits(game, 1, 3))
	game.goes_on = true
	assert_true(QuickPlayRules.fits(game, 1, 3))


func test_nhl_rules_and_a_decent_ping() -> void:
	assert_false(QuickPlayRules.fits(_game(2, 121), 1, 3))
	assert_true(QuickPlayRules.fits(_game(2, OpenGame.UNKNOWN_PING), 1, 3))
	var arcade: OpenGame = _game()
	arcade.rule_set = GameRules.RuleSet.ARCADE
	assert_false(QuickPlayRules.fits(arcade, 1, 3))


func test_not_a_server_that_just_turned_them_away() -> void:
	var game: OpenGame = _game()
	game.server = SERVER
	assert_eq(QuickPlayRules.pick([game], 1, 3), game)
	assert_null(QuickPlayRules.pick([game], 1, 3, [SERVER]))
	assert_not_null(QuickPlayRules.pick([game, _game(1)], 1, 3, [SERVER]))
