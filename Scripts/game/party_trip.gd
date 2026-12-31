class_name PartyTrip
extends RefCounted

# Every change of whose machine a party plays on (docs/dedicated-server-plan.md, §10;
# docs/open-games-plan.md, §4 and §9): to a game on a server or on a stranger's
# computer and back, into a friend's lobby, and on to a new leader when the old one
# goes. The party keeps its Steam lobby throughout and its members change what they
# are connected to. A player alone makes the same moves with no lobby to come back to.

# HOME is the leader's machine, whatever is played on it. FINDING is the leader's
# alone, still there with the others.
enum Stage { HOME, FINDING, GOING, PLAYING, RETURNING }
# What the game is the next one of, out of the leader's own saves.
enum Cup { NONE, TOURNAMENT, SEASON }

# A server's address is handed out before the game on it has finished booting.
const _FIND_SERVER_S: float = 60.0
# One that is known to be up is not booting.
const _FIND_SERVER_AGAIN_S: float = 15.0
# The leader's machine has the rink to load before it listens again, and Steam takes
# its time to pass on the lobby of one whose game crashed.
const _FIND_LEADER_S: float = 60.0
const _RETRY_S: float = 1.0
# How often a member looks at what the lobby says of its leader.
const _FOLLOW_S: float = 1.0
# For the address to leave before the connection it goes out on closes.
const _SEND_OFF_S: float = 0.5
# Lobby data goes through Steam, and only to those still in the lobby with the sender.
const _SEND_ON_S: float = 1.5

var stage: Stage = Stage.HOME
var transport: PartyTransport = PartyTransport.new()

var _leave_scene: Callable = Callable()
var _screen: LoadingScreen = null
# Of the game this is at or on its way to (PartyTransport.dial).
var _address: String = ""
# How many go there together.
var _players: int = 1
# This machine took the party there, and a server's own game is this one's to end.
var _took_them: bool = false
var _give_up_ms: int = 0
# Which move is under way, so that a timer from an earlier one does nothing.
var _move: int = 0
var _dropping: bool = false
var _search: MatchServers = null
# On the way to a game the party is already at: not getting in is leaving it.
var _comes_late: bool = false
# On the way into a friend's lobby, whose leader is to be found there.
var _joins: bool = false
# The leader when this was last connected to him, by SteamID.
var _led_by: int = 0
# Anyone may join the game this is at.
var _is_open: bool = false
# The game is somebody else's.
var _visits: bool = false
# What a friend invited into the leader's own game shows its server; "" if it takes
# nobody more, or takes anyone.
var _invite_code: String = ""
# Leader: the server plays a copy of this, and the party comes home to its lobby
# unless he said free play.
var _cup: Cup = Cup.NONE
var _wants_free_play: bool = false
# This machine has the game on the list.
var _lists: bool = false
# Games that would not have this party, or were not there.
var _turned_away: Array[String] = []


# `leave_scene` tears the running world down and keeps the session.
func _init(leave_scene: Callable) -> void:
	_leave_scene = leave_scene
	NetworkManager.sent_to_server.connect(_on_sent_to_server)
	NetworkManager.called_home.connect(come_home)
	NetworkManager.listing_received.connect(_on_listing)
	NetworkManager.client_connected.connect(_on_connected)
	NetworkManager.game_started.connect(_on_arrived)
	NetworkManager.join_in_progress.connect(_on_arrived)
	NetworkManager.lobby_roster_synced.connect(_on_lobby_found.unbind(1))
	NetworkManager.join_rejected.connect(_on_refused)
	NetworkManager.session_reset.connect(_on_session_reset)


func is_away() -> bool:
	return stage != Stage.HOME and stage != Stage.FINDING


# Peer 1 there is a server, and not somebody playing.
func is_at_a_server() -> bool:
	return is_away() and OpenGame.player_at(_address) == 0


# Away, as the one the rest of the party goes home with.
func leads_others() -> bool:
	return stage == Stage.PLAYING and _leads() and transport.members() > 1


# At a server, whether the tournament or season it plays is this machine's.
func brings_a_cup() -> bool:
	return _cup != Cup.NONE and is_away()


# Away, whether the match goes on for the others when the party leaves.
func is_open_game() -> bool:
	return (_is_open or _visits) and stage == Stage.PLAYING


# At a server, as the one it takes this from.
func may_remove_players() -> bool:
	return _took_them and not _visits and stage == Stage.PLAYING


# Leader, from free play: has `search` look for a game to join. False if that was
# called off.
func look_for_a_game(search: QuickPlaySearch, team_size: int) -> bool:
	stage = Stage.FINDING
	_show(&"PARTY_TRIP_GAME", &"PARTY_TRIP_LOOKING")
	var move: int = _next_move()
	await search.find(team_size, _turned_away)
	if move != _move:
		return false
	_stop_finding()
	return true


