extends Node

# The `party` scenario of tools/net_pair.gd: a leader and a friend, each its own
# process, walked through everything a party does over loopback. The friend joins
# the leader's free play, they go to a custom lobby together, play its match,
# come back to free play together, play a standard game against bots and come back
# from that, and the leader leaves the party to the friend. Each side
# prints where it is at every stop, and the friend skates at both free-play ones,
# so the two copies of him can be compared.

const FileLobby = preload("res://tools/file_lobby.gd")
const LEADER_ID: int = FileLobby.FIRST_ID
const FRIEND_ID: int = LEADER_ID + 1

const _LOG: String = "[net-pair] %s"
const _TIMEOUT_S: float = 40.0
# Both sides are at a stop within this long of the first one there.
const _SETTLE_S: float = 2.5
const _SKATE_S: float = 2.0

# party-cup and party-season instead start one from the leader's menu, play its
# game, come back to free play and continue it. It is 3v3 though the leader's own
# lobbies are 5v5, and everyone plays defense: a seat 3v3 does not have.
const _RUNS: Dictionary[String, StringName] = {
	"party-cup": &"_on_tournament_continue_pressed",
	"party-season": &"_on_season_continue_pressed",
}
const _DEFENSE: int = 3
# What each side changes its player to in the party, and the friend's in a match.
const _FRIEND_NUMBER: int = 77
const _LEADER_NUMBER: int = 31
const _LATE_NUMBER: int = 55
const _SEASON_LENGTH: int = 11

var _role: String = ""
var _lobbies: FileLobby = null


func begin(role: String, port: int, opts: Dictionary) -> void:
	_role = role
	play_as(LEADER_ID if role == "host" else FRIEND_ID, "", port, opts)
	var run: String = opts.scenario
	if _RUNS.has(run):
		PlayerPrefs.preferred_team_size = 5
		PlayerPrefs.preferred_position = _DEFENSE
	if role == "host":
		if await _open_party():
			if _RUNS.has(run):
				await _lead_run(run)
			else:
				await _lead()
	elif await _join_party(LEADER_ID):
		if _RUNS.has(run):
			await _follow_run()
		else:
			await _follow()
	get_tree().quit()


func play_as(steam_id: int, player_name: String, port: int, opts: Dictionary) -> void:
	SteamManager.steam_id = steam_id
	if not player_name.is_empty():
		PlayerPrefs.player_name = player_name
		NetworkManager.local_player_name = player_name
	_lobbies = FileLobby.new(opts.out, port)
	GameManager.party.trip.transport = _lobbies


func _lead_run(run: String) -> void:
	var draft := TournamentState.new()
	draft.player_club = TeamColorRegistry.DEFAULT_AWAY_SLOT
	draft.team_size = 3
	var menu: SideMenu = _find(get_tree().current_scene, SideMenu) as SideMenu
	if run == "party-season":
		menu.call("_start_season", draft, _SEASON_LENGTH)
	else:
		menu.call("_start_tournament", draft)
	if not await _until("the lobby", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S * 2.0)
	_say("lobby")
	_lobby().call("_on_start_pressed")
	if not await _until("the match", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S)
	_say("match")
	await _wait(_SETTLE_S)
	GameManager.leave_for_free_play()
	if not await _until("free play again", func() -> bool:
			return _on_ice() and GameManager.party.members().size() == 2):
		return
	await _wait(_SETTLE_S * 2.0)
	_say("back")
	(_find(get_tree().current_scene, SideMenu) as SideMenu).call(_RUNS[run])
	if not await _until("the lobby again", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S * 2.0)
	_say("resume")


func _follow_run() -> void:
	for stop: Array in [["lobby", func() -> bool: return _lobby() != null],
			["match", func() -> bool: return _in_match()], ["back", func() -> bool: return _on_ice()],
			["resume", func() -> bool: return _lobby() != null]]:
		if not await _until(stop[0], stop[1]):
			return
		await _wait(_SETTLE_S)
		_say(stop[0])
	# Hanging up first would take him off the leader's last roster.
	await _wait(_SETTLE_S * 3.0)


func _start_free_play() -> bool:
	NetworkManager.start_free_play()
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)
	return await _until("free play", func() -> bool: return _on_ice())


func _open_lobby() -> bool:
	if not await _start_free_play():
		return false
	_lobbies.make()
	NetworkManager.attach_host_transport(_lobbies.host())
	print(_LOG % "listening")
	return true


func _open_party() -> bool:
	if not await _open_lobby():
		return false
	if not await _until("a friend", func() -> bool: return GameManager.party.members().size() == 2):
		return false
	_say("joined")
	return await _friend_skated()


