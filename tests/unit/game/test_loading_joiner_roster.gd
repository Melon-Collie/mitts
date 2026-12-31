extends GutTest

# A joiner is sent the roster and then loads, for seconds. Whoever leaves in that
# time (a bot giving up its seat, for one) leaves what is waiting for him too, or
# he builds a skater nobody will ever move.

const GAME_MANAGER: GDScript = preload("res://Scripts/game/game_manager.gd")
const GONE: int = 10002
const STAYS: int = 10003

var _pending_join: Array = []


func before_each() -> void:
	_pending_join = NetworkManager.pending_join_players


func after_each() -> void:
	NetworkManager.pending_join_players = _pending_join


func test_somebody_who_left_is_not_built_from_the_roster() -> void:
	var game: Node = autofree(GAME_MANAGER.new())
	game.set("_pending_existing_players", [[GONE], [STAYS]])
	NetworkManager.pending_join_players = [[GONE], [STAYS]]
	var spawns: Array[Array] = [[GONE], [STAYS]]
	game.set("_pending_remote_spawns", spawns)
	game.call("on_player_disconnected", GONE)
	assert_eq(game.get("_pending_existing_players"), [[STAYS]])
	assert_eq(NetworkManager.pending_join_players, [[STAYS]])
	assert_eq(game.get("_pending_remote_spawns"), [[STAYS]])
