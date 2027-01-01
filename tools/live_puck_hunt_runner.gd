extends Node

# The work behind tools/live_puck_hunt.gd: an all-bot match (the local player
# spectating) in which every time a loose puck meets a blade or a skate is
# classed by how high the puck was hopping and what came of it (caught, bobbled,
# struck, turned aside, off his feet), then followed to who had it next.

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0
# A touch is followed this long; past it, nobody got the puck off it.
const _FOLLOW_S: float = 4.0
# An opponent this near the one touching it is on him.
const _PRESSED_M: float = 3.0

var _trace: bool = false
var _live_ticks: int = 0
var _goals: int = 0
var _was_loose: bool = false
var _was_hop: float = 0.0
var _ready_at: Dictionary[int, float] = {}
var _feet_at: Dictionary[int, float] = {}
# "struck high pressed" -> [count, same man, mate, other side, nobody, seconds to the next
# carrier, touched again first]
var _tally: Dictionary[String, Array] = {}
var _open_key: String = ""
var _open_by: Skater = null
var _open_tick: int = 0
var _loose_ticks: int = 0
var _live_loose_ticks: int = 0
const _HANG_TICKS: int = 20
const _HANG_M: float = 0.05
var _hang_at: Vector3 = Vector3.ZERO
var _hang_ticks: int = 0
var _hangs: int = 0


func begin(team_size: int, seconds: float, difficulty: int, trace: bool) -> void:
	_trace = trace
	await _start_match(team_size, difficulty)
	GameManager.goal_scored.connect(func(_t: Team, _s: String, _a: String, _b: String) -> void:
		_goals += 1)
	process_physics_priority = 1_000_000_000
	while _live_ticks < int(seconds * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	print("[live-puck] SUMMARY %s" % JSON.stringify({
		"team_size": team_size, "minutes": snappedf(seconds / 60.0, 0.01), "goals": _goals,
		"loose_ticks": _loose_ticks, "live_loose_ticks": _live_loose_ticks, "hangs": _hangs, "touches": _tally}))
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	var puck: Puck = GameManager.puck
	if puck == null:
		return
	var sm: GameStateMachine = GameManager.get("_state_machine")
	if GameManager.is_movement_locked() or sm.current_phase != GamePhase.Phase.PLAYING:
		_close(null)
		_was_loose = false
		_note_cooldowns(puck)
		return
	_live_ticks += 1
	var carrier: Skater = puck.carrier
	if carrier != null:
		_close(carrier)
	elif not _open_key.is_empty() \
			and _live_ticks - _open_tick > int(_FOLLOW_S * Engine.physics_ticks_per_second):
		_close(null)
	if _was_loose:
		_loose_ticks += 1
		if _was_hop >= puck.hop_catch_ceiling * puck.settle_clean_load:
			_live_loose_ticks += 1
		_class_touch(puck, carrier)
	_watch_hang(puck)
	_was_loose = carrier == null
	_was_hop = PuckReceptionRules.hop_height(puck.global_position, puck.linear_velocity)
	_note_cooldowns(puck)


# A loose puck that stays put with vertical speed on it, held by something that
# never stops it: a run of ticks of what is touching it.
func _watch_hang(puck: Puck) -> void:
	var at: Vector3 = puck.global_position
	if puck.carrier == null and not puck.motion_pinned and absf(puck.linear_velocity.y) > 0.5 \
			and Vector2(at.x - _hang_at.x, at.z - _hang_at.z).length() < _HANG_M:
		_hang_ticks += 1
	elif absf(puck.linear_velocity.y) > 0.5 or puck.carrier != null \
			or Vector2(at.x - _hang_at.x, at.z - _hang_at.z).length() >= _HANG_M:
		_hang_ticks = 0
		_hang_at = at
	if _hang_ticks >= _HANG_TICKS:
		if _hang_ticks == _HANG_TICKS:
			_hangs += 1
		if _trace and _hang_ticks < _HANG_TICKS + 12:
			var hit: GoalieContactDetector.Contact = puck.get("_goalie_contact")
			print("[live-puck] HUNG %.2f at %s v %s | goalie %s %s n %s depth %.3f v %s" % [
					float(_live_ticks) / Engine.physics_ticks_per_second, at,
					puck.linear_velocity, puck.get("_contact_latch_goalie"),
					hit.part.name if hit.part != null else &"none", hit.normal, hit.depth,
					hit.part_velocity])


func _class_touch(puck: Puck, carrier: Skater) -> void:
	if carrier != null:
		_open("caught", carrier, puck)
		_close(carrier)
		return
	var timers: Dictionary = puck.get("_cooldown_timers")
	var feet: Dictionary = puck.get("_feet_ready_at")
	for skater: Skater in (GameManager.get("_registry") as PlayerRegistry).skaters():
		var id: int = skater.get_instance_id()
		if float(feet.get(id, -1.0)) > _feet_at.get(id, -1.0):
			_open("feet", skater, puck)
			return
		if float(timers.get(id, -1.0)) <= _ready_at.get(id, -1.0):
			continue
		if skater.hit_intent:
			_open("struck", skater, puck)
		elif skater.deflect_intent or skater.blade_up or skater.stick_tied or skater.dive_laid_out:
			_open("tipped", skater, puck)
		else:
			_open("bobbled", skater, puck)
		return


func _note_cooldowns(puck: Puck) -> void:
	_ready_at.assign(puck.get("_cooldown_timers"))
	_feet_at.assign(puck.get("_feet_ready_at"))


func _open(kind: String, skater: Skater, puck: Puck) -> void:
	_close(null, true)
	var hop: String = "flat"
	if _was_hop >= puck.hop_catch_ceiling * puck.bobble_load:
		hop = "high"
	elif _was_hop >= puck.hop_catch_ceiling * puck.settle_clean_load:
		hop = "low"
	_open_key = "%s %s %s" % [kind, hop, "pressed" if _is_pressed(skater) else "free"]
	_open_by = skater
	_open_tick = _live_ticks
	if _trace:
		print("[live-puck] %.1f %s hop %.3f at (%.1f, %.1f)" % [
				float(_live_ticks) / Engine.physics_ticks_per_second, _open_key, _was_hop,
				puck.global_position.x, puck.global_position.z])


# The touch being followed ends with `carrier` on the puck, or nobody, or
# another touch.
func _close(carrier: Skater, touched_again: bool = false) -> void:
	if _open_key.is_empty():
		return
	var row: Array = _tally.get_or_add(_open_key, [0, 0, 0, 0, 0, 0.0, 0])
	row[0] += 1
	var reg: PlayerRegistry = GameManager.get("_registry")
	if carrier == null:
		row[6 if touched_again else 4] += 1
	else:
		row[5] += float(_live_ticks - _open_tick) / Engine.physics_ticks_per_second
		if carrier == _open_by:
			row[1] += 1
		elif reg.resolve_team_id(carrier) == reg.resolve_team_id(_open_by):
			row[2] += 1
		else:
			row[3] += 1
	_open_key = ""


func _is_pressed(skater: Skater) -> bool:
	var reg: PlayerRegistry = GameManager.get("_registry")
	for other: Skater in reg.skaters():
		if reg.resolve_team_id(other) != reg.resolve_team_id(skater) \
				and other.global_position.distance_to(skater.global_position) < _PRESSED_M:
			return true
	return false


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
			push_error("[live-puck] the match never started")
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
