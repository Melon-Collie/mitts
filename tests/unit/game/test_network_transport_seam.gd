extends GutTest

# NetworkManager takes a transport from outside (attach_host_transport,
# start_client_transport) through the tails the Steam paths install theirs
# with. The loopback harness (tools/net_pair.gd) plays a match over them; this
# holds what each leaves NetworkManager in.

const PORT: int = 24611

var _was_host: bool = false
var _was_offline: bool = false
var _was_initiated: bool = false
var _was_peer: MultiplayerPeer = null


func before_each() -> void:
	_was_host = NetworkManager.is_host
	_was_offline = NetworkManager.is_offline_mode
	_was_initiated = NetworkManager.game_initiated
	_was_peer = NetworkManager.multiplayer.multiplayer_peer


func after_each() -> void:
	var peer: MultiplayerPeer = NetworkManager.multiplayer.multiplayer_peer
	if peer != _was_peer and peer != null:
		peer.close()
	NetworkManager.multiplayer.multiplayer_peer = _was_peer
	NetworkManager._invalidate_peer_cache()
	NetworkManager._connect_timer = -1.0
	NetworkManager.is_host = _was_host
	NetworkManager.is_offline_mode = _was_offline
	NetworkManager.game_initiated = _was_initiated


func test_a_host_transport_takes_the_session_online() -> void:
	NetworkManager.is_host = true
	NetworkManager.is_offline_mode = true
	var peer := ENetMultiplayerPeer.new()
	assert_eq(peer.create_server(PORT, 2), OK, "the control: loopback listens")
	watch_signals(NetworkManager)
	NetworkManager.attach_host_transport(peer)
	assert_eq(NetworkManager.multiplayer.multiplayer_peer, peer)
	assert_false(NetworkManager.is_offline_mode)
	assert_signal_emitted(NetworkManager, "host_lobby_ready")
	assert_eq(NetworkManager.local_peer_id(), 1, "the host is still peer 1")


func test_a_client_transport_starts_the_handshake_wait() -> void:
	var peer := ENetMultiplayerPeer.new()
	assert_eq(peer.create_client("127.0.0.1", PORT), OK)
	NetworkManager.start_client_transport(peer)
	assert_eq(NetworkManager.multiplayer.multiplayer_peer, peer)
	assert_false(NetworkManager.is_host)
	assert_true(NetworkManager.game_initiated)
	assert_eq(NetworkManager._connect_timer, 0.0, "the handshake timeout is armed")
