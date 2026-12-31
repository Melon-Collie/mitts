extends "res://tools/party_pair_runner.gd"

# The `server` scenario of tools/net_pair.gd: a party's leader and a friend, each
# its own process, and a real dedicated server as a third (stage-net.sh starts
# it). They go to the server together, the friend loses his connection without
# the server hearing of it and gets his seat back, they play the short game out,
# vote a rematch, and the leader takes everyone home, where both are on his ice
# again. As `server-ask` the leader picks a standard game instead and finds the
# server as a player does (MatchServers), from the stand-in for Edgegap that
# server/fake_edgegap.mjs is, and they come home without playing its twelve
# minutes out. The Steam lobby they would keep is stood in for by a loopback port.

const LEADER_ID: int = 76561197960265729
const FRIEND_ID: int = 76561197960265730


class LoopbackTransport extends PartyTransport:
	var port: int = 0
	var leads: bool = false

	func is_open() -> bool:
		return true

	func is_leader() -> bool:
		return leads

	func host() -> MultiplayerPeer:
		var peer := ENetMultiplayerPeer.new()
		return peer if peer.create_server(port, GameRules.MAX_CONNECTIONS) == OK else null

	func join() -> MultiplayerPeer:
		var peer := ENetMultiplayerPeer.new()
		return peer if peer.create_client("127.0.0.1", port) == OK else null


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	var leads: bool = role == "host"
	SteamManager.steam_id = LEADER_ID if leads else FRIEND_ID
	PlayerPrefs.player_name = "Leader" if leads else "Friend"
	NetworkManager.local_player_name = PlayerPrefs.player_name
	var transport := LoopbackTransport.new()
	transport.port = port
	transport.leads = leads
	GameManager.party.trip.transport = transport
	var together: bool = await _open_party(port) if leads else await _join_party(port)
	if together:
		if opts.get("scenario", "") == "server-ask":
			MatchServers.url = "http://127.0.0.1:%d/match" % (port + 1)
			if leads:
				GameManager.party.start_standard(3, BotSkillProfile.Difficulty.NORMAL)
			await _at_a_server_asked_for(leads)
		else:
			if leads:
				GameManager.party.trip.go("127.0.0.1", port + 1)
			await _at_the_server(leads)
	get_tree().quit()


func _at_the_server(leads: bool) -> void:
	if not await _until("the server's game", func() -> bool: return _in_match()):
		return
	_say_seats("there")
	if not leads:
		# Dropped without a goodbye, so the server still has the old connection.
		multiplayer.multiplayer_peer = null
		NetworkManager.call("_on_server_disconnected")
		if not await _until("the server again", func() -> bool:
				return not _trip_moving() and _in_match()):
			return
	else:
		await _wait(_SETTLE_S * 2.0)
	_say_seats("rejoin")
	await _skate_when_free("first")
	if not await _until("the end of the game", func() -> bool:
			return GameManager.get("_state_machine") != null \
					and GameManager.get("_state_machine").current_phase == GamePhase.Phase.GAME_OVER):
		return
	_say_seats("over")
	await _say_end_screen()
	NetworkManager.send_rematch_vote(RematchVoteRules.Choice.REMATCH)
	if not await _until("the rematch", func() -> bool: return _in_match()):
		return
	_say_seats("again")
	await _skate_when_free("rematch")
	await _home_again(leads)


func _at_a_server_asked_for(leads: bool) -> void:
	if not await _until("the server's game", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S * 2.0)
	_say_seats("there")
	await _skate_when_free("standard")
	await _home_again(leads)


func _home_again(leads: bool) -> void:
	if leads:
		GameManager.leave_for_free_play()
	if not await _until("home", func() -> bool:
			return _on_ice() and GameManager.party.members().size() == 2):
		return
	await _wait(_SETTLE_S)
	_say_seats("home")
	await _wait(_SETTLE_S)


# He is held still for a faceoff, which a whistle can call at any moment.
func _skate_when_free(game: String) -> void:
	if not await _until("play", func() -> bool: return not GameManager.is_movement_locked()):
		return
	await _skate()
	print(_LOG % ("%s: that was the %s game, phase %s, locked %s" % [_role, game,
			GamePhase.Phase.keys()[GameManager.get("_state_machine").current_phase],
			GameManager.is_movement_locked()]))


func _trip_moving() -> bool:
	return GameManager.party.trip.stage != PartyTrip.Stage.PLAYING


# The vote as this player's screen has it.
func _say_end_screen() -> void:
	var popup: GameOverPopup = get_tree().root.find_children("*", "GameOverPopup", true, false)[0]
	if not await _until("the end screen", func() -> bool: return popup.visible):
		return
	print(_LOG % ("%s end screen: '%s', rematch=%s, back=%s" % [_role,
			(popup.get("_vote_label") as Label).text,
			(popup.get("_rematch_btn") as Button).visible,
			(popup.get("_lobby_btn") as Button).visible]))


# Everyone who is no bot, by name, and where the trip is.
func _say_seats(stop: String) -> void:
	var seats: PackedStringArray = PackedStringArray()
	var bots: int = 0
	for record: PlayerRecord in GameManager.get_players().values():
		if record.is_bot:
			bots += 1
			continue
		seats.append("%s %d/%d%s" % [record.player_name, record.team.team_id, record.team_slot,
				" (me)" if record.is_local else ""])
	seats.sort()
	print(_LOG % ("%-6s %-6s %s, %d bots; trip=%s host=%s party=%s leads_others=%s standard=%s game=%s" % [
			_role, stop, ", ".join(seats), bots,
			PartyTrip.Stage.keys()[GameManager.party.trip.stage], NetworkManager.is_host,
			GameManager.party.is_open(), GameManager.party.leads_others(),
			NetworkManager.is_standard_game, GameManager.get_game_id().left(8)]))
