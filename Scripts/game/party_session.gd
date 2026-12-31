class_name PartySession
extends RefCounted

# A party: free play with its Steam lobby open to friends, on the leader's
# machine (docs/dedicated-server-plan.md, §4). The transport opened here outlives
# the scene, so the same people move together into a custom lobby and back.
# Everything that moves the party is the leader's.

signal changed

# To a game on a server and back.
var trip: PartyTrip = null

var _roster: Callable = Callable()
var _leave_scene: Callable = Callable()


# `roster` returns the lobby roster rows of everyone in the session;
# `leave_scene` tears the running world down and keeps the session.
func _init(roster: Callable, leave_scene: Callable) -> void:
	_roster = roster
	_leave_scene = leave_scene
	trip = PartyTrip.new(leave_scene)
	NetworkManager.host_lobby_ready.connect(changed.emit)
	NetworkManager.peer_joined.connect(func(_id: int) -> void: changed.emit())
	NetworkManager.peer_disconnected.connect(func(_id: int) -> void: changed.emit())
	NetworkManager.player_look_changed.connect(func(_id: int) -> void: changed.emit())
	NetworkManager.party_free_play_received.connect(_enter_free_play)
	NetworkManager.game_started.connect(_on_game_started)


func is_open() -> bool:
	return NetworkManager.is_free_play_mode and not NetworkManager.is_offline_mode


func is_leader() -> bool:
	return is_open() and NetworkManager.is_host


func is_member() -> bool:
	return is_open() and not NetworkManager.is_host


func has_others() -> bool:
	return is_open() and not NetworkManager.connected_peer_ids().is_empty()


# How many other people are in this session. A server is a peer and not a person.
func other_players() -> int:
	return maxi(NetworkManager.connected_peer_ids().size() - (1 if trip.is_away() else 0), 0)


# In a lobby or a match too: whether this machine hosts anyone else, who then
# goes where it goes. The leader of a party at a server still does.
func leads_others() -> bool:
	if trip.is_away():
		return trip.leads_others()
	return NetworkManager.is_host and not NetworkManager.connected_peer_ids().is_empty()


# Everyone on the ice as peer_id, player_name and jersey_number, the leader first.
func members() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row: Array in _roster.call():
		var member: Dictionary = {"peer_id": row[0], "player_name": row[3], "jersey_number": row[5]}
		if row[0] == 1:
			out.push_front(member)
		else:
			out.append(member)
	return out


# Opens the session to friends. NetworkManager.host_lobby_ready or
# host_lobby_failed answers.
func open() -> void:
	if NetworkManager.is_free_play_mode and NetworkManager.is_offline_mode:
		NetworkManager.attach_online(false)


# Leader: everyone into a lobby. `begin` starts the tournament or season it is
# for, ahead of the seating: that decides the size and puts everyone on one side.
func take_to_lobby(begin: Callable = Callable()) -> void:
	if not is_leader():
		return
	if begin.is_valid():
		begin.call()
	var cup: TournamentState = GameManager.tournament.active
	var rows: Array = _roster.call()
	var team_size: int = lobby_size(rows.size(), PlayerPrefs.preferred_team_size, cup)
	NetworkManager.pending_team_size = team_size
	NetworkManager.pending_rule_set = PlayerPrefs.preferred_rule_set
	# The lobby moves a cup's players across together when their club is away.
	var seats: Dictionary[int, Vector2i] = _seats(team_size,
			PartySeats.BOTH_SIDES if cup == null else StandardGame.PARTY_SIDES)
	for row: Array in rows:
		var spot: Vector2i = seats.get(row[0], Vector2i(row[1], row[2]))
		row[1] = spot.x
		row[2] = spot.y
	NetworkManager.send_lobby_settings(NetworkManager.pending_num_periods,
			NetworkManager.pending_period_duration, NetworkManager.pending_ot_enabled,
			NetworkManager.pending_rule_set, NetworkManager.pending_team_size,
			PlayerPrefs.bot_difficulty, PlayerPrefs.goalie_difficulty,
			NetworkManager.pending_fighting, NetworkManager.pending_drop_in)
	NetworkManager.send_return_to_lobby_to_all(rows)


# A tournament's or season's own size (`cup`), or for a custom game the leader's
# usual one, larger if the party needs it.
static func lobby_size(players: int, preferred: int, cup: TournamentState) -> int:
	return cup.team_size if cup != null else PartySeats.lobby_team_size(players, preferred)


# From free play straight into a new Quick Play game, with whoever is here and bots:
# on a server if there is one, and on this machine if not. Anyone may join it if
# there is a Steam to find it on.
func start_standard(team_size: int, difficulty: int) -> void:
	if not NetworkManager.is_free_play_mode or not NetworkManager.is_host \
			or trip.stage != PartyTrip.Stage.HOME:
		return
	var hosted: MatchConfig = _standard_config(team_size, difficulty)
	_give_seats_to_players(hosted)
	hosted.open = SteamManager.is_available
	if await go_to_a_server(hosted):
		return
	if SteamManager.is_available:
		await _open_to_everyone()
	# Someone may have joined, left or taken everyone elsewhere while it asked.
	if NetworkManager.is_free_play_mode and NetworkManager.is_host and not trip.is_away():
		var config: MatchConfig = _standard_config(team_size, difficulty)
		config.open = SteamManager.is_lobby_public
		_play_standard_here(config)