# Leader, from free play or a lobby: finds a server for `config` and takes everyone. False
# when there is none, with everybody where they were.
func go_to_a_server(config: MatchConfig) -> bool:
	stage = Stage.FINDING
	_invite_code = config.invite_code
	_cup = Cup.NONE
	if config.cup:
		_cup = Cup.SEASON if GameManager.tournament.season != null else Cup.TOURNAMENT
	# The server takes only the players it was asked for with.
	transport.set_away(true)
	_show(&"PARTY_TRIP_GAME", &"PARTY_TRIP_FINDING")
	var move: int = _next_move()
	_search = MatchServers.new()
	var address: String = await _search.find(config)
	# Cancelled, or the session was ended under it.
	if move != _move:
		return true
	if address.is_empty():
		_stop_finding()
		return false
	go(address)
	return true


func _stop_finding() -> void:
	stage = Stage.HOME
	transport.set_away(false)
	_screen.visible = false


# Leader, from free play or a lobby: everyone to the game at this address. `visits`:
# it is somebody else's.
func go(address: String, visits: bool = false) -> void:
	if is_away() or not NetworkManager.is_host:
		return
	_took_them = true
	_visits = visits
	_wants_free_play = false
	if visits:
		_cup = Cup.NONE
		_invite_code = ""
	_players = NetworkManager.connected_peer_ids().size() + 1
	stage = Stage.GOING
	transport.set_away(true)
	if _players > 1:
		NetworkManager.send_party_to_server(address, visits)
		var move: int = _next_move()
		await _tree().create_timer(_SEND_OFF_S).timeout
		if move != _move:
			return
	_connect_to(address, _FIND_SERVER_AGAIN_S if visits else _FIND_SERVER_S)


# Into the lobby of a friend who asked, and to whatever game his party is at. Whoever
# is left behind finds a new leader.
func join(lobby_id: int) -> void:
	_show(&"PARTY_TRIP_FRIEND", &"PARTY_TRIP_CONNECTING")
	if _search != null:
		_search.cancel()
	var move: int = _next_move()
	if not NetworkManager.is_free_play_mode:
		await NetworkManager.announce_match_end()
		if move != _move:
			return
	_leave_for(Stage.RETURNING)
	# _leave_for keeps the lobby, and this one is done with.
	_dropping = true
	NetworkManager.reset()
	_dropping = false
	_joins = true
	_players = 1
	_took_them = false
	_visits = false
	_led_by = 0
	_cup = Cup.NONE
	move = _move
	var why: String = await transport.enter(lobby_id)
	if move != _move:
		return
	if not why.is_empty():
		_give_up(why)
		return
	_give_up_ms = Time.get_ticks_msec() + int(_FIND_LEADER_S * 1000.0)
	_reach_home()


# Leader: as join, with everyone.
func take_party_to(lobby_id: int) -> void:
	_show(&"PARTY_TRIP_FRIEND", &"PARTY_TRIP_CONNECTING")
	transport.send_on(lobby_id)
	var move: int = _next_move()
	await _tree().create_timer(_SEND_ON_S).timeout
	if move == _move:
		join(lobby_id)


# Out of the game: the leader takes everyone, a member goes alone and leaves the party.
func leave() -> void:
	if stage != Stage.PLAYING or not _leads():
		GameManager.return_to_free_play()
	elif _took_them and not _visits:
		_wants_free_play = true
		NetworkManager.ask_party_home()
	else:
		# Nobody there is his to send; his party sees him go.
		come_home()


# Whether a lost connection is this trip's to answer (take_loss): one away from home,
# or a member's to his leader. A player who was put out is not looked for again.
func answers_loss() -> bool:
	return is_away() or (not NetworkManager.is_host and transport.is_open()
			and NetworkManager.pending_session_end_reason != "kicked")


# The connection failed, was lost, or its host said the match is over.
func take_loss() -> void:
	match stage:
		Stage.HOME, Stage.FINDING:
			_leave_for(Stage.RETURNING)
			_find_home()
		Stage.PLAYING:
			if NetworkManager.pending_session_end_reason == "host_ended":
				come_home(tr(&"ERROR_HOST_ENDED"))
			else:
				# A server keeps his seat.
				_connect_to(_address, _FIND_SERVER_AGAIN_S)
		_:
			_try_again()


