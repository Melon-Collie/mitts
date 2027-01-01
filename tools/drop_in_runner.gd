extends Node

# The `drop-in` scenario of tools/net_pair.gd: the host is some way into a 3v3
# with bots in every other seat when the client joins it. The host whistles once
# he has loaded, which is when he takes a bot's seat; again once each of them has
# asked for another bot's, the client's across the ice; and again after he has hung
# up, which is when a bot takes his back. Each side prints who it has in which seat
# at every step, where it has the two players' skaters, the score on its scorebug,
# and the goals and shots in its box score. The host is 2-1 up before he joins.

const _LOG: String = "[net-pair] %s"
const _TIMEOUT_S: float = 30.0
const _SETTLE_S: float = 1.5

var _role: String = ""


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	NetworkSimManager.apply_preset(clampi(opts.latency as int, 0,
			NetworkSimManager.PRESETS.size() - 1))
	if role == "host":
		await _host(port)
	else:
		await _client(port)
	get_tree().quit()


func _host(port: int) -> void:
	PlayerPrefs.preferred_team_size = 3
	NetworkManager.start_offline()
	get_tree().change_scene_to_file(Constants.SCENE_LOBBY)
	if not await _until("the lobby", func() -> bool: return _in_scene(Constants.SCENE_LOBBY)):
		return
	await get_tree().process_frame
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, GameRules.MAX_CONNECTIONS)
	if err != OK:
		return _fail("could not listen on %d: %s" % [port, error_string(err)])
	NetworkManager.attach_host_transport(peer)
	var lobby: LobbyManager = get_tree().current_scene as LobbyManager
	lobby.set("_rule_set", GameRules.RuleSet.OFF)
	lobby.call("_fill_open_slots_with_bots")
	lobby.call("_on_start_pressed")
	if not await _until("live play", _is_live):
		return
	_put_goals_on_the_board()
	_say("start")
	print(_LOG % "listening")
	if not await _until("a joiner", func() -> bool:
			return GameManager.spectator_peer_count() == 1):
		return
	_say("joined")
	if not await _until("him loaded", func() -> bool:
			return NetworkManager.has_loaded_match(NetworkManager.connected_peer_ids()[0])):
		return
	await _wait(_SETTLE_S)
	_say("waits")
	_whistle()
	_say("whistle")
	if not await _until("live play again", _is_live):
		return
	_say("plays")
	_ask_for_a_bots_seat(0, 2)
	await _wait(_SETTLE_S * 2.0)
	_say("asked")
	_whistle()
	_say("moved")
	if not await _until("live play once moved", _is_live):
		return
	_say("on")
	if not await _until("him gone", func() -> bool:
			return NetworkManager.connected_peer_ids().is_empty()):
		return
	await _wait(_SETTLE_S)
	_say("gone")
	_whistle()
	_say("whistle")
	if await _until("live play without him", _is_live):
		_say("after")


func _client(port: int) -> void:
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client("127.0.0.1", port)
	if err != OK:
		return _fail("could not connect to %d: %s" % [port, error_string(err)])
	NetworkManager.join_in_progress.connect(func(config: Dictionary) -> void:
		NetworkManager.pending_game_config = config
		get_tree().change_scene_to_file(Constants.SCENE_HOCKEY), CONNECT_ONE_SHOT)
	NetworkManager.start_client_transport(peer)
	if not await _until("the match", func() -> bool:
			return _in_scene(Constants.SCENE_HOCKEY) and GameManager.is_local_spectator()):
		return
	_say("waits")
	if not await _until("a seat", func() -> bool: return GameManager.get_local_player() != null):
		return
	_say("whistle")
	# The faceoff that seats him is still on its way here.
	if not await _until("the faceoff", func() -> bool: return GameManager.is_movement_locked()) \
			or not await _until("live play", _is_live):
		return
	_say("plays")
	var side: int = GameManager.get_local_player().team.team_id
	_ask_for_a_bots_seat(1 - side, 1)
	if not await _until("the other side", func() -> bool:
			return GameManager.get_local_player().team.team_id != side):
		return
	_say("moved")
	if not await _until("the faceoff", func() -> bool: return GameManager.is_movement_locked()) \
			or not await _until("live play once moved", _is_live):
		return
	_say("on")
	await _wait(_SETTLE_S)


# As picking it in Change Position does.
func _ask_for_a_bots_seat(team_id: int, slot: int) -> void:
	NetworkManager.send_request_slot_swap(team_id, slot)


func _whistle() -> void:
	GameManager.call("_whistle_and_faceoff", GameRules.END_ZONE_FACEOFF_DOTS[0])


func _put_goals_on_the_board() -> void:
	var state: GameStateMachine = GameManager.get("_state_machine")
	for team_id: int in [0, 0, 1]:
		state.scores[team_id] += 1
		state.period_scores[team_id][0] += 1
		state.team_shots[team_id] += 1
		for record: PlayerRecord in GameManager.get_players().values():
			if record.team.team_id == team_id:
				record.stats.goals += 1
				record.stats.shots_on_goal += 1
				break
	GameManager.score_changed.emit(state.scores[0], state.scores[1])


func _board() -> String:
	var hud: HUD = get_tree().current_scene.get_node("Hud") as HUD
	var bug: HudScorebug = hud.get("_scorebug")
	var goals: int = 0
	for record: PlayerRecord in GameManager.get_players().values():
		goals += record.stats.goals
	return "%d-%d on the bug, periods %s, shots %d-%d, %d goals credited" % [
			bug.home_score(), bug.away_score(), GameManager.get_period_scores(),
			GameManager.get_team_shots(0), GameManager.get_team_shots(1), goals]


func _is_live() -> bool:
	return _in_scene(Constants.SCENE_HOCKEY) and GameManager.get_puck() != null \
			and not GameManager.is_movement_locked()


func _say(step: String) -> void:
	var seats: PackedStringArray = PackedStringArray()
	var where: String = ""
	for record: PlayerRecord in GameManager.get_players().values():
		var is_bot: bool = NetworkManager.is_bot_peer(record.peer_id)
		seats.append("%d/%d %s" % [record.team.team_id, record.team_slot,
				record.player_name if is_bot else "HOST" if record.peer_id == 1 else "CLIENT"])
		if not is_bot:
			var at: Vector3 = record.skater.global_position
			where += " %s at (%.1f, %.1f)" % ["host" if record.peer_id == 1 else "client", at.x, at.z]
	seats.sort()
	print(_LOG % ("%-6s %-8s %s | watching %s, waiting %s%s | %s" % [_role, step, ", ".join(seats),
			GameManager.is_local_spectator(), NetworkManager.is_waiting_for_seat, where, _board()]))


func _in_scene(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func _until(what: String, condition: Callable) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + int(_TIMEOUT_S * 1000.0)
	while not condition.call():
		await get_tree().process_frame
		if Time.get_ticks_msec() > deadline_ms:
			_fail("never reached %s" % what)
			return false
	return true


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _fail(why: String) -> void:
	print(_LOG % JSON.stringify({"role": _role, "error": why}))