# Leader: everyone to a server playing `config`. False when there is none, with
# everybody where they were.
func go_to_a_server(config: MatchConfig) -> bool:
	return MatchServers.can_host(config) and await trip.go_to_a_server(config)


# Leader: puts a player out of the party, or of the match.
func remove(peer_id: int, why: String) -> void:
	if trip.is_away():
		NetworkManager.ask_to_remove(peer_id)
	else:
		NetworkManager.kick_peer(peer_id, why)


func may_remove() -> bool:
	return NetworkManager.is_host or trip.may_remove_players()


# Leader, in free play: onto the public list, with a lobby made for it if there is
# none. Without Steam it stays as it was.
func _open_to_everyone() -> void:
	if NetworkManager.is_offline_mode:
		var refused: Array[bool] = [false]
		var on_refused: Callable = func(_why: String) -> void: refused[0] = true
		NetworkManager.host_lobby_failed.connect(on_refused, CONNECT_ONE_SHOT)
		open()
		while NetworkManager.is_free_play_mode and NetworkManager.is_offline_mode \
				and not refused[0]:
			await (Engine.get_main_loop() as SceneTree).process_frame
		if NetworkManager.host_lobby_failed.is_connected(on_refused):
			NetworkManager.host_lobby_failed.disconnect(on_refused)
	if NetworkManager.is_free_play_mode and not NetworkManager.is_offline_mode:
		SteamManager.set_lobby_visibility(true)


func _standard_config(team_size: int, difficulty: int) -> MatchConfig:
	return StandardGame.config(team_size, difficulty,
			NetworkManager.pending_home_color_slot, NetworkManager.pending_away_color_slot,
			PlayerPrefs.generate_uuid())


# By SteamID, for a server. A player without one leaves the config unusable, so
# the game stays here.
func _give_seats_to_players(config: MatchConfig) -> void:
	var seats: Dictionary[int, Vector2i] = _seats(config.team_size, StandardGame.PARTY_SIDES)
	for peer_id: int in seats:
		config.seat_player(seats[peer_id].x, seats[peer_id].y, SteamManager.steam_id
				if peer_id == NetworkManager.local_peer_id()
				else NetworkManager.get_peer_steam_id(peer_id))
	config.leader = SteamManager.steam_id
	config.fill_with_bots()


func _play_standard_here(config: MatchConfig) -> void:
	var seats: Dictionary[int, Vector2i] = _seats(config.team_size, StandardGame.PARTY_SIDES)
	NetworkManager.match_config = config
	NetworkManager.pending_lobby_slots = _slots(seats)
	for key: int in StandardGame.bot_seats(seats.values(), config.team_size):
		NetworkManager.send_bot_slot(key, true)
	NetworkManager.send_game_start(config.to_game_start(), true, config.goes_on)


# Leader, from a lobby or a match: everyone still connected back to free play.
func bring_back() -> void:
	if not NetworkManager.is_host or NetworkManager.is_offline_mode:
		return
	# A lobby opened to the public closes to it again.
	SteamManager.set_lobby_visibility(false)
	NetworkManager.send_party_free_play(_slots(_seats(PlayerRules.MAX_PER_TEAM)))


# Every machine, the leader's included.
func _enter_free_play() -> void:
	_leave_scene.call()
	(Engine.get_main_loop() as SceneTree).change_scene_to_file(Constants.SCENE_HOCKEY)


# A game started out of free play; the lobby takes its own (LobbyManager).
func _on_game_started(config: Dictionary) -> void:
	if not NetworkManager.is_free_play_mode:
		return
	NetworkManager.is_free_play_mode = false
	_leave_scene.call()
	NetworkManager.pending_game_config = config
	(Engine.get_main_loop() as SceneTree).change_scene_to_file(Constants.SCENE_HOCKEY)


func _slots(seats: Dictionary[int, Vector2i]) -> Dictionary:
	var slots: Dictionary = {}
	for peer_id: int in seats:
		slots[peer_id] = slot_row(peer_id, seats[peer_id].x, seats[peer_id].y)
	return slots


# A connected player's entry in NetworkManager.pending_lobby_slots.
static func slot_row(peer_id: int, team_id: int, team_slot: int) -> Dictionary:
	return {
		"team_id": team_id,
		"team_slot": team_slot,
		"player_name": NetworkManager.get_peer_name(peer_id),
		"is_left_handed": NetworkManager.get_peer_handedness(peer_id),
		"jersey_number": NetworkManager.get_peer_number(peer_id),
	}


func _seats(team_size: int,
		sides: Array[int] = PartySeats.BOTH_SIDES) -> Dictionary[int, Vector2i]:
	var peers: Array[int] = [NetworkManager.local_peer_id()]
	var positions: Dictionary[int, int] = {}
	peers.append_array(Array(NetworkManager.connected_peer_ids()))
	for peer_id: int in peers:
		positions[peer_id] = NetworkManager.get_peer_position(peer_id)
	return PartySeats.seat(peers, positions, team_size, sides)