# Everybody at a stranger's lobby is sent when he is, and is still visiting him.
func _on_sent_to_server(address: String, visits: bool, players: int) -> void:
	if not transport.may_dial(address):
		return
	if stage != Stage.PLAYING:
		_took_them = false
		_cup = Cup.NONE
		_visits = visits
		_players = players
	_connect_to(address, _FIND_SERVER_AGAIN_S if visits else _FIND_SERVER_S)


func _connect_to(address: String, for_s: float) -> void:
	_address = address
	_leave_for(Stage.GOING)
	_show(&"PARTY_TRIP_GAME", &"PARTY_TRIP_CONNECTING")
	_give_up_ms = Time.get_ticks_msec() + int(for_s * 1000.0)
	_try()


# One go at whoever this stage is trying to reach: the game, or the leader.
func _try() -> void:
	var peer: MultiplayerPeer = transport.dial(_address) if stage == Stage.GOING \
			else transport.join()
	if peer == null:
		_try_again()
		return
	NetworkManager.travel_as(transport.party_id(), _players)
	NetworkManager.start_client_transport(peer)
	if stage == Stage.RETURNING:
		_look_for_a_new_leader(transport.leader())


# The connection being tried is to one who may have gone, and takes long to fail.
func _look_for_a_new_leader(tried: int) -> void:
	var move: int = _move
	while move == _move and stage == Stage.RETURNING:
		if transport.leader() != tried:
			_try_again()
			return
		await _tree().create_timer(_FOLLOW_S).timeout


func _try_again() -> void:
	if Time.get_ticks_msec() >= _give_up_ms:
		if stage == Stage.GOING:
			come_home(tr(&"PARTY_TRIP_SERVER_GONE"))
		else:
			_give_up(tr(&"PARTY_TRIP_LOST"))
		return
	_drop_connection()
	if stage == Stage.GOING:
		_screen.set_status(tr(&"PARTY_TRIP_CONNECTING"))
	var move: int = _next_move()
	await _tree().create_timer(_RETRY_S).timeout
	if move != _move:
		return
	if stage == Stage.GOING:
		_try()
	else:
		_reach_home()


func _give_up(why: String) -> void:
	NetworkManager.pending_error = why
	GameManager.return_to_free_play()


# Out of somebody else's game, whoever's word it is.
func come_home(why: String = "") -> void:
	if not is_away():
		return
	if _visits and not why.is_empty():
		_turned_away.append(_address)
	var has_a_party: bool = transport.is_open() and not _comes_late
	_leave_for(Stage.RETURNING)
	if not why.is_empty():
		NetworkManager.pending_error = why
	if has_a_party:
		_find_home()
	elif _cup != Cup.NONE and not _wants_free_play:
		_open_cup_lobby()
	else:
		GameManager.return_to_free_play()


func _find_home() -> void:
	_show(&"PARTY_TRIP_HOME", &"PARTY_TRIP_CONNECTING")
	_lists = false
	_give_up_ms = Time.get_ticks_msec() + int(_FIND_LEADER_S * 1000.0)
	_reach_home()


# Whatever the lobby says now: its leader may have gone, or gone somewhere else, since
# the last try.
func _reach_home() -> void:
	if transport.sent_on() != 0:
		join(transport.sent_on())
	elif transport.is_leader():
		if _joins:
			# Whoever asked him in has left.
			_give_up(tr(&"PARTY_TRIP_LOST"))
			return
		transport.come_home()
		_host_again()
	elif _joins and transport.is_away():
		_follow_to_their_game()
	else:
		_try()


func _follow_to_their_game() -> void:
	var game: PackedStringArray = transport.server()
	if game[0].is_empty():
		# They are on the way there themselves.
		_screen.set_status(tr(&"PARTY_TRIP_WAITING"))
		_try_again()
		return
	NetworkManager.travel_invite = game[1]
	_players = 1
	_connect_to(game[0], _FIND_SERVER_AGAIN_S)
	_comes_late = true


# Listens only once the rink or the lobby is up: a friend who joins ahead of it has
# nothing to be put into.
func _host_again() -> void:
	var move: int = _move
	if _led_by != 0 and _led_by != transport.leader():
		NetworkManager.pending_error = tr(&"PARTY_YOU_LEAD" if transport.members() > 1
				else &"PARTY_LEFT_ALONE")
	_led_by = transport.leader()
	if _cup != Cup.NONE and not _wants_free_play:
		await _open_cup_lobby()
	else:
		NetworkManager.start_free_play()
		_load(Constants.SCENE_HOCKEY)
		await NetworkManager.host_ready
	if move != _move:
		return
	stage = Stage.HOME
	var peer: MultiplayerPeer = transport.host()
	if peer == null:
		_give_up(tr(&"PARTY_TRIP_LOST"))
		return
	NetworkManager.attach_host_transport(peer)
	transport.set_away(false)