func _lead() -> void:
	if not await _until("the friend's new player", func() -> bool:
			return _number_of(false) == _FRIEND_NUMBER):
		return
	_say_players("friend")
	_change_player(_LEADER_NUMBER, PlayerAttributes.HEIGHT_MIN)
	await _wait(_SETTLE_S)
	_say_players("both")
	GameManager.party.take_to_lobby()
	if not await _until("the lobby", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S)
	_say("lobby")
	await _wait(_SETTLE_S)
	_lobby().call("_on_start_pressed")
	if not await _until("the match", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S)
	_say("match")
	await _wait(_SETTLE_S)
	_say_players("late")

	GameManager.leave_for_free_play()
	if not await _until("free play again", func() -> bool:
			return _on_ice() and GameManager.party.members().size() == 2):
		return
	_say("back")
	if not await _friend_skated():
		return
	_say_players("back")
	GameManager.party.start_standard(3, BotSkillProfile.Difficulty.HARD)
	if not await _until("the standard game", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S)
	_say("bots")
	var hard: BotSkillProfile = BotSkillProfile.for_difficulty(BotSkillProfile.Difficulty.HARD)
	print(_LOG % ("host: bots play hard %s, goalies hard %s" % [
			GameManager.bot_skill_profile.carrier_reaction_delay_s == hard.carrier_reaction_delay_s,
			GameManager.goalie_skill_profile.tier == GoalieSkillProfile.Difficulty.HARD]))
	await _wait(_SETTLE_S)
	# The end-of-game vote's way on.
	GameManager.return_to_lobby()
	if not await _until("free play after it", func() -> bool:
			return _on_ice() and GameManager.party.members().size() == 2):
		return
	await _wait(_SETTLE_S * 2.0)
	_say("again")
	await _wait(_SETTLE_S)
	GameManager.return_to_free_play()
	await _until("the end", func() -> bool: return _on_ice() and not GameManager.party.is_open())
	await _wait(_SETTLE_S)
	_say("ended")


func _join_party(leader: int) -> bool:
	if not await _accept_invite(leader):
		return false
	await _wait(_SETTLE_S)
	_say("joined")
	await _skate()
	return true


# Of whoever leads the lobby.
func _accept_invite(leader: int) -> bool:
	if not await _start_free_play():
		return false
	if not await _until("a lobby", func() -> bool: return _lobbies.lobby_of(leader) != 0):
		return false
	GameManager.party.trip.join(_lobbies.lobby_of(leader))
	return await _until("the leader's ice", func() -> bool:
			return _on_ice() and not NetworkManager.is_host and NetworkManager.is_clock_ready())


func _follow() -> void:
	_change_player(_FRIEND_NUMBER, PlayerAttributes.HEIGHT_MAX)
	if not await _until("the leader's new player", func() -> bool:
			return _number_of(false) == _LEADER_NUMBER):
		return
	await _wait(1.0)
	_say_players("both")
	if not await _until("the lobby", func() -> bool: return _lobby() != null):
		return
	await _wait(_SETTLE_S)
	_say("lobby")
	if not await _until("the match", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S)
	_say("match")
	# A change sent as the game was starting reaches the host after it has.
	NetworkManager.is_free_play_mode = true
	_change_player(_LATE_NUMBER, PlayerAttributes.HEIGHT_MIN)
	NetworkManager.is_free_play_mode = false
	await _wait(1.0)
	_say_players("late")
	if not await _until("free play again", func() -> bool: return _on_ice()):
		return
	await _wait(_SETTLE_S)
	_say("back")
	await _skate()
	_say_players("back")
	if not await _until("the standard game", func() -> bool: return _in_match()):
		return
	await _wait(_SETTLE_S)
	_say("bots")
	if not await _until("free play after it", func() -> bool: return _on_ice()):
		return
	await _wait(_SETTLE_S)
	_say("again")
	# The party is his now, on ice of his own.
	if not await _until("the end", func() -> bool:
			return _on_ice() and GameManager.party.is_leader()):
		return
	await _wait(_SETTLE_S)
	_say("ended")


# Waits until the friend has skated off his spot and stopped: he has loaded, and
# the leader's copy of him went where his own did.
func _friend_skated() -> bool:
	var friend: Skater = null
	for record: PlayerRecord in GameManager.get_players().values():
		if not record.is_local:
			friend = record.skater
	var from: Vector3 = friend.global_position
	if not await _until("the friend's skate", func() -> bool:
			return friend.global_position.distance_to(from) > 5.0 and friend.velocity.length() < 0.3):
		return false
	print(_LOG % ("host: saw him skate %.1f m" % friend.global_position.distance_to(from)))
	await _wait(1.0)
	return true


func _skate() -> void:
	var record: PlayerRecord = GameManager.get_local_player()
	var from: Vector3 = record.skater.global_position
	var up_ice: float = 1.0 if from.z < 0.0 else -1.0
	(record.controller as LocalController).input_source = func() -> InputState:
		var input := InputState.new()
		input.move_vector = Vector2(0.0, up_ice)
		input.mouse_world_pos = record.skater.global_position + Vector3(0.0, 0.0, up_ice)
		return input
	await _wait(_SKATE_S)
	(record.controller as LocalController).input_source = func() -> InputState:
		var input := InputState.new()
		input.brake = true
		return input
	await _wait(1.0)
	print(_LOG % ("%s: skated %.1f m" % [_role, record.skater.global_position.distance_to(from)]))


# Through the player screen's own way out.
func _change_player(number: int, height: int) -> void:
	var saved: PlayerDraft = PlayerDraft.from_prefs()
	var draft: PlayerDraft = saved.copy()
	draft.jersey_number = number
	draft.player_name = "No%d" % number
	draft.is_left_handed = not saved.is_left_handed
	draft.height = height
	draft.weight = PlayerAttributes.coerce_weight(height, saved.weight)
	draft.color_slot = (saved.color_slot + 3) % TeamColorRegistry.get_all_slots().size()
	draft.commit(saved)


func _number_of(local: bool) -> int:
	for record: PlayerRecord in GameManager.get_players().values():
		if record.is_local == local and not record.is_bot:
			return record.jersey_number
	return -1


# Both people as this side has them, on the skater as well as the record.
func _say_players(stop: String) -> void:
	var lines: PackedStringArray = PackedStringArray()
	for record: PlayerRecord in GameManager.get_players().values():
		if record.is_bot:
			continue
		lines.append("%s=%s #%d %s %d in %d lb, thrust %.3f" % ["L" if record.peer_id == 1 else "F",
				record.player_name, record.jersey_number,
				"left" if record.skater.is_left_handed else "right",
				record.attributes.height, record.attributes.weight, record.controller.thrust])
	lines.sort()
	print(_LOG % ("%-6s %-6s players: %s; clubs %d-%d" % [_role, stop, "; ".join(lines),
			GameManager.teams[0].color_slot, GameManager.teams[1].color_slot]))


# Where this side is: its scene, its mode, and who it has where.
func _say(stop: String) -> void:
	var seats: PackedStringArray = PackedStringArray()
	var lobby: LobbyManager = _lobby()
	if lobby != null:
		var slots: Dictionary = lobby.get("_lobby_slots")
		var keys: Array = slots.keys()
		keys.sort()
		for key: int in keys:
			seats.append("%d/%d%s" % [LobbySlotKey.team_id(key), LobbySlotKey.slot(key),
					"L" if slots[key].peer_id == 1 else "F"])
	else:
		for record: PlayerRecord in GameManager.get_players().values():
			seats.append("%d/%d%s" % [record.team.team_id, record.team_slot,
					"b" if record.is_bot else "L" if record.peer_id == 1 else "F"])
		seats.sort()
	print(_LOG % ("%-6s %-6s scene=%s free_play=%s online=%s party=%s lead=%s standard=%s rules=%s run=%s seats=%s size=%d game=%s" % [
			_role, stop, get_tree().current_scene.name, NetworkManager.is_free_play_mode,
			not NetworkManager.is_offline_mode, GameManager.party.is_open(),
			GameManager.party.is_leader(), NetworkManager.is_standard_game,
			GameRules.RULE_SET_NAMES[GameManager.get_rule_set()],
			"season" if GameManager.tournament.season != null
			else "cup" if GameManager.tournament.is_active() else "none", ",".join(seats),
			NetworkManager.pending_team_size if lobby != null else GameManager.get_team_size(),
			GameManager.get_game_id().left(8)]))


func _on_ice() -> bool:
	return _in_scene(Constants.SCENE_HOCKEY) and NetworkManager.is_free_play_mode \
			and GameManager.get_local_player() != null


func _in_match() -> bool:
	return _in_scene(Constants.SCENE_HOCKEY) and not NetworkManager.is_free_play_mode \
			and GameManager.get_local_player() != null and not GameManager.is_movement_locked()


func _lobby() -> LobbyManager:
	return _find(get_tree().current_scene, LobbyManager) as LobbyManager \
			if _in_scene(Constants.SCENE_LOBBY) else null


func _find(n: Node, type: Variant) -> Node:
	if is_instance_of(n, type):
		return n
	for c: Node in n.get_children():
		var found: Node = _find(c, type)
		if found != null:
			return found
	return null


func _in_scene(path: String) -> bool:
	var scene: Node = get_tree().current_scene
	return scene != null and scene.scene_file_path == path


func _until(what: String, condition: Callable, within_s: float = _TIMEOUT_S) -> bool:
	var deadline_ms: int = Time.get_ticks_msec() + int(within_s * 1000.0)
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
