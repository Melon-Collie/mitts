extends "res://tools/open_server_runner.gd"

# Three players and no server, for tools/net_pair.gd (stage-net.sh):
# `party-handover`: their match's leader crashes, the next one takes the rest home and
# leads there, and leaves in his turn. `party-visit`: one is invited along to a game on
# a stranger's machine, the leader takes them both home, they go again together and the
# stranger ends it. `party-invite`: a leader brings his party to a friend's, and that
# friend leaves them to it.

# ENet gives up on a silent peer in up to half a minute.
const _CRASH_S: float = 90.0


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	var id: int = LEADER_ID + ["host", "client", "friend"].find(role)
	play_as(id, {"host": "One", "client": "Two", "friend": "Three"}[role], port, opts)
	match opts.scenario:
		"party-handover":
			await _hand_over()
		"party-visit":
			await _visit_a_player()
		"party-invite":
			await _bring_a_party()
	get_tree().quit()


func _hand_over() -> void:
	if _role == "client":
		# So the friend is started at the same time.
		print(_LOG % "listening")
	if not (await _open_lobby() if _role == "host" else await _accept_invite(LEADER_ID)):
		return
	if not await _together("ice", 3, _on_ice):
		return
	if _role == "host":
		# The last one in has yet to look round.
		await _wait(_SETTLE_S * 2.0)
		GameManager.party.start_standard(3, BotSkillProfile.Difficulty.NORMAL)
	if not await _together("match", 3, _in_match):
		return
	if _role == "host":
		await _wait(_SETTLE_S)
		_crash()
		return
	if not await _together("regrouped", 2, _on_ice, _CRASH_S):
		return
	if _role == "client":
		await _wait(_SETTLE_S * 2.0)
		GameManager.return_to_free_play()
		await _wait(_SETTLE_S)
	else:
		await _together("alone", 1, _on_ice)


func _visit_a_player() -> void:
	if _role == "host":
		await _be_visited()
		return
	if not (await _open_lobby() if _role == "client" else await _start_free_play()):
		return
	if not await _until("the stranger's game", func() -> bool: return _lobbies.listed() != 0, _GAME_S):
		return
	if _role == "client":
		_visit(OpenGame.player_address(LEADER_ID))
		if not await _until("a seat", func() -> bool: return _peer_named("Two") != 0, _GAME_S):
			return
		_say_seats("visit")
	else:
		var theirs: int = 0
		while theirs == 0:
			await _wait(0.5)
			theirs = _lobbies.lobby_of(LEADER_ID + 1)
			if not _lobbies.read_from(theirs, "server").begins_with("steam:"):
				theirs = 0
		GameManager.party.trip.join(theirs)
	if not await _until("both there", _both_are_there, _GAME_S):
		return
	_say_seats("followed")
	await _wait(_SETTLE_S)
	if _role == "client":
		GameManager.leave_for_free_play()
	if not await _together("home", 2, _on_ice):
		return
	await _wait(_SETTLE_S)
	if _role == "client":
		_visit(OpenGame.player_address(LEADER_ID))
	if not await _until("both there again", _both_are_there, _GAME_S):
		return
	_say_seats("again")
	await _together("sent home", 2, _on_ice, _GAME_S)
	# Hanging up first would take him off the other's last roster.
	await _wait(_SETTLE_S * 2.0)


func _be_visited() -> void:
	if not await _open_lobby():
		return
	GameManager.party.start_standard(3, BotSkillProfile.Difficulty.NORMAL)
	if not await _until("the match", _in_match):
		return
	_lobbies.write("listing", "a game")
	for stop: String in ["followed", "again"]:
		if not await _until("the visitors", _both_are_there, _GAME_S):
			return
		_say_seats(stop)
		if stop == "followed":
			await _until("them to go", func() -> bool:
				return _peer_named("Two") == 0 and _peer_named("Three") == 0, _GAME_S)
			_say_seats("left")
	await _wait(_SETTLE_S)
	GameManager.leave_for_free_play()
	if await _until("the ice", _on_ice):
		await _wait(_SETTLE_S * 2.0)
		_say_seats("home")


func _both_are_there() -> bool:
	return not NetworkManager.is_free_play_mode \
			and _peer_named("Two") != 0 and _peer_named("Three") != 0


func _bring_a_party() -> void:
	match _role:
		"host", "client":
			if not await _open_lobby():
				return
		"friend":
			if not await _accept_invite(LEADER_ID + 1):
				return
	if _role != "host":
		if not await _together("two", 2, _on_ice):
			return
		await _wait(_SETTLE_S)
	if _role == "client":
		GameManager.party.trip.take_party_to(_lobbies.lobby_of(LEADER_ID))
	# The first of them is there before the others have started.
	if not await _together("three", 3, _on_ice, _GAME_S):
		return
	await _wait(_SETTLE_S)
	if _role == "host":
		GameManager.return_to_free_play()
		await _together("alone", 1, _on_ice)
	else:
		await _together("left to it", 2, _on_ice)


# Waits for `players` people in the scene `there` knows, and says who they are.
func _together(stop: String, players: int, there: Callable, within_s: float = _TIMEOUT_S) -> bool:
	if not await _until(stop, func() -> bool:
			return there.call() and _people() == players and _all_are_up(), within_s):
		_say_seats("stuck")
		return false
	await _wait(_SETTLE_S)
	_say_seats(stop)
	print(_LOG % ("%-6s %-6s leads the lobby=%s, %d in it, told '%s'" % [_role, stop,
			_lobbies.is_leader(), _lobbies.members(), _toast()]))
	return true


# The host has somebody before he is up, and would move on ahead of him.
func _all_are_up() -> bool:
	return not NetworkManager.is_host or Array(NetworkManager.connected_peer_ids()).all(
			func(peer_id: int) -> bool: return NetworkManager.has_loaded_match(peer_id))


func _people() -> int:
	var count: int = 0
	for record: PlayerRecord in GameManager.get_players().values():
		if not record.is_bot:
			count += 1
	return count


# What the last arrival had to say (HUD).
func _toast() -> String:
	for stack: Node in get_tree().root.find_children("*", "ToastStack", true, false):
		for label: Node in stack.find_children("*", "Label", true, false):
			return (label as Label).text
	return ""


# Gone in an instant, and out of the lobby when Steam notices.
func _crash() -> void:
	print(_LOG % "host crashes")
	OS.create_process("sh", ["-c", "sleep 8; rm -f '%s'" % _lobbies.own_file()])
	OS.kill(OS.get_process_id())
