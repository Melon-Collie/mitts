extends GutTest

# The feed calls out whatever a player has beyond what it first saw him with. A
# client's record of somebody is blank until the host says what he has, and a
# player back from a dropped connection has a game's worth.

const PLAYER: int = 77

var _registry_before: PlayerRegistry = null
var _registry: PlayerRegistry = null
var _codec: WorldStateCodec = null
var _feed: HudStatFeed = null


func before_each() -> void:
	_registry_before = GameManager._registry
	_registry = PlayerRegistry.new()
	GameManager._registry = _registry
	_codec = WorldStateCodec.new()
	_codec.setup(_registry, GameStateMachine.new(), Callable(), Callable(), Callable(), null)
	_feed = HudStatFeed.new()
	watch_signals(_feed)


func after_each() -> void:
	GameManager._registry = _registry_before


func _spawn(awaits_stats: bool) -> PlayerRecord:
	var record := PlayerRecord.new(PLAYER, 0, false, null)
	record.awaits_stats = awaits_stats
	_registry._players[PLAYER] = record
	_feed.poll()
	return record


func _host_says(hits: int) -> void:
	var record: PlayerRecord = _registry.get_record(PLAYER)
	var mine: PlayerStats = record.stats
	record.stats = PlayerStats.new()
	record.stats.hits = hits
	var wire: Array = _codec.encode_stats()
	record.stats = mine
	_codec.decode_stats(wire)
	_feed.poll()


func test_what_he_came_back_with_is_not_news() -> void:
	_spawn(true)
	_host_says(3)
	assert_signal_not_emitted(_feed, "feed_event")
	_host_says(4)
	assert_signal_emit_count(_feed, "feed_event", 1, "his next one is")


func test_a_new_players_first_hit_is_news() -> void:
	_spawn(true)
	_host_says(0)
	_host_says(1)
	assert_signal_emit_count(_feed, "feed_event", 1)