# The one the game was started from, as its result left it.
func _open_cup_lobby() -> void:
	NetworkManager.start_offline()
	GameManager.tournament.reopen(_cup == Cup.SEASON)
	stage = Stage.HOME
	await _load(Constants.SCENE_LOBBY)


func _on_connected() -> void:
	if stage == Stage.GOING:
		if _cup != Cup.NONE:
			NetworkManager.hand_over_tournament(
					GameManager.tournament.saved_wire(_cup == Cup.SEASON))
		_screen.set_status(tr(&"PARTY_TRIP_WAITING"))


# Into a match, or onto the leader's ice.
func _on_arrived(config: Dictionary) -> void:
	if stage == Stage.GOING or stage == Stage.RETURNING:
		NetworkManager.pending_game_config = config
		_arrive(Constants.SCENE_HOCKEY)


# Into a lobby that has yet to start: a stranger's, or the leader's.
func _on_lobby_found() -> void:
	if stage == Stage.GOING or stage == Stage.RETURNING:
		_arrive(Constants.SCENE_LOBBY)


func _arrive(scene: String) -> void:
	if stage == Stage.RETURNING and _led_by != 0 and _led_by != transport.leader():
		NetworkManager.pending_error = tr(&"PARTY_NEW_LEADER")
	stage = Stage.PLAYING if stage == Stage.GOING else Stage.HOME
	_led_by = transport.leader()
	_comes_late = false
	_joins = false
	_load(scene)
	if _leads():
		let_friends_in()
	_follow_leader()


# Away, a friend who joins the party's lobby comes to its game.
func let_friends_in() -> void:
	if stage == Stage.PLAYING:
		transport.let_friends_in(_address, _invite_code)


# A member goes where the lobby says: into another, or home. The leader's word reaches
# it in its own time, so he has to have been seen away before he can be seen back.
func _follow_leader() -> void:
	var move: int = _move
	var was_away: bool = false
	while move == _move and transport.is_open():
		if transport.is_leader():
			# From the start, or since the last one left.
			let_friends_in()
			return
		if transport.sent_on() != 0:
			join(transport.sent_on())
			return
		if stage == Stage.PLAYING:
			if transport.is_away():
				was_away = true
			elif was_away:
				come_home()
				return
		await _tree().create_timer(_FOLLOW_S).timeout


func _on_refused(why: String) -> void:
	if stage == Stage.GOING or (stage == Stage.PLAYING and _leads()):
		come_home(why)
	elif stage != Stage.HOME and stage != Stage.FINDING:
		# Out of the party: put out by its leader, or not let in.
		_give_up(why)


func _on_listing(listing: String, is_ours_to_list: bool) -> void:
	if stage != Stage.PLAYING:
		return
	_is_open = true
	if is_ours_to_list and _leads():
		_lists = true
		transport.list(listing, _address)
	elif _lists:
		_lists = false
		transport.unlist()


# A leader who will not wait goes back to be there for the others; anyone else
# leaves the party.
func _on_cancelled() -> void:
	if stage == Stage.FINDING:
		if _search != null:
			_search.cancel()
		_next_move()
		_stop_finding()
	elif stage == Stage.GOING and _took_them:
		come_home()
	else:
		GameManager.return_to_free_play()


# The session was ended from outside the trip: the way back given up on, a cancel.
func _on_session_reset() -> void:
	if _dropping:
		return
	stage = Stage.HOME
	_lists = false
	_joins = false
	_led_by = 0
	_next_move()
	if _search != null:
		_search.cancel()
	if _screen != null:
		_screen.visible = false


func _drop_connection() -> void:
	_dropping = true
	NetworkManager.reset_keeping_lobby()
	_dropping = false


func _leave_for(next: Stage) -> void:
	_next_move()
	_leave_scene.call()
	_drop_connection()
	_is_open = false
	_comes_late = false
	_joins = false
	stage = next


func _next_move() -> int:
	_move += 1
	return _move


func _load(scene: String) -> void:
	_tree().change_scene_to_file(scene)
	await _tree().scene_changed
	if _screen != null and stage != Stage.GOING and stage != Stage.RETURNING:
		_screen.visible = false


# On the root, so that it is still there while one scene replaces another.
func _show(where: StringName, status: StringName) -> void:
	if _screen == null:
		_screen = LoadingScreen.new()
		_screen.cancel_pressed.connect(_on_cancelled)
		_tree().root.add_child(_screen)
	_screen.show_travel(tr(where), tr(status))


# A player alone, or whoever the lobby is with now: the one who took the party there
# may have gone since.
func _leads() -> bool:
	return transport.is_leader() if transport.is_open() else _took_them


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree
