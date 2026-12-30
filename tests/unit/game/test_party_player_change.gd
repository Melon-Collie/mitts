extends GutTest

# Changing your player while a party is together: open in free play, shut in a
# game, and only ever your own. stage-net.sh party holds the two machines' sides.

const _FRIEND: int = 77
const _MAPS: Array[String] = ["_peer_names", "_peer_numbers", "_peer_handedness",
		"_peer_attributes", "_peer_skin_tones", "_peer_tape_codes", "_peer_gear_styles",
		"_peer_titles", "_peer_poses", "_peer_positions"]
const _FIELDS: Array[String] = ["is_host", "is_offline_mode", "is_free_play_mode",
		"game_initiated"]

var _saved: Dictionary = {}
var _saved_peer: MultiplayerPeer = null


func before_each() -> void:
	for field: String in _FIELDS:
		_saved[field] = NetworkManager.get(field)
	for map: String in _MAPS:
		_saved[map] = (NetworkManager.get(map) as Dictionary).duplicate()
	_saved_peer = NetworkManager.multiplayer.multiplayer_peer
	NetworkManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	NetworkManager._invalidate_peer_cache()
	NetworkManager.is_host = true
	NetworkManager.is_offline_mode = false
	NetworkManager.game_initiated = true
	NetworkManager.is_free_play_mode = true
	NetworkManager.hold_look(_FRIEND, _look("Old", 8))
	watch_signals(NetworkManager)


func after_each() -> void:
	NetworkManager.multiplayer.multiplayer_peer = _saved_peer
	NetworkManager._invalidate_peer_cache()
	for field: String in _saved:
		NetworkManager.set(field, _saved[field])


func _look(player_name: String, number: int) -> PlayerLook:
	var look := PlayerLook.new()
	look.player_name = player_name
	look.jersey_number = number
	return look


func _ask(peer_id: int, player_name: String, number: int) -> void:
	NetworkManager._take_look(peer_id, player_name, "", _look(player_name, number).picks(), 3)


func test_a_friend_may_change_in_free_play() -> void:
	assert_false(NetworkManager.is_in_online_match(), "a party is not a match")
	_ask(_FRIEND, "New", 44)
	assert_eq(NetworkManager.held_look(_FRIEND).player_name, "New")
	assert_eq(NetworkManager.held_look(_FRIEND).jersey_number, 44)
	assert_eq(NetworkManager.get_peer_position(_FRIEND), 3)
	assert_signal_emitted_with_parameters(NetworkManager, "player_look_changed", [_FRIEND])


func test_nobody_changes_in_a_game() -> void:
	NetworkManager.is_free_play_mode = false
	assert_true(NetworkManager.is_in_online_match())
	_ask(_FRIEND, "New", 44)
	assert_eq(NetworkManager.held_look(_FRIEND).player_name, "Old")
	assert_signal_not_emitted(NetworkManager, "player_look_changed")


func test_a_stranger_changes_nothing() -> void:
	_ask(_FRIEND + 1, "New", 44)
	assert_eq(NetworkManager.get_peer_name(_FRIEND + 1), "Player")


func test_a_name_is_held_to_the_joining_rules() -> void:
	_ask(_FRIEND, "<b>", 44)
	assert_eq(NetworkManager.held_look(_FRIEND).player_name, "Player")
