extends Node

# The work behind tools/highlight_hunt.gd: an all-bot match (the local player
# spectating) in which every save, check, highlight and goal is printed with the
# live-play second it came at, and a summary a regulation period of what
# HighlightRules made of them.

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0

var _live_ticks: int = 0
var _saves: int = 0
var _checks: int = 0
var _plays: Array[Highlight] = []


func begin(team_size: int, seconds: float, difficulty: int) -> void:
	await _start_match(team_size, difficulty)
	GameManager.goal_scored.connect(_on_goal)
	(GameManager.get("_shot_tracker") as ShotOnGoalTracker).shot_resolved.connect(_on_shot)
	(GameManager.get("_hit_tracker") as HitTracker).impact_landed.connect(_on_check)
	(GameManager.get("_highlight_spotter") as HighlightSpotter).spotted.connect(_on_spotted)
	process_physics_priority = 1_000_000_000
	while _live_ticks < int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	_summarise(team_size, seconds)
	get_tree().quit()


func _summarise(team_size: int, seconds: float) -> void:
	var periods: float = seconds / GameRules.PERIOD_DURATION
	var shown: Array[Highlight] = HighlightRules.one_a_play(_plays)
	print("[highlight-hunt] SUMMARY %s" % JSON.stringify({
		"team_size": team_size, "periods": snappedf(periods, 0.01),
		"saves": snappedf(_saves / periods, 0.01),
		"checks": snappedf(_checks / periods, 0.01),
		"goals": snappedf(_count(_plays, Highlight.Type.GOAL) / periods, 0.01),
		"save_highlights": snappedf(_count(_plays, Highlight.Type.SAVE) / periods, 0.01),
		"hit_highlights": snappedf(_count(_plays, Highlight.Type.HIT) / periods, 0.01),
		"saves_shown": snappedf(_count(shown, Highlight.Type.SAVE) / periods, 0.01),
		"hits_shown": snappedf(_count(shown, Highlight.Type.HIT) / periods, 0.01),
	}))


static func _count(plays: Array[Highlight], type: Highlight.Type) -> float:
	var n: int = 0
	for h: Highlight in plays:
		if h.type == type:
			n += 1
	return float(n)


func _physics_process(_delta: float) -> void:
	var sm: GameStateMachine = GameManager.get("_state_machine")
	if sm != null and sm.current_phase == GamePhase.Phase.PLAYING:
		_live_ticks += 1


func _on_shot(event: ShotEvent) -> void:
	if event.outcome == ShotEvent.Outcome.SAVED:
		_saves += 1
		_say("save %.3f %s" % [event.xg, event.type_key()])


# Said once it is known what it did to him.
func _on_check(_hitter: int, victim_peer: int, force: float, _dir: Vector3) -> void:
	_checks += 1
	await get_tree().create_timer(HighlightSpotter.FLAT_WAIT_S, false, true).timeout
	var record: PlayerRecord = GameManager.get("_registry").get_record(victim_peer)
	var outcome: String = "up"
	if record != null and record.skater != null and record.skater.is_knocked_down:
		outcome = "stumbled" if record.skater.is_stumbling else "flat"
	_say("check %.2f %s" % [force, outcome])


func _on_spotted(h: Highlight, _pos: Vector3) -> void:
	_plays.append(h)
	_say("highlight %s, rank %.2f" % ["save %.3f" % h.xg if h.type == Highlight.Type.SAVE
			else "hit %.2f %s" % [h.force, "flat" if h.flat else "up"], HighlightRules.rank(h)])


func _on_goal(scoring_team: Team, _scorer: String, _a1: String, _a2: String) -> void:
	_plays.append(Highlight.goal(NetworkManager.local_time(), scoring_team.team_id))
	_say("goal")


func _say(line: String) -> void:
	print("[highlight-hunt] %.1f %s" % [
			float(_live_ticks) / float(Engine.physics_ticks_per_second), line])


func _start_match(team_size: int, difficulty: int) -> void:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = team_size
	PlayerPrefs.bot_difficulty = difficulty
	NetworkManager.start_offline()
	tree.change_scene_to_file(Constants.SCENE_LOBBY)
	while tree.current_scene == null or tree.current_scene.scene_file_path != Constants.SCENE_LOBBY:
		await tree.process_frame
	await tree.process_frame
	var lobby: LobbyManager = _find_lobby(tree.current_scene)
	lobby.set("_period_duration", _PERIOD_SEC)
	lobby.set("_rule_set", GameRules.RuleSet.NHL)
	lobby.set("_bot_difficulty", difficulty)
	lobby.call("_on_spectate_pressed")
	await tree.process_frame
	await tree.process_frame
	var taken: Dictionary = lobby.get("_lobby_slots")
	for s: int in team_size:
		for team_id: int in 2:
			var key: int = LobbySlotKey.encode(team_id, s)
			if not taken.has(key):
				NetworkManager.send_bot_slot(key, true)
	await tree.process_frame
	lobby.call("_on_start_pressed")
	var waited: int = 0
	while tree.current_scene == null \
			or tree.current_scene.scene_file_path != Constants.SCENE_HOCKEY:
		await tree.process_frame
		waited += 1
		if waited > _START_TIMEOUT_FRAMES:
			push_error("[highlight-hunt] the match never started")
			break
	while GameManager.puck == null:
		await tree.process_frame


func _find_lobby(node: Node) -> LobbyManager:
	if node is LobbyManager:
		return node
	for child: Node in node.get_children():
		var found: LobbyManager = _find_lobby(child)
		if found != null:
			return found
	return null
