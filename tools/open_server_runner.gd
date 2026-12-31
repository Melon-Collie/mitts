extends "res://tools/server_trip_runner.gd"

# The `server-open` scenario of tools/net_pair.gd: a leader alone goes to a real
# dedicated server playing an open match, and a stranger who is in no party of his
# finds it by what it is listed as and joins. He takes a bot's seat at a whistle on
# whichever side is his, the leader goes home, and the stranger lists it from then on,
# plays it out and is still there for the next one.
# As `server-remove` the leader puts him out instead, and he tries to come back.
# As `server-invite` the match is not open: he is refused with the wrong invite, joins
# with the one the leader left on the lobby, and goes home when the leader does.
# As `server-visit` a party of two joins from the listing instead, its leader leaves
# and his friend follows him home. A file stands in for the Steam lobby the match is
# listed under, and another for the visitors' own.

const STRANGER_ID: int = 76561197960265731
const _GAME_S: float = 150.0


class FileListing extends LoopbackTransport:
	var path: String = ""

	func list(listing: String, server: String, may_make_a_lobby: bool) -> void:
		if may_make_a_lobby:
			_write(server + "\n" + listing)

	func let_friends_in(server: String, invite: String) -> void:
		_write(server + "\n" + invite)

	func unlist() -> void:
		_write("")

	func _write(text: String) -> void:
		FileAccess.open(path, FileAccess.WRITE).store_string(text)


class VisitingParty extends LoopbackTransport:
	var path: String = ""

	func set_away(away: bool) -> void:
		if leads:
			FileAccess.open(path, FileAccess.WRITE).store_string("1" if away else "0")

	func is_away() -> bool:
		return FileAccess.file_exists(path) and FileAccess.get_file_as_string(path) == "1"


class NoParty extends FileListing:
	func is_open() -> bool:
		return false

	func leave() -> void:
		pass


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	if opts.scenario == "server-visit" and role != "host":
		await _visit_together(role == "client", port + 2, opts.out)
		get_tree().quit()
		return
	var leads: bool = role == "host"
	var path: String = (opts.out as String).path_join("listing")
	SteamManager.steam_id = LEADER_ID if leads else STRANGER_ID
	PlayerPrefs.player_name = "Leader" if leads else "Stranger"
	NetworkManager.local_player_name = PlayerPrefs.player_name
	if leads:
		var transport := FileListing.new()
		transport.port = port
		transport.leads = true
		transport.path = path
		GameManager.party.trip.transport = transport
		NetworkManager.start_free_play()
		get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)
		if await _until("the ice", _on_ice):
			print(_LOG % "listening")
			if opts.scenario == "server-visit":
				await _host_visitors(port)
			else:
				if opts.scenario == "server-invite":
					# As the config of the server it was started for has it.
					GameManager.party.trip.set("_invite_code", "friend")
				await _lead_open(port, opts.scenario == "server-remove")
	else:
		var alone := NoParty.new()
		alone.path = path
		GameManager.party.trip.transport = alone
		NetworkManager.start_free_play()
		get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)
		if await _until("the ice", _on_ice):
			if opts.scenario == "server-invite":
				await _follow_an_invite(path)
			else:
				await _find_and_play(path, opts.scenario == "server-remove")
	get_tree().quit()


func _lead_open(port: int, removes: bool) -> void:
	GameManager.party.trip.go("127.0.0.1", port + 1)
	if not await _until("the server's game", func() -> bool: return _in_match()):
		return
	_say_seats("there")
	if not await _until("the stranger", func() -> bool: return _peer_named("Stranger") != 0, _GAME_S):
		return
	_say_seats("joined")
	print(_LOG % ("host   may remove=%s, open=%s" % [GameManager.party.may_remove(),
			GameManager.party.trip.is_open_game()]))
	await _wait(_SETTLE_S)
	if removes:
		GameManager.party.remove(_peer_named("Stranger"), "")
		await _until("the stranger to go",
				func() -> bool: return _peer_named("Stranger") == 0)
		await _wait(_SETTLE_S * 4.0)
	GameManager.leave_for_free_play()
	if await _until("home", func() -> bool: return _on_ice()):
		await _wait(_SETTLE_S)
		_say_seats("home")


