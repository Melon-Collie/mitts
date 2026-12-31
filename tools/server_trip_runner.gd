extends "res://tools/party_pair_runner.gd"

# The `server` scenario of tools/net_pair.gd: a party's leader and a friend, each
# its own process, and a real dedicated server as a third (stage-net.sh starts
# it). They go to the server together, the friend loses his connection without
# the server hearing of it and gets his seat back, they play the short game out,
# vote a rematch, and the leader takes everyone home, where both are on his ice
# again. As `server-ask` the leader picks a standard game instead and finds the
# server as a player does (MatchServers), from the stand-in for Edgegap that
# server/fake_edgegap.mjs is, and they come home without playing its twelve
# minutes out. As `server-cup` and `server-season` he starts a tournament or a season
# from his menu and its game from its lobby, which finds the server the same way; they
# play it out, vote to continue, and are both in the lobby of the next one. As
# `server-season-leave` he goes back to free play in the middle of it. The Steam lobby they would keep is stood in for by a loopback port.

const LEADER_ID: int = 76561197960265729
const FRIEND_ID: int = 76561197960265730
# Overtime is sudden death, and as long as it takes.
const _CUP_GAME_S: float = 420.0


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
		if opts.get("scenario", "") in ["server-cup", "server-season", "server-season-leave"]:
			MatchServers.url = "http://127.0.0.1:%d/match" % (port + 1)
			if leads:
				_start_a_cup(opts.scenario != "server-cup")
			await _play_a_cup_game(opts.scenario == "server-season-leave")
		elif opts.get("scenario", "") == "server-ask":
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


func _start_a_cup(of_season: bool) -> void:
	var draft := TournamentState.new()
	draft.player_club = TeamColorRegistry.DEFAULT_AWAY_SLOT
	draft.team_size = 3
	draft.num_periods = 1
	draft.period_duration = 20.0
	var menu: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	if of_season:
		menu.call("_start_season", draft, _SEASON_LENGTH)
	else:
		menu.call("_start_tournament", draft)


func _play_a_cup_game(leaves: bool) -> void:
	if not await _until("the lobby", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S * 2.0)
	_say("lobby")
	_say_cup("lobby")
	if NetworkManager.is_host:
		_lobby().call("_on_start_pressed")
	if not await _until("the server's game", func() -> bool: return _in_match(), _CUP_GAME_S):
		return
	_say_seats("there")
	_say_cup("there")
	await _skate_when_free("cup")
	if leaves:
		await _home_again(NetworkManager.local_player_name == "Leader")
		_say_cup("home")
		return
	if not await _until("the end of the game", func() -> bool:
			return GameManager.get("_state_machine").current_phase == GamePhase.Phase.GAME_OVER,
			_CUP_GAME_S):
		return
	await _say_end_screen()
	_say_cup("over")
	NetworkManager.send_rematch_vote(RematchVoteRules.Choice.LOBBY)
	if not await _until("the lobby again", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S * 3.0)
	_say("home")
	_say_cup("home")
	# Hanging up first would take him off the other's last roster.
	await _wait(_SETTLE_S * 2.0)


# The tournament or season as this side has it, and as it has it saved.
func _say_cup(stop: String) -> void:
	var cup: TournamentCoordinator = GameManager.tournament
	var kept: SeasonState = cup.saved_season()
	var kept_cup: TournamentState = cup.saved()
	var mine: SeasonStatLine = null
	if cup.season != null:
		mine = cup.season.stats.line_of(SeasonBox.local_key())
	print(_LOG % ("%-6s %-6s next=%s saved=%s ours=%s games=%d" % [_role, stop,
			_next_game(cup.season, cup.active), _next_game(kept, kept_cup),
			cup.is_ours(), mine.games if mine != null else 0]))


func _next_game(season: SeasonState, cup: TournamentState) -> String:
	if season != null:
		return "season game %d" % SeasonRules.player_game(season)
	return "cup game %d" % TournamentRules.player_game(cup) if cup != null else "none"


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
