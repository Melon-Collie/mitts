extends Node

# The work behind tools/goalie_hunt.gd: an all-bot match (the local player
# spectating) in which every shot a goalie faced is printed as one line of JSON:
# the play that led to it, where he was and what he was doing as it left the
# stick, the save he chose and its margin, what of him it met and where it
# crossed the line. tools/goalie_hunt_report.py adds the matches up. With each
# goes a CLIP line, the play of the CLIP_S before it a tick at a time, which
# tests/instruments/keeper/test_live_shots_replay.gd plays again to him.

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0
# How long before a shot the puck's place is kept, for how far it had come.
const _LOOK_BACK_S: float = 0.5

const CLIP_S: float = 3.0

# The last CLIP_S of play, a frame a tick, and the frames up to the shot each
# goalie is facing.
var _frames: Array[Array] = []
var _clips: Array[Array] = [[], []]
var _live_ticks: int = 0
var _shots: Array[Dictionary] = [{}, {}]
var _ages: Array[float] = [-1.0, -1.0]
var _trail := PackedVector3Array()
var _touches: int = 0


func begin(team_size: int, seconds: float, difficulty: int, goalie: int) -> void:
	await _start_match(team_size, difficulty, goalie)
	_tracker().shot_resolved.connect(_on_shot)
	GameManager.puck.puck_touched_goalie.connect(func(_g: Goalie) -> void: _touches += 1)
	process_physics_priority = 1_000_000_000
	while _live_ticks < int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	print("[goalie-hunt] DONE %s" % JSON.stringify({"team_size": team_size, "seconds": seconds,
			"difficulty": difficulty, "goalie": goalie}))
	get_tree().quit()


func _tracker() -> ShotOnGoalTracker:
	return GameManager.get("_shot_tracker") as ShotOnGoalTracker


func _physics_process(_delta: float) -> void:
	var sm: GameStateMachine = GameManager.get("_state_machine")
	if sm == null or GameManager.puck == null:
		return
	if sm.current_phase == GamePhase.Phase.PLAYING:
		_live_ticks += 1
	_trail.append(GameManager.puck.global_position)
	if _trail.size() > 360:
		_trail = _trail.slice(180)
	_frames.append(_frame())
	if _frames.size() > int(2.0 * CLIP_S * Engine.physics_ticks_per_second):
		_frames = _frames.slice(int(CLIP_S * Engine.physics_ticks_per_second))
	for gc: GoalieController in GameManager.goalie_controllers:
		_watch(gc as KeeperController)


# The puck (place and velocity on the ice), the skater who has it (-1 none), and
# each skater: team, place, velocity, shot state, ghost.
func _frame() -> Array:
	var puck: Puck = GameManager.puck
	var carrier: int = -1
	var skaters: Array[Array] = []
	for s: Skater in (GameManager.get("_registry") as PlayerRegistry).skaters():
		if puck.get_carrier() == s:
			carrier = skaters.size()
		skaters.append([s.get_team_id(), snappedf(s.global_position.x, 0.001), snappedf(s.global_position.z, 0.001),
				snappedf(s.velocity.x, 0.001), snappedf(s.velocity.z, 0.001), s.current_shot_state, 1 if s.is_ghost else 0])
	var v: Vector3 = puck.get_puck_velocity()
	return [snappedf(puck.global_position.x, 0.001), snappedf(puck.global_position.y, 0.001),
			snappedf(puck.global_position.z, 0.001), snappedf(v.x, 0.001), snappedf(v.y, 0.001), snappedf(v.z, 0.001),
			carrier, skaters]


# A read begun since the last tick opens a new record of him; one under way
# keeps the save he makes against it.
func _watch(keeper: KeeperController) -> void:
	if keeper == null or keeper.team_id < 0 or keeper.team_id > 1:
		return
	var was: float = _ages[keeper.team_id]
	var now: float = keeper.read.age
	_ages[keeper.team_id] = now
	if keeper.read.reading() and (was < 0.0 or now < was):
		# A tip keeps the shot's own opening, and says it was one.
		var before: Dictionary = _shots[keeper.team_id]
		if was < 0.0:
			_clips[keeper.team_id] = _frames.slice(-int(CLIP_S * Engine.physics_ticks_per_second))
		_shots[keeper.team_id] = _opened(keeper)
		_shots[keeper.team_id]["restarted"] = was >= 0.0
		if was >= 0.0:
			_shots[keeper.team_id]["first_t"] = before.get("t", 0.0)
	var shot: Dictionary = _shots[keeper.team_id]
	if shot.is_empty() or not keeper.read.reading():
		return
	if keeper.get("_chosen"):
		shot["low"] = KeeperSaveMove.Low.keys()[keeper.save.low]
		shot["hand"] = KeeperSave.Hand.keys()[keeper.save.hand]
		shot["covers"] = keeper.save.covers
		shot["ready_s"] = snappedf(keeper.save.ready_s, 0.001)
		shot["impact_s"] = snappedf(keeper.save.impact_s, 0.001) if keeper.save.impact_s < INF else -1.0
		shot["chosen_at"] = snappedf(keeper.get("_chosen_at"), 0.001)
		shot["lows_open"] = keeper.save.lows_open


