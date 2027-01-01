extends GutTest

# A joiner was not there for the goals already scored. The host sends the stats
# as he joins, which is seconds before he has a match to put them in, so they
# wait for it and then put the score up.

const GAME_MANAGER: GDScript = preload("res://Scripts/game/game_manager.gd")
const PLAYER: int = 10002

var _game: Node = null
var _pending: Array = []
var _was_swapping: bool = false


func before_each() -> void:
	_pending = NetworkManager.pending_join_stats
	_was_swapping = NetworkManager.scene_swap_pending
	NetworkManager.pending_join_stats = []
	NetworkManager.scene_swap_pending = false
	_game = autofree(GAME_MANAGER.new())
	watch_signals(_game)


func after_each() -> void:
	NetworkManager.pending_join_stats = _pending
	NetworkManager.scene_swap_pending = _was_swapping


func _build_match(game: Node) -> void:
	var registry := PlayerRegistry.new()
	var team := Team.new()
	team.team_id = 0
	var record := PlayerRecord.new(PLAYER, 0, false, team)
	record.stats = PlayerStats.new()
	registry._players[PLAYER] = record
	var state := GameStateMachine.new()
	var codec := WorldStateCodec.new()
	codec.setup(registry, state, Callable(), Callable(), Callable(), null)
	game.set("_registry", registry)
	game.set("_state_machine", state)
	game.set("_codec", codec)


# The host's stats `home`-`away` up, two periods in.
func _stats(home: int, away: int) -> Array:
	var host: Node = autofree(GAME_MANAGER.new())
	_build_match(host)
	var state: GameStateMachine = host.get("_state_machine")
	state.period_scores[0][0] = home - 1
	state.period_scores[0][1] = 1
	state.period_scores[1][1] = away
	(host.get("_registry") as PlayerRegistry).get_record(PLAYER).stats.goals = home
	return (host.get("_codec") as WorldStateCodec).encode_stats()


func test_stats_that_beat_the_match_wait_for_it() -> void:
	_game.call("_on_stats_received", _stats(2, 1))
	_game.call("_on_stats_received", _stats(3, 1))
	assert_signal_not_emitted(_game, "score_changed")
	_build_match(_game)
	_game.call("_apply_pending_stats")
	assert_signal_emitted_with_parameters(_game, "score_changed", [3, 1])
	assert_eq((_game.get("_registry") as PlayerRegistry).get_record(PLAYER).stats.goals, 3)
	assert_true(NetworkManager.pending_join_stats.is_empty(), "spent")


func test_stats_are_not_put_in_the_match_being_left() -> void:
	_build_match(_game)
	NetworkManager.scene_swap_pending = true
	_game.call("_on_stats_received", _stats(2, 1))
	assert_signal_not_emitted(_game, "score_changed")
	assert_false(NetworkManager.pending_join_stats.is_empty(), "kept for the one he joins")


func test_only_the_first_stats_put_the_score_up() -> void:
	_build_match(_game)
	_game.call("_on_stats_received", _stats(2, 1))
	_game.call("_on_stats_received", _stats(3, 1))
	assert_signal_emit_count(_game, "score_changed", 1)
