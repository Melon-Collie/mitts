extends Node

# The work behind tools/net_pair.gd: a host and a client, each its own process,
# joined over ENet on loopback (NetworkManager.attach_host_transport /
# start_client_transport) and played through a 1v1 with a bot apiece. The
# client's skater is driven by a script (LocalController.input_source) through
# the real prediction path. Each side prints where it has the client's skater at
# the end, as JSON on a `[net-pair]` line, which stage-net.sh compares.

const _TIMEOUT_FRAMES: int = 20000
const _LOG: String = "[net-pair] %s"
const _LOBBY_GRACE_S: float = 4.0
const _LIVE_FRAMES: int = 30

var _role: String = ""


func begin(role: String, port: int, seconds: float) -> void:
	_role = role
	if role == "host":
		await _host(port, seconds)
	else:
		await _client(port, seconds)
	get_tree().quit()


func _host(port: int, seconds: float) -> void:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = 3
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	if not await _until(func() -> bool: return _in_scene(Constants.SCENE_LOBBY)):
		return _fail("the lobby never loaded")
	await tree.process_frame
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, GameRules.MAX_CONNECTIONS)
	if err != OK:
		return _fail("could not listen on %d: %s" % [port, error_string(err)])
	NetworkManager.attach_host_transport(peer)
	print(_LOG % "listening")
	var joined: Array[int] = []
	NetworkManager.peer_joined.connect(func(id: int) -> void: joined.append(id))
	if not await _until(func() -> bool: return not joined.is_empty()):
		return _fail("no client joined")
	var client_id: int = joined[0]
	# The host cannot see the client's lobby load, and a client still loading
	# when the match starts joins it in progress, seconds behind.
	await tree.create_timer(_LOBBY_GRACE_S).timeout
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.call("_on_start_pressed")
	if not await _until(func() -> bool: return GameManager.get_players().has(client_id)):
		return _fail("the host never spawned the client")
	if not await _until_live():
		return _fail("the match never left the opening faceoff")
	print(_LOG % "live")
	var skater: Skater = GameManager.get_players()[client_id].skater
	var from: Vector3 = skater.global_position
	await _play(seconds)
	_report(skater, skater.global_position.distance_to(from))


func _client(port: int, seconds: float) -> void:
	var tree: SceneTree = get_tree()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client("127.0.0.1", port)
	if err != OK:
		return _fail("could not connect to %d: %s" % [port, error_string(err)])
	NetworkManager.lobby_roster_synced.connect(func(_roster: Array) -> void:
		tree.change_scene_to_file(Constants.SCENE_LOBBY), CONNECT_ONE_SHOT)
	NetworkManager.start_client_transport(peer)
	if not await _until(func() -> bool: return _in_scene(Constants.SCENE_HOCKEY) \
			and GameManager.get_local_player() != null and NetworkManager.is_clock_ready()):
		return _fail("the client never reached the match")
	if not await _until_live():
		return _fail("the match never went live")
	var local: PlayerRecord = GameManager.get_local_player()
	if local == null or not (local.controller is LocalController):
		return _fail("no local controller")
	var skater: Skater = local.skater
	var ahead: Vector3 = -skater.global_transform.basis.z
	(local.controller as LocalController).input_source = func() -> InputState:
		var input := InputState.new()
		input.move_vector = Vector2(ahead.x, ahead.z)
		input.mouse_world_pos = skater.global_position + ahead * 1.2
		return input
	print(_LOG % "live")
	var from: Vector3 = skater.global_position
	await _play(seconds)
	_report(skater, skater.global_position.distance_to(from))


func _report(skater: Skater, travelled: float) -> void:
	var p: Vector3 = skater.global_position
	var row: Dictionary = {
		"role": _role, "host_time": NetworkManager.estimated_host_time(),
		"x": p.x, "z": p.z, "vx": skater.velocity.x, "vz": skater.velocity.z,
		"rtt_ms": NetworkManager.get_latest_rtt_ms(),
	}
	row["travelled"] = travelled
	print(_LOG % JSON.stringify(row))


func _fail(why: String) -> void:
	print(_LOG % JSON.stringify({"role": _role, "error": why}))


# Movement unlocked and staying so: before a peer knows the phase it reads
# unlocked for a few frames.
func _until_live() -> bool:
	var unlocked: int = 0
	var waited: int = 0
	while unlocked < _LIVE_FRAMES:
		await get_tree().process_frame
		unlocked = unlocked + 1 if _in_scene(Constants.SCENE_HOCKEY) \
				and not GameManager.is_movement_locked() else 0
		waited += 1
		if waited > _TIMEOUT_FRAMES:
			return false
	return true


func _in_scene(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func _until(condition: Callable) -> bool:
	var waited: int = 0
	while not condition.call():
		await get_tree().process_frame
		waited += 1
		if waited > _TIMEOUT_FRAMES:
			return false
	return true


func _play(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _find_lobby(n: Node) -> LobbyManager:
	if n is LobbyManager:
		return n as LobbyManager
	for c: Node in n.get_children():
		var found: LobbyManager = _find_lobby(c)
		if found != null:
			return found
	return null