func _opened(keeper: KeeperController) -> Dictionary:
	var net: Transform3D = keeper.get("_net")
	var at: Vector3 = keeper.read.at
	var v: Vector3 = keeper.read.velocity
	var ago: int = int(_LOOK_BACK_S * Engine.physics_ticks_per_second)
	var from: Vector3 = net.affine_inverse() * (_trail[maxi(_trail.size() - ago, 0)])
	var to_line: float = keeper.read.time_to_line()
	var aim: Vector3 = keeper.read.position_in(to_line) if to_line < INF else Vector3.INF
	# How far he stands off the line from the puck to the mouth's centre.
	var line := Vector2(at.x, at.z).normalized()
	var off: float = Vector2(keeper.motor.x, keeper.motor.z).dot(line.orthogonal())
	# Where he meets the flight's line, across, and how far that is from him.
	var gap: float = 99.0
	if v.z > 0.01:
		gap = at.x + v.x * (keeper.motor.z - at.z) / v.z - keeper.motor.x
	return {
		"t": snappedf(float(_live_ticks) / float(Engine.physics_ticks_per_second), 0.01),
		"puck": _xyz(at), "v": _xyz(v), "speed": snappedf(v.length(), 0.1),
		"puck_ago": _xyz(from), "aim": _xyz(aim) if aim.is_finite() else [],
		"to_line_s": snappedf(to_line, 0.001) if to_line < INF else -1.0,
		"keeper": [snappedf(keeper.motor.x, 0.01), snappedf(keeper.motor.z, 0.01), snappedf(rad_to_deg(keeper.motor.yaw), 1.0)],
		"off_angle": snappedf(off, 0.01), "gap": snappedf(gap, 0.01),
		"mover": KeeperMotor.Mover.keys()[keeper.motor.get("_mover")],
		"rest": KeeperRoute.Rest.keys()[keeper.motor.rest],
		"low_ready": snappedf(keeper.motor.fall, 0.01),
		"kept_down": keeper.brain.kept_down, "crossing": keeper.brain.crossing,
		"across": snappedf(keeper.call("_across_m_s"), 0.1),
		"primed": keeper.play.primed(), "read_s": snappedf(keeper.read.read_s(), 0.001),
		"hidden_s": snappedf(keeper.read.get("_hidden_s"), 0.001),
		"history": AIShotOdds.History.keys()[_tracker().release_history()] if _tracker().has_pending_shot() else "NONE",
		"touches": _touches,
	}


static func _xyz(v: Vector3) -> Array[float]:
	return [snappedf(v.x, 0.01), snappedf(v.y, 0.01), snappedf(v.z, 0.01)]


func _on_shot(event: ShotEvent) -> void:
	if event.outcome == ShotEvent.Outcome.MISSED or event.outcome == ShotEvent.Outcome.BLOCKED:
		return
	var shot: Dictionary = _shots[1 - event.team_id].duplicate()
	shot["outcome"] = event.outcome_key()
	shot["type"] = event.shot_type
	shot["type_key"] = event.type_key()
	shot["xg"] = snappedf(event.xg, 0.001)
	shot["release"] = [snappedf(event.x, 0.01), snappedf(event.z, 0.01)]
	shot["unset"] = snappedf(event.goalie_unset, 0.01)
	shot["shooter_speed"] = snappedf(event.shooter_speed, 0.1)
	shot["since_save"] = snappedf(event.since_last_save_s, 0.01)
	shot["resolved_t"] = snappedf(float(_live_ticks) / float(Engine.physics_ticks_per_second), 0.01)
	shot["ended"] = _xyz(GameManager.puck.global_position)
	shot["touched"] = _touches - int(shot.get("touches", _touches))
	print("[goalie-hunt] SHOT %s" % JSON.stringify(shot))
	var defends: int = 1 - event.team_id
	for gc: GoalieController in GameManager.goalie_controllers:
		if gc.team_id == defends and not _clips[defends].is_empty():
			print("[goalie-hunt] CLIP %s" % JSON.stringify({"team": defends, "z": gc.get("_goal_line_z"),
					"at": shot.get("puck", []), "v": shot.get("v", []), "outcome": shot["outcome"], "frames": _clips[defends]}))


func _start_match(team_size: int, difficulty: int, goalie: int) -> void:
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
	lobby.set("_goalie_difficulty", goalie)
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
			push_error("[goalie-hunt] the match never started")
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
