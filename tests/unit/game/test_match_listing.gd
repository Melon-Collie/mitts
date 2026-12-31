extends GutTest

# MatchListing: what a match under way says of itself on the Open Games screen.

var _state: GameStateMachine = null
var _watching: int = 0
var _drop_ins: DropInSeats = null


func before_each() -> void:
	_watching = 0
	_drop_ins = null
	_state = GameStateMachine.new()
	_state.apply_config(3, 240.0, true, 240.0, GameRules.RuleSet.NHL, 3)


func _listing() -> OpenGame:
	var registry: PlayerRegistry = PlayerRegistry.new()
	return MatchListing.new(_state, registry, BotSkillProfile.Difficulty.HARD,
			func() -> int: return _watching, _drop_ins).listing()


func test_a_bot_is_not_counted_as_a_player() -> void:
	_state.register_remote_assigned_player(1, 0, 0)
	_state.register_remote_assigned_player(77, 0, 1)
	_state.register_remote_assigned_player(NetworkManager.BOT_ID_BASE, 1, 0)
	var game: OpenGame = _listing()
	assert_eq(game.humans, 2)
	assert_eq(game.open_seats, 0, "nobody can join this one")


func test_it_says_how_many_could_join_on_each_side() -> void:
	_drop_ins = DropInSeats.new(_state, DropInSeats.BOTH_SIDES, false)
	_state.register_remote_assigned_player(1, 0, 0)
	_state.register_remote_assigned_player(NetworkManager.BOT_ID_BASE, 1, 0)
	var game: OpenGame = _listing()
	assert_eq(game.open_seats, 5)
	assert_eq(game.side_seats, [2, 3] as Array[int])
	assert_not_null(OpenGame.from_text(game.to_text()))


func test_the_gallery_counts_down() -> void:
	_watching = GameRules.MAX_SPECTATORS
	assert_false(_listing().can_watch())


func test_it_says_how_the_match_stands() -> void:
	_state.scores = [2, 5]
	_state.current_period = 2
	var game: OpenGame = _listing()
	assert_eq(game.stage, OpenGame.Stage.PLAYING)
	assert_eq([game.period, game.home_score, game.away_score], [2, 2, 5])
	assert_eq(game.bot_difficulty, BotSkillProfile.Difficulty.HARD)
	assert_not_null(OpenGame.from_text(game.to_text()), "a reader accepts it")
	_state.current_phase = GamePhase.Phase.GAME_OVER
	assert_eq(_listing().stage, OpenGame.Stage.OVER)
