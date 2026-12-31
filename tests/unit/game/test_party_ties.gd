extends GutTest

# Who is in the party and who only came to its game, and whose lost connection the
# party looks for its leader after.

const LOBBY: int = 1234
const _FIELDS: Array[String] = ["is_host", "is_offline_mode", "is_free_play_mode",
		"pending_session_end_reason", "_peer_parties", "_peer_steam_ids", "_peer_ids_cache",
		"_peer_ids_cache_valid", "is_dedicated_server"]


class FakeLobby extends PartyTransport:
	var id: int = LOBBY

	func is_open() -> bool:
		return id != 0

	func party_id() -> int:
		return id


var _saved: Dictionary = {}
var _saved_transport: PartyTransport = null
var _saved_steam_id: int = 0
var _lobby: FakeLobby = null


func before_each() -> void:
	for field: String in _FIELDS:
		var value: Variant = NetworkManager.get(field)
		_saved[field] = value.duplicate() if value is Dictionary else value
	_saved_transport = GameManager.party.trip.transport
	_saved_steam_id = SteamManager.steam_id
	_lobby = FakeLobby.new()
	GameManager.party.trip.transport = _lobby


func after_each() -> void:
	GameManager.party.trip.transport = _saved_transport
	SteamManager.steam_id = _saved_steam_id
	for field: String in _saved:
		NetworkManager.set(field, _saved[field])


func _parties(by_peer: Dictionary[int, int]) -> void:
	NetworkManager.set("_peer_parties", by_peer)


func test_only_someone_from_another_party_or_alone_is_a_visitor() -> void:
	_parties({2: LOBBY, 3: 99, 4: 0})
	assert_false(GameManager.party.is_visitor(2), "from this lobby")
	assert_true(GameManager.party.is_visitor(3), "from his own")
	assert_true(GameManager.party.is_visitor(4), "alone")


func test_a_member_looks_for_his_leader_again() -> void:
	NetworkManager.is_host = false
	for reason: String in ["host_lost", "host_ended", ""]:
		NetworkManager.pending_session_end_reason = reason
		assert_true(GameManager.party.trip.answers_loss(), reason)


func test_a_player_who_was_put_out_does_not() -> void:
	NetworkManager.is_host = false
	NetworkManager.pending_session_end_reason = "kicked"
	assert_false(GameManager.party.trip.answers_loss())


func test_with_no_party_there_is_nobody_to_look_for() -> void:
	NetworkManager.is_host = false
	NetworkManager.pending_session_end_reason = "host_lost"
	_lobby.id = 0
	assert_false(GameManager.party.trip.answers_loss())


func test_the_host_names_everyone_there_and_a_server_only_its_players() -> void:
	SteamManager.steam_id = 7
	NetworkManager.is_host = true
	NetworkManager.set("_peer_steam_ids", {2: 8, 3: 9} as Dictionary[int, int])
	NetworkManager.is_dedicated_server = false
	assert_eq(Array(NetworkManager.steam_ids_here()), [8, 9, 7])
	NetworkManager.is_dedicated_server = true
	assert_eq(Array(NetworkManager.steam_ids_here()), [8, 9])
