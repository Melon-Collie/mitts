class_name PartyTrip
extends RefCounted

# A party's trip to a game on a server and back (docs/dedicated-server-plan.md,
# §10). Everyone keeps the party's Steam lobby and changes what they are
# connected to: the leader's machine, then the server, then the leader's again.
# A player alone makes the same trip with no lobby to come back to, and so does
# somebody who found the game on the Open Games screen (docs/open-games-plan.md).

# FINDING is the leader's alone, still in free play with the others.
enum Stage { HOME, FINDING, GOING, PLAYING, RETURNING }
# What the game is the next one of, out of the leader's own saves.
enum Cup { NONE, TOURNAMENT, SEASON }

# A server's address is handed out before the game on it has finished booting.
const _FIND_SERVER_S: float = 60.0
# One that is known to be up is not booting.
const _FIND_SERVER_AGAIN_S: float = 15.0
# The leader's machine has the rink to load before it listens again.
const _FIND_LEADER_S: float = 40.0
const _RETRY_S: float = 1.0
# How often a visitor looks whether the leader has gone home.
const _FOLLOW_S: float = 1.0
# For the address to leave before the connection it goes out on closes.
const _SEND_OFF_S: float = 0.5

var stage: Stage = Stage.HOME
var transport: PartyTransport = PartyTransport.new()

var _leave_scene: Callable = Callable()
var _screen: LoadingScreen = null
var _host: String = ""
var _port: int = 0
var _leads: bool = false
var _give_up_ms: int = 0
# Which move is under way, so that a timer from an earlier one does nothing.
var _move: int = 0
var _dropping: bool = false
var _search: MatchServers = null
# On the way to a game the party is already at, or that is somebody else's: not
# getting in leaves nobody to go home with.
var _comes_late: bool = false
# Anyone may join the game this is at.
var _is_open: bool = false
# The game at the server is somebody else's.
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
# Servers that would not have this party, or were not there.
var _turned_away: Array[String] = []


# `leave_scene` tears the running world down and keeps the session.
func _init(leave_scene: Callable) -> void:
	_leave_scene = leave_scene
	NetworkManager.sent_to_server.connect(_on_sent_to_server)
	NetworkManager.invited_to_server.connect(_join_at)
	NetworkManager.called_home.connect(_come_home)
	NetworkManager.listing_received.connect(_on_listing)
	NetworkManager.client_connected.connect(_on_connected)
	NetworkManager.game_started.connect(_on_arrived)
	NetworkManager.join_in_progress.connect(_on_arrived)
	NetworkManager.lobby_roster_synced.connect(_on_lobby_found.unbind(1))
	NetworkManager.join_rejected.connect(_on_refused)
	NetworkManager.session_reset.connect(_on_session_reset)


func is_away() -> bool:
	return stage != Stage.HOME and stage != Stage.FINDING


# At a server, as the one who may end the game for everybody.
func leads_others() -> bool:
	return _leads and stage == Stage.PLAYING and _others_here()


# At a server, whether the tournament or season it plays is this machine's.
func brings_a_cup() -> bool:
	return _cup != Cup.NONE and is_away()


# At a server, whether the match goes on for the others when the party leaves.
func is_open_game() -> bool:
	return _is_open and stage == Stage.PLAYING


# At a server, as the one it takes this from.
func may_remove_players() -> bool:
	return _leads and not _visits and stage == Stage.PLAYING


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
	go(address.get_slice(":", 0), address.get_slice(":", 1).to_int())
	return true


func _stop_finding() -> void:
	stage = Stage.HOME
	transport.set_away(false)
	_screen.visible = false


# Leader, from free play: everyone to the server at this address. `visits`: to a
# game that is somebody else's.
func go(host: String, port: int, visits: bool = false) -> void:
	if is_away() or not NetworkManager.is_host:
		return
	_leads = true
	_visits = visits
	_wants_free_play = false
	if visits:
		_cup = Cup.NONE
	stage = Stage.GOING
	transport.set_away(true)
	if not NetworkManager.connected_peer_ids().is_empty():
		NetworkManager.send_party_to_server(host, port, visits)
		var move: int = _next_move()
		await _tree().create_timer(_SEND_OFF_S).timeout
		if move != _move:
			return
	_connect_to(host, port, _FIND_SERVER_AGAIN_S if visits else _FIND_SERVER_S)


# From the Open Games screen: to somebody else's game, with the party if there is
# one.
func visit(host: String, port: int) -> void:
	if NetworkManager.connected_peer_ids().is_empty():
		transport.leave()
		_join_at(host, port)
		_visits = true
	else:
		go(host, port, true)


# To a game under way at this address.
func _join_at(host: String, port: int) -> void:
	_leads = false
	_cup = Cup.NONE
	_visits = false
	_connect_to(host, port, _FIND_SERVER_AGAIN_S)
	_comes_late = true


# Out of the server's game: the leader takes everyone, a member goes alone and
# leaves the party.
func leave() -> void:
	if _leads and _visits and stage == Stage.PLAYING:
		# Nobody at the server is his to send; his party sees him go.
		_come_home()
	elif _leads and stage == Stage.PLAYING:
		_wants_free_play = true
		NetworkManager.ask_party_home()
	else:
		GameManager.return_to_free_play()


# The connection failed or was lost. False when that is not this trip's to
# answer.
func take_loss() -> bool:
	match stage:
		Stage.HOME, Stage.FINDING:
			return false
		Stage.PLAYING:
			# The server keeps his seat.
			_connect_to(_host, _port, _FIND_SERVER_AGAIN_S)
		_:
			_try_again()
	return true


