extends GutTest

# ENet's own habit of dropping unreliable packets after a delay, which a server turns off
# at both ends of every connection.

const PORT: int = 24931

var _server: ENetMultiplayerPeer = null
var _player: ENetMultiplayerPeer = null


func before_each() -> void:
	_server = ENetMultiplayerPeer.new()
	_player = ENetMultiplayerPeer.new()
	assert_eq(_server.create_server(PORT), OK)
	assert_eq(_player.create_client("127.0.0.1", PORT), OK)


func after_each() -> void:
	_player.close()
	_server.close()


func _until(done: Callable) -> void:
	for i: int in 200:
		_server.poll()
		_player.poll()
		if done.call():
			return
		OS.delay_msec(5)


func _connected() -> bool:
	return _player.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED \
			and not _server.host.get_peers().is_empty()


static func _drops_per_late_answer(connection: ENetPacketPeer) -> int:
	return int(connection.get_statistic(ENetPacketPeer.PEER_PACKET_THROTTLE_DECELERATION))


func test_neither_end_drops_a_packet_for_being_late() -> void:
	_server.peer_connected.connect(func(id: int) -> void:
		DedicatedServer.send_everything(_server.get_peer(id)))
	_until(_connected)
	assert_true(_connected(), "joined")
	var from_server: ENetPacketPeer = _server.host.get_peers()[0]
	var from_player: ENetPacketPeer = _player.get_peer(1)
	assert_gt(_drops_per_late_answer(from_player), 0, "ENet's default, until the server's word is in")
	_until(func() -> bool: return _drops_per_late_answer(from_player) == 0)
	assert_eq(_drops_per_late_answer(from_server), 0, "snapshots")
	assert_eq(_drops_per_late_answer(from_player), 0, "inputs")