func _find_and_play(path: String, is_removed: bool) -> void:
	if not await _until("a listing", func() -> bool: return _listed(path).size() == 2, _GAME_S):
		return
	var listed: PackedStringArray = _listed(path)
	var game: OpenGame = OpenGame.from_text(listed[1])
	print(_LOG % ("client listed at %s: %dv%d, %d humans, %d seats open, to watch %d" % [
			listed[0], game.team_size, game.team_size, game.humans, game.open_seats,
			game.watch_seats]))
	_visit(listed[0])
	if not await _until("the open game", func() -> bool:
			return _in_match() or GameManager.is_local_spectator()):
		return
	print(_LOG % ("client watching=%s, waiting for a seat=%s" % [
			GameManager.is_local_spectator(), NetworkManager.is_waiting_for_seat]))
	if not await _until("a seat", func() -> bool: return _peer_named("Stranger") != 0, _GAME_S):
		return
	_say_seats("joined")
	if is_removed:
		if not await _until("being put out", func() -> bool: return _on_ice()):
			return
		_say_seats("out")
		_visit(listed[0])
		await _wait(_SETTLE_S)
		if await _until("the ice again", func() -> bool: return _on_ice()):
			_say_seats("again")
		return
	await _skate_when_free("open")
	if not await _until("the leader to go",
			func() -> bool: return _peer_named("Leader") == 0, _GAME_S):
		return
	_say_seats("alone")
	await _until("him to list it", func() -> bool: return _listed(path).size() == 2)
	game = OpenGame.from_text(_listed(path)[1])
	print(_LOG % ("client lists it: %d humans, %s seats a side, goes on=%s" % [game.humans,
			game.side_seats, game.goes_on]))
	if await _until("the end of the game", func() -> bool:
			return GameManager.get("_state_machine") != null \
					and GameManager.get("_state_machine").current_phase == GamePhase.Phase.GAME_OVER,
			_GAME_S):
		_say_seats("over")
		await _say_end_screen()
		if await _until("the next game", func() -> bool: return _in_match()):
			_say_seats("again")
	GameManager.leave_for_free_play()
	if await _until("free play", func() -> bool: return _on_ice()):
		_say_seats("home")


func _follow_an_invite(path: String) -> void:
	if not await _until("an invite", func() -> bool: return _listed(path).size() == 2, _GAME_S):
		return
	var lobby: PackedStringArray = _listed(path)
	_accept(lobby[0], "wrong")
	await _wait(_SETTLE_S)
	if not await _until("the ice again", func() -> bool: return _on_ice()):
		return
	_say_seats("refused")
	_accept(lobby[0], lobby[1])
	if not await _until("the match", func() -> bool: return GameManager.is_local_spectator(), _GAME_S) \
			or not await _until("a seat", func() -> bool: return _peer_named("Stranger") != 0, _GAME_S):
		return
	_say_seats("joined")
	print(_LOG % ("client open=%s" % GameManager.party.trip.is_open_game()))
	if await _until("home", func() -> bool: return _on_ice(), _GAME_S):
		_say_seats("home")


# As Steam's lobby gives them.
func _accept(address: String, invite: String) -> void:
	NetworkManager.travel_invite = invite
	NetworkManager.invited_to_server.emit(address.get_slice(":", 0),
			address.get_slice(":", 1).to_int())


func _host_visitors(port: int) -> void:
	GameManager.party.trip.go("127.0.0.1", port + 1)
	if not await _until("the visitors", func() -> bool:
			return _peer_named("Visitor") != 0 and _peer_named("Friend") != 0, _GAME_S):
		return
	_say_seats("joined")
	await _until("them to go", func() -> bool:
			return _peer_named("Visitor") == 0 and _peer_named("Friend") == 0, _GAME_S)
	_say_seats("alone")
	GameManager.leave_for_free_play()
	await _until("home", func() -> bool: return _on_ice())


func _visit_together(leads: bool, port: int, out: String) -> void:
	SteamManager.steam_id = STRANGER_ID if leads else FRIEND_ID
	PlayerPrefs.player_name = "Visitor" if leads else "Friend"
	NetworkManager.local_player_name = PlayerPrefs.player_name
	var transport := VisitingParty.new()
	transport.port = port
	transport.leads = leads
	transport.path = out.path_join("away")
	GameManager.party.trip.transport = transport
	if not (await _open_party(port) if leads else await _join_party(port)):
		return
	if leads:
		var path: String = out.path_join("listing")
		if not await _until("a listing",
				func() -> bool: return _listed(path).size() == 2, _GAME_S):
			return
		_visit(_listed(path)[0])
	if not await _until("both seats", func() -> bool:
			return _peer_named("Visitor") != 0 and _peer_named("Friend") != 0 \
					and _peer_named("Leader") != 0, _GAME_S):
		return
	_say_seats("joined")
	if leads:
		await _wait(_SETTLE_S)
		print(_LOG % ("client may remove=%s, open=%s" % [GameManager.party.may_remove(),
				GameManager.party.trip.is_open_game()]))
		GameManager.leave_for_free_play()
	if await _until("home together", func() -> bool:
			return _on_ice() and GameManager.party.members().size() == 2, _GAME_S):
		_say_seats("home")
		await _wait(_SETTLE_S)


func _visit(address: String) -> void:
	GameManager.party.trip.visit(address.get_slice(":", 0), address.get_slice(":", 1).to_int())


# The server's address and the listing; empty while there is none.
func _listed(path: String) -> PackedStringArray:
	return FileAccess.get_file_as_string(path).split("\n", false) \
			if FileAccess.file_exists(path) else PackedStringArray()


func _peer_named(player_name: String) -> int:
	for peer_id: int in GameManager.get_players():
		if (GameManager.get_players()[peer_id] as PlayerRecord).player_name == player_name:
			return peer_id
	return 0