func _on_sent_to_server(host: String, port: int, visits: bool) -> void:
	_leads = false
	_cup = Cup.NONE
	_visits = visits
	_connect_to(host, port, _FIND_SERVER_AGAIN_S if visits else _FIND_SERVER_S)


func _connect_to(host: String, port: int, for_s: float) -> void:
	_host = host
	_port = port
	_leave_for(Stage.GOING)
	_show(&"PARTY_TRIP_GAME", &"PARTY_TRIP_CONNECTING")
	_give_up_ms = Time.get_ticks_msec() + int(for_s * 1000.0)
	_try()


# One go at whoever this stage is trying to reach: the server or the leader.
func _try() -> void:
	var peer: MultiplayerPeer = _server_peer() if stage == Stage.GOING else transport.join()
	if peer == null:
		_try_again()
		return
	NetworkManager.start_client_transport(peer)


func _server_peer() -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_client(_host, _port) == OK else null


func _try_again() -> void:
	if Time.get_ticks_msec() >= _give_up_ms:
		if stage == Stage.GOING:
			_come_home(tr(&"PARTY_TRIP_SERVER_GONE"))
			return
		NetworkManager.pending_error = tr(&"PARTY_TRIP_LOST")
		GameManager.return_to_free_play()
		return
	_drop_connection()
	if stage == Stage.GOING:
		_screen.set_status(tr(&"PARTY_TRIP_CONNECTING"))
	var move: int = _next_move()
	await _tree().create_timer(_RETRY_S).timeout
	if move == _move:
		_try()


func _come_home(why: String = "") -> void:
	if not is_away():
		return
	if stage == Stage.GOING and _visits and not why.is_empty():
		_turned_away.append("%s:%d" % [_host, _port])
	var has_a_party: bool = transport.is_open() and not _comes_late
	_leave_for(Stage.RETURNING)
	if not why.is_empty():
		NetworkManager.pending_error = why
	if not has_a_party:
		if _cup != Cup.NONE and not _wants_free_play:
			_open_cup_lobby()
		else:
			GameManager.return_to_free_play()
		return
	_show(&"PARTY_TRIP_HOME", &"PARTY_TRIP_CONNECTING")
	_lists = false
	if transport.is_leader():
		transport.unlist()
		_host_again()
		return
	_give_up_ms = Time.get_ticks_msec() + int(_FIND_LEADER_S * 1000.0)
	_try()


# Listens only once the rink or the lobby is up: a friend who joins ahead of it has
# nothing to be put into.
func _host_again() -> void:
	var move: int = _move
	if _cup != Cup.NONE and not _wants_free_play:
		await _open_cup_lobby()
	else:
		NetworkManager.start_free_play()
		_load_rink()
		await NetworkManager.host_ready
	if move != _move:
		return
	stage = Stage.HOME
	var peer: MultiplayerPeer = transport.host()
	if peer == null:
		NetworkManager.pending_error = tr(&"PARTY_TRIP_LOST")
		GameManager.return_to_free_play()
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


# Into the server's match, or onto the leader's ice.
func _on_arrived(config: Dictionary) -> void:
	if stage != Stage.GOING and stage != Stage.RETURNING:
		return
	stage = Stage.PLAYING if stage == Stage.GOING else Stage.HOME
	_comes_late = false
	NetworkManager.pending_game_config = config
	_load_rink()
	if stage == Stage.PLAYING and _leads and not _visits and not _invite_code.is_empty():
		transport.let_friends_in("%s:%d" % [_host, _port], _invite_code)
	if stage == Stage.PLAYING and _visits and not _leads and transport.is_open():
		_follow_leader_home()


# Home is the lobby of the leader's tournament or season.
func _on_lobby_found() -> void:
	if stage == Stage.RETURNING:
		stage = Stage.HOME
		_load(Constants.SCENE_LOBBY)


# The leader's word reaches a lobby in its own time, so he has to have been seen
# away before he can be seen back.
func _follow_leader_home() -> void:
	var move: int = _move
	var was_away: bool = false
	while move == _move and stage == Stage.PLAYING:
		if transport.is_away():
			was_away = true
		elif was_away:
			_come_home()
			return
		await _tree().create_timer(_FOLLOW_S).timeout


func _on_refused(why: String) -> void:
	if stage == Stage.GOING:
		_come_home(why)
	elif stage == Stage.PLAYING:
		# Put out by the leader, who is still there.
		NetworkManager.pending_error = why
		GameManager.return_to_free_play()
	elif stage == Stage.RETURNING:
		GameManager.return_to_free_play()


func _on_listing(listing: String, is_ours_to_list: bool) -> void:
	if stage != Stage.PLAYING:
		return
	_is_open = true
	if is_ours_to_list:
		_lists = true
		transport.list(listing, "%s:%d" % [_host, _port], _leads or _visits)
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
	elif stage == Stage.GOING and _leads:
		_come_home()
	else:
		GameManager.return_to_free_play()


# The session was ended from outside the trip: an invite accepted, the way back
# given up on, a cancel.
func _on_session_reset() -> void:
	if _dropping:
		return
	stage = Stage.HOME
	_lists = false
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
	stage = next


func _next_move() -> int:
	_move += 1
	return _move


func _load_rink() -> void:
	_load(Constants.SCENE_HOCKEY)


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


# A client is told of every other client; the server itself is peer 1.
func _others_here() -> bool:
	return NetworkManager.connected_peer_ids().size() > 1


func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree
