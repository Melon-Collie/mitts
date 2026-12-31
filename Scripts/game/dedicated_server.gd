class_name DedicatedServer
extends Node

# One match on a dedicated server, start to exit (docs/dedicated-server-plan.md).
# Boot adds one in place of the title card when the process was launched as a
# server:
#
#   godot --headless -- --server --match-config=<file.json> [--port=<n>]
#   MITTS_MATCH_CONFIG='<json>' MITTS_PORT=<n> godot --headless -- --server
#
# A config that names players is waited on: the server listens, starts once they
# are there and quits once everyone has gone. It takes nobody else unless the
# config is open, and then only once the match is on. A config of nothing but bots
# starts at once, listens to nobody and quits after GAME_OVER.

const LAUNCH_ARG: String = "--server"
const CONFIG_ARG: String = "--match-config="
const CONFIG_ENV: String = "MITTS_MATCH_CONFIG"
const PORT_ARG: String = "--port="
const PORT_ENV: String = "MITTS_PORT"
const DEFAULT_PORT: int = 24600

# Set by Edgegap on every container: where to ask for this one to be stopped, and
# with what. A process that only exits can be started again by the restart policy.
const STOP_URL_ENV: String = "ARBITRIUM_DELETE_URL"
const STOP_TOKEN_ENV: String = "ARBITRIUM_DELETE_TOKEN"

# Set there too: a JSON object with the city, and Edgegap's name for this server.
const LOCATION_ENV: String = "ARBITRIUM_DEPLOYMENT_LOCATION"
const DEPLOYMENT_ENV: String = "ARBITRIUM_REQUEST_ID"

# What the process exits with, for whatever started it.
const EXIT_OK: int = 0
const EXIT_BAD_CONFIG: int = 2
const EXIT_NEVER_STARTED: int = 3
const EXIT_NO_PORT: int = 4
const EXIT_NOBODY_CAME: int = 5
const EXIT_ABANDONED: int = 6

# The line each finished game's result is printed on, for whatever reads the log.
const RESULT_TAG: String = "[server] result "

# Loading the match scene takes a few seconds on a cold disk; a server still
# without one after this long is not going to get one.
const _START_TIMEOUT_S: float = 60.0
# After GAME_OVER with nobody on, before quitting.
const _RESULT_FLUSH_S: float = 3.0
# How long an empty match waits for someone who lost his connection.
const _EMPTY_S: float = 60.0
# How long the end-of-game screen may sit with no vote reached.
const _POSTGAME_S: float = 300.0
# A game that goes on does so for somebody: with nobody skating for this long the
# server is not kept up for the next one.
const _IDLE_S: float = 300.0
# How often ENet takes a new round trip to judge the next by; its own default.
const _THROTTLE_INTERVAL_MS: int = 5000
# How long everyone has to go once sent home.
const _GOODBYE_S: float = 5.0
const _STOP_REQUEST_S: float = 5.0
# For a leader who is late with the tournament the match is a game of.
const _CUP_WAIT_S: float = 30.0

enum Stage { WAITING, LOADING, PLAYING, POSTGAME, CLOSING, QUITTING }

var _config: MatchConfig = null
var _attendance: ServerAttendance = null
var _stage: Stage = Stage.WAITING
var _stage_since_s: float = 0.0
var _empty_since_s: float = -1.0
var _games_played: int = 0
# Counted by the HUD on a player's machine, which a server has none of.
var _votes: HudRematchVotes = HudRematchVotes.new()
# When any player was last seen skating.
var _skated_s: float = 0.0
# The guest who keeps an open match on the list once its own players have left.
var _lister: int = 0
# Since when everyone has been here but the leader's tournament or season.
var _no_cup_since_s: float = -1.0
# SteamIDs the leader has put out.
var _removed: Dictionary[int, bool] = {}


static func launch_requested() -> bool:
	return LAUNCH_ARG in OS.get_cmdline_user_args()


# The config the process was launched with: a file named on the command line,
# or JSON in the environment. A launch that names neither is a problem, not a
# default match — a server nobody configured should not sit there playing one.
static func read_config() -> MatchConfig:
	var path: String = _launch_value(CONFIG_ARG)
	if not path.is_empty():
		if not FileAccess.file_exists(path):
			return MatchConfig.unusable("no file at %s" % path)
		return MatchConfig.from_json(FileAccess.get_file_as_string(path))
	if OS.has_environment(CONFIG_ENV):
		return MatchConfig.from_json(OS.get_environment(CONFIG_ENV))
	return MatchConfig.unusable("none given: pass %s<file> or set %s" % [CONFIG_ARG, CONFIG_ENV])


