extends Node

# The work behind tools/club_rate.gd: seats two clubs' bots through the real
# lobby, so each has its own roster, goalie and systems, and counts goals, shots
# on goal and xG a side over a set time of live play in one endless period.

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0

var _live_ticks: int = 0
var _goals: Array[int] = [0, 0]
var _shots: Array[int] = [0, 0]
var _xg: Array[float] = [0.0, 0.0]


func begin(opts: Dictionary) -> void:
	if not await _start_match(opts):
		push_error("[club-rate] the match never started")
		get_tree().quit(1)
		return
	GameManager.goal_scored.connect(func(team: Team, _s: String, _a1: String, _a2: String) -> void:
		_goals[team.team_id] += 1)
	var tracker: ShotOnGoalTracker = GameManager.get("_shot_tracker")
	tracker.shot_resolved.connect(func(event: ShotEvent) -> void:
		_shots[event.team_id] += 1
		_xg[event.team_id] += event.xg)
	var target: int = int(opts["seconds"]) * Engine.physics_ticks_per_second
	var started_ms: int = Time.get_ticks_msec()
	while _live_ticks < target:
		await get_tree().physics_frame
	var tactics: Array[Dictionary] = [{}, {}]
	for brain: TeamBrain in GameManager.team_brains:
		tactics[brain.team_id] = brain.tactics().to_dict()
	print("[club-rate] RESULT %s" % JSON.stringify({
		"home": GameManager.teams[0].color_slot, "away": GameManager.teams[1].color_slot,
		"names": [TournamentCopy.club_name(opts["home"]), TournamentCopy.club_name(opts["away"])],
		"team_size": opts["team-size"], "difficulty": opts["difficulty"], "rules": opts["rules"],
		"live_min": int(opts["seconds"]) / 60.0,
		"goals": _goals, "shots": _shots, "xg": _xg,
		"players": _players(), "tactics": tactics, "box": _box(),
		"wall_s": (Time.get_ticks_msec() - started_ms) / 1000.0,
	}))
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	if GameManager.puck != null and not GameManager.is_movement_locked() \
			and not NetworkManager.is_replay_mode():
		_live_ticks += 1


func _players() -> Array[Array]:
	var out: Array[Array] = [[], []]
	for record: PlayerRecord in GameManager.get_players().values():
		if record.team != null and record.is_bot:
			out[record.team.team_id].append(record.player_name)
	return out


# Each side's counting stats by lineup slot, for tools/box_rate_report.py.
func _box() -> Array[Dictionary]:
	var out: Array[Dictionary] = [{}, {}]
	for record: PlayerRecord in GameManager.get_players().values():
		if record.team != null and record.is_bot:
			out[record.team.team_id][str(record.team_slot)] = record.stats.to_dict()
	return out


func _start_match(opts: Dictionary) -> bool:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = opts["team-size"]
	PlayerPrefs.bot_difficulty = opts["difficulty"]
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	while tree.current_scene == null or tree.current_scene.scene_file_path != Constants.SCENE_LOBBY:
		await tree.process_frame
	await tree.process_frame
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.set("_period_duration", _PERIOD_SEC)
	lobby.set("_rule_set", opts["rules"])
	lobby.set("_bot_difficulty", opts["difficulty"])
	lobby.set("_goalie_difficulty", opts["difficulty"])
	lobby.call("_on_spectate_pressed")
	await tree.process_frame
	await tree.process_frame
	var taken: Dictionary = lobby.get("_lobby_slots")
	for s: int in int(opts["team-size"]):
		for team_id: int in 2:
			var key: int = LobbySlotKey.encode(team_id, s)
			if not taken.has(key):
				NetworkManager.send_bot_slot(key, true)
	await tree.process_frame
	NetworkManager.send_team_colors(opts["home"], opts["away"])
	lobby.call("_on_team_colors_changed", opts["home"], opts["away"])
	await tree.process_frame
	lobby.call("_on_start_pressed")
	for _i: int in _START_TIMEOUT_FRAMES:
		if tree.current_scene != null \
				and tree.current_scene.scene_file_path == Constants.SCENE_HOCKEY \
				and GameManager.puck != null:
			return true
		await tree.process_frame
	return false


func _find_lobby(node: Node) -> LobbyManager:
	if node is LobbyManager:
		return node
	for child: Node in node.get_children():
		var found: LobbyManager = _find_lobby(child)
		if found != null:
			return found
	return null