# What its telemetry row is filed under, in place of a player's name: the city and
# the deployment, or just "server" anywhere but on Edgegap.
static func where_it_runs() -> String:
	var parts: PackedStringArray = ["server"]
	var json := JSON.new()
	if json.parse(OS.get_environment(LOCATION_ENV)) == OK and json.data is Dictionary:
		parts.append(str((json.data as Dictionary).get("city", "")))
	parts.append(OS.get_environment(DEPLOYMENT_ENV))
	return " ".join(parts).strip_edges().left(64)


# Makes this machine a server for `config`'s match, with the bots seated.
static func set_up(config: MatchConfig) -> void:
	NetworkManager.start_server()
	NetworkManager.match_config = config
	NetworkManager.pending_team_options = config.team_options
	for seat: MatchConfig.Seat in config.bot_seats():
		NetworkManager.send_bot_slot(seat.slot_key(), true)
	# About a tick a frame. Slower, and the ticks a frame owes run back to back
	# and their snapshots leave in one clump.
	Engine.max_fps = Engine.physics_ticks_per_second


# The match scene loads on the next frame, here and on everyone connected.
static func start_match(config: MatchConfig) -> void:
	var start: Dictionary = config.to_game_start()
	NetworkManager.send_game_start(start, true, config.goes_on)
	NetworkManager.pending_game_config = start
	(Engine.get_main_loop() as SceneTree).change_scene_to_file(Constants.SCENE_HOCKEY)


func _ready() -> void:
	_config = read_config()
	if not _config.problem().is_empty():
		push_error("[server] bad match config: %s" % _config.problem())
		_quit(EXIT_BAD_CONFIG)
		return
	if _config.game_id.is_empty():
		_config.game_id = PlayerPrefs.generate_uuid()
	print("[server] %s: %dv%d, %d bots, %d seats for players" % [
			_config.game_id, _config.team_size, _config.team_size,
			_config.bot_seats().size(), _config.human_seats().size()])
	_attendance = ServerAttendance.new(_config, _now_s())
	NetworkManager.host_ready.connect(_on_match_up, CONNECT_ONE_SHOT)
	NetworkManager.peer_disconnected.connect(_on_peer_left)
	NetworkManager.party_home_requested.connect(_on_party_home_requested)
	NetworkManager.removal_requested.connect(_on_removal_requested)
	NetworkManager.tournament_handed_over.connect(_on_cup_handed_over)
	NetworkManager.sent_party_home.connect(_enter.bind(Stage.CLOSING))
	GameManager.game_over.connect(_on_game_over)
	GameManager.game_reset.connect(_on_rematch)
	_count_votes()
	set_up(_config)
	_enter(Stage.WAITING)
	if not _config.human_seats().is_empty() and not _listen():
		_quit(EXIT_NO_PORT)


func _process(_delta: float) -> void:
	var in_stage_s: float = _now_s() - _stage_since_s
	match _stage:
		Stage.WAITING:
			_check_the_door()
		Stage.LOADING:
			if in_stage_s >= _START_TIMEOUT_S:
				push_error("[server] the match scene never came up")
				_quit(EXIT_NEVER_STARTED)
		Stage.PLAYING:
			_look_for_skating()
			if _gone_for_s() >= _EMPTY_S:
				_finish()
		Stage.POSTGAME:
			if _attendance.is_empty():
				if in_stage_s >= _RESULT_FLUSH_S:
					_finish()
			elif _config.goes_on:
				if in_stage_s >= GameRules.GAME_OVER_PRESENT_DELAY_S \
						+ GameRules.NEXT_GAME_COUNTDOWN_S:
					_play_on()
			elif in_stage_s >= _POSTGAME_S:
				NetworkManager.send_party_home()
		Stage.CLOSING:
			if _attendance.is_empty() or in_stage_s >= _GOODBYE_S:
				_finish()


func _check_the_door() -> void:
	match _attendance.step(_now_s()):
		ServerAttendance.Step.START:
			if not _config.cup or GameManager.tournament.is_active():
				_start()
			elif _no_cup_since_s < 0.0:
				_no_cup_since_s = _now_s()
			elif _now_s() - _no_cup_since_s >= _CUP_WAIT_S:
				print("[server] nobody brought the tournament")
				NetworkManager.send_party_home()
		ServerAttendance.Step.GIVE_UP:
			print("[server] nobody came")
			_quit(EXIT_NOBODY_CAME)


# He sends it again if he drops and comes back, when this copy may be ahead of his.
func _on_cup_handed_over(peer_id: int, data: Dictionary) -> void:
	if not _config.cup or not _is_leader(peer_id) or GameManager.tournament.is_active():
		return
	if not GameManager.tournament.play_for_leader(data, _config.human_seats()[0].team_id):
		push_error("[server] the leader's tournament has no game to play")
		NetworkManager.send_party_home()


func _listen() -> bool:
	var port: int = _port()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, GameRules.MAX_CONNECTIONS)
	if err != OK:
		push_error("[server] could not listen on %d: %s" % [port, error_string(err)])
		return false
	peer.peer_connected.connect(_on_connected)
	NetworkManager.join_gate = _refuse
	NetworkManager.may_list = _may_list
	NetworkManager.attach_host_transport(peer)
	print("[server] listening on %d" % port)
	return true


func _on_connected(peer_id: int) -> void:
	send_everything((multiplayer.multiplayer_peer as ENetMultiplayerPeer).get_peer(peer_id))


# Both ends of a connection, this one and the player's. ENet answers a delay by throwing
# unreliable packets away before they are sent, two in 32 for each acknowledgement that
# comes back late, so a delay of a few tens of ms during a whistle's burst of reliable
# messages takes nearly every snapshot and input with it. What the game sends is small
# and steady, and sending less of it empties no queue.
static func send_everything(connection: ENetPacketPeer) -> void:
	connection.throttle_configure(_THROTTLE_INTERVAL_MS, ENetPacketPeer.PACKET_THROTTLE_SCALE, 0)


# NetworkManager.join_gate, before the joiner is announced to anyone.
func _refuse(peer_id: int, steam_id: int, invite: String) -> String:
	if _removed.has(steam_id):
		return "You were removed from this game."
	if not _attendance.is_named(steam_id):
		if not _config.lets_in(invite) or steam_id == 0:
			return "This game is for other players."
		if not _stage in [Stage.PLAYING, Stage.POSTGAME, Stage.CLOSING]:
			return "This game is still starting."
	if _stage == Stage.CLOSING:
		return "This game is over."
	var replaced: int = _attendance.arrive(steam_id, peer_id, _now_s())
	print("[server] a player is here, %d of the %d it was started for and %d more" % [
			_attendance.named_peers().size(),
			_config.human_seats().size() + _config.watchers.size(),
			_attendance.guest_peers().size()])
	if replaced != 0:
		NetworkManager.drop_replaced_peer(replaced)
	return ""


func _start() -> void:
	_enter(Stage.LOADING)
	var slots: Dictionary = {}
	for steam_id: int in _attendance.present():
		var seat: MatchConfig.Seat = _attendance.seat_of(steam_id)
		var peer_id: int = _attendance.present()[steam_id]
		slots[peer_id] = PartySession.slot_row(peer_id, GameRules.SPECTATOR_TEAM_ID, 0) \
				if seat == null \
				else PartySession.slot_row(peer_id, seat.team_id, seat.team_slot)
	NetworkManager.pending_lobby_slots = slots
	start_match(_config)


# GameManager has spawned whoever was here at the start. Someone may have come
# or gone while the scene loaded.
func _on_match_up() -> void:
	_enter(Stage.PLAYING)
	print("[server] playing")
	var here: PackedInt32Array = NetworkManager.connected_peer_ids()
	for peer_id: int in GameManager.get_players():
		if not (GameManager.get_players()[peer_id] as PlayerRecord).is_bot and not peer_id in here:
			GameManager.on_player_disconnected(peer_id)
	_hold_open_seats()
	for steam_id: int in _attendance.present():
		var peer_id: int = _attendance.present()[steam_id]
		if GameManager.get_players().has(peer_id) or GameManager.is_spectator_peer(peer_id):
			continue
		if _attendance.seat_of(steam_id) == null:
			# He came to watch, after the match had been dealt out.
			NetworkManager.pending_lobby_slots[peer_id] = \
					PartySession.slot_row(peer_id, GameRules.SPECTATOR_TEAM_ID, 0)
		GameManager.on_player_connected(peer_id)


# For the players named here who are not in their seats: for as long as a dropped
# player's is, or all match where nobody else may join.
func _hold_open_seats() -> void:
	for seat: MatchConfig.Seat in _config.human_seats():
		if not GameManager.get_players().has(_attendance.present().get(seat.steam_id, 0)):
			GameManager.hold_seat(seat.steam_id, seat.team_id, seat.team_slot)


func _on_peer_left(peer_id: int) -> void:
	_attendance.leave(peer_id, _now_s())


# Anyone who joined an open match on his own plays on. Whoever joined one that is
# not was invited, and is in the party.
func _on_party_home_requested(peer_id: int) -> void:
	if not _is_leader(peer_id):
		return
	if not _config.open or _attendance.guest_peers().is_empty():
		NetworkManager.send_party_home()
	else:
		NetworkManager.send_home(_attendance.named_peers())


func _on_removal_requested(by_peer_id: int, peer_id: int) -> void:
	if not _is_leader(by_peer_id) or by_peer_id == peer_id:
		return
	_removed[NetworkManager.get_peer_steam_id(peer_id)] = true
	NetworkManager.kick_peer(peer_id, "You were removed from this game.")


# While anyone the match was started with is here, whichever of them has the
# party's lobby lists it (PartyTransport). After that one guest does, and keeps
# doing it until he leaves: one with a lobby of his own to list it under.
func _may_list(peer_id: int) -> bool:
	if not _attendance.named_peers().is_empty():
		return peer_id in _attendance.named_peers()
	var guests: Array[int] = _attendance.guest_peers()
	if not _lister in guests:
		var leading: Array[int] = guests.filter(func(guest: int) -> bool:
			return NetworkManager.get_peer_party(guest) \
					in [0, NetworkManager.get_peer_steam_id(guest)])
		_lister = 0 if guests.is_empty() else (guests if leading.is_empty() else leading)[0]
	return peer_id == _lister


func _look_for_skating() -> void:
	for record: PlayerRecord in GameManager.get_players().values():
		var controller := record.controller as RemoteController
		if controller != null and not record.is_bot and controller.is_steering():
			_skated_s = _now_s()
			return


func _play_on() -> void:
	if _now_s() - _skated_s >= _IDLE_S:
		print("[server] nobody is playing")
		NetworkManager.send_party_home()
	else:
		GameManager.reset_game()


func _is_leader(peer_id: int) -> bool:
	return _config.leader != 0 and NetworkManager.get_peer_steam_id(peer_id) == _config.leader


func _on_game_over() -> void:
	_games_played += 1
	print(RESULT_TAG + JSON.stringify(GameManager.match_result()))
	_enter(Stage.POSTGAME)
	_votes.reset()


func _count_votes() -> void:
	NetworkManager.rematch_vote_changed.connect(_votes.on_vote_changed)
	NetworkManager.peer_disconnected.connect(_votes.on_peer_disconnected)
	_votes.resolved.connect(_on_vote_resolved)


func _on_vote_resolved(choice: int) -> void:
	if _stage != Stage.POSTGAME:
		return
	# A tournament game is played once.
	if choice == RematchVoteRules.Choice.REMATCH and not _config.cup:
		GameManager.reset_game()
	else:
		GameManager.return_to_lobby()


func _on_rematch() -> void:
	# The last vote standing as everyone goes home.
	if _stage == Stage.CLOSING:
		return
	_enter(Stage.PLAYING)
	# In an open match somebody else has them by now.
	if not _config.open:
		_hold_open_seats()


# Seconds since the last player left; 0 with one on, or for a match of bots.
func _gone_for_s() -> float:
	if not _attendance.is_empty() or _config.human_seats().is_empty():
		_empty_since_s = -1.0
		return 0.0
	if _empty_since_s < 0.0:
		_empty_since_s = _now_s()
	return _now_s() - _empty_since_s


func _finish() -> void:
	print("[server] done, games played: %d" % _games_played)
	# Files the telemetry of a game nobody finished; a finished one has been.
	GameManager.on_scene_exit()
	_enter(Stage.QUITTING)
	await get_tree().create_timer(_RESULT_FLUSH_S).timeout
	_quit(EXIT_OK if _games_played > 0 else EXIT_ABANDONED)


func _quit(code: int) -> void:
	_enter(Stage.QUITTING)
	var url: String = OS.get_environment(STOP_URL_ENV)
	if not url.is_empty():
		var http := HTTPRequest.new()
		http.timeout = _STOP_REQUEST_S
		add_child(http)
		if http.request(url, ["Authorization: " + OS.get_environment(STOP_TOKEN_ENV)],
				HTTPClient.METHOD_DELETE) == OK:
			await http.request_completed
	get_tree().quit(code)


func _enter(stage: Stage) -> void:
	_stage = stage
	_stage_since_s = _now_s()


static func _now_s() -> float:
	return Time.get_ticks_msec() / 1000.0


static func _port() -> int:
	var given: String = _launch_value(PORT_ARG)
	if given.is_empty():
		given = OS.get_environment(PORT_ENV)
	return given.to_int() if not given.is_empty() else DEFAULT_PORT


static func _launch_value(arg: String) -> String:
	for given: String in OS.get_cmdline_user_args():
		if given.begins_with(arg):
			return given.trim_prefix(arg)
	return ""
