extends Node

# The work behind tools/rush_hunt.gd: an all-bot match (the local player
# spectating) in which every carried entry over a blue line is a rush. Each is
# classed by the numbers at the line (attackers up with the puck against
# defenders goal-side of it), read for what the nearest defender was doing
# there (his gap, and how much of the carrier's pace down the ice he had), and
# followed to how it ended: a shot, a walk-in (the carrier in the slot with no
# defender goal-side of him), a loss, the puck back out, or six seconds of it
# becoming a possession.

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0
# An attacker this far behind the puck at the line is still on the rush.
const _RUSH_SUPPORT_M: float = 5.0
# A defender is goal-side of the puck from this far past it.
const _GOAL_SIDE_M: float = 1.0
const _RUSH_WINDOW_S: float = 6.0
# The slot: this deep from their goal line, this wide of the middle.
const _SLOT_DEPTH_M: float = 8.0
const _SLOT_HALF_WIDTH_M: float = 5.0
# A defender with under this share of the carrier's pace down the ice is flat.
const _FLAT_PACE_SHARE: float = 0.5
const _CLASSES: Array[String] = ["breakaway", "odd", "even", "covered"]

var _trace: bool = false
# Every skater a few times a second, for the seconds before a breakaway.
const _RING_SIZE: int = 30
const _RING_EVERY_TICKS: int = 18
var _ring: Array[String] = []
var _ring_head: int = 0
var _live_ticks: int = 0
var _goals: int = 0
var _shots: int = 0
var _xg: float = 0.0

var _prev_depth: Array[float] = [0.0, 0.0]
var _prev_live: bool = false
# Possession: the team that last carried, when it began and how deep (in that
# team's attacking frame).
var _poss_team: int = -1
var _poss_tick: int = 0
var _poss_depth: float = 0.0
# The other side as that possession began, for the trace.
var _poss_defence: String = ""

# The rush being followed: its team, -1 for none.
var _rush_team: int = -1
var _rush_tick: int = 0
var _rush_class: String = ""
var _rush_line: String = ""
var _rush_walked_in: bool = false
var _rush_xg: float = 0.0
var _rush_shots: int = 0

var _entries: Dictionary = {}
var _ends: Dictionary = {}
var _walk_ins: Dictionary = {}
var _class_xg: Dictionary = {}
var _gap_sum: float = 0.0
var _pace_share_sum: float = 0.0
var _carrier_pace_sum: float = 0.0
var _read_entries: int = 0
var _flat_entries: int = 0
var _origins: Dictionary = {}


func begin(team_size: int, seconds: float, difficulty: int, trace: bool) -> void:
	_trace = trace
	await _start_match(team_size, difficulty)
	(load("res://tools/tactics_env.gd") as GDScript).call("apply")
	GameManager.goal_scored.connect(_on_goal)
	var tracker: ShotOnGoalTracker = GameManager.get("_shot_tracker")
	tracker.shot_resolved.connect(_on_shot)
	process_physics_priority = 1_000_000_000
	var target: int = int(seconds * Engine.physics_ticks_per_second)
	while _live_ticks < target:
		await get_tree().physics_frame
	var mins: float = seconds / 60.0
	var total: int = 0
	var per_min: Dictionary = {}
	var walk_per_min: Dictionary = {}
	var xg_per_entry: Dictionary = {}
	for c: String in _CLASSES:
		var n: int = int(_entries.get(c, 0))
		total += n
		per_min[c] = snappedf(n / mins, 0.01)
		walk_per_min[c] = snappedf(int(_walk_ins.get(c, 0)) / mins, 0.01)
		xg_per_entry[c] = snappedf(float(_class_xg.get(c, 0.0)) / float(maxi(n, 1)), 0.001)
	var read: float = float(maxi(_read_entries, 1))
	print("[rush-hunt] SUMMARY %s" % JSON.stringify({
		"team_size": team_size, "difficulty": difficulty, "live_min": mins,
		"goals_per_min": snappedf(_goals / mins, 0.01),
		"shots_per_min": snappedf(_shots / mins, 0.01),
		"xg_per_min": snappedf(_xg / mins, 0.001),
		"entries_per_min": snappedf(total / mins, 0.01),
		"entries_per_min_by_class": per_min,
		"walk_ins_per_min_by_class": walk_per_min,
		"rush_xg_per_entry_by_class": xg_per_entry,
		"ends": _ends,
		"origins": _origins,
		"nearest_d_gap_m": snappedf(_gap_sum / read, 0.01),
		"nearest_d_pace_share": snappedf(_pace_share_sum / read, 0.01),
		"carrier_pace_m_s": snappedf(_carrier_pace_sum / read, 0.01),
		"flat_d_share": snappedf(_flat_entries / read, 0.01),
	}))
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	if GameManager.puck == null:
		return
	var sm: GameStateMachine = GameManager.get("_state_machine")
	var live: bool = not GameManager.is_movement_locked() \
			and sm.current_phase == GamePhase.Phase.PLAYING
	if not live:
		_end_rush("whistle")
		_prev_live = false
		_poss_team = -1
		return
	_live_ticks += 1
	var reg: PlayerRegistry = GameManager.get("_registry")
	var puck: Vector3 = GameManager.puck.global_position
	var carrier: Skater = GameManager.get_puck_carrier()
	var team: int = reg.resolve_team_id(carrier) if carrier != null else -1
	var depth: Array[float] = [puck.z * _attack_z(0), puck.z * _attack_z(1)]
	if team == 0 or team == 1:
		if team != _poss_team:
			_poss_team = team
			_poss_tick = _live_ticks
			_poss_depth = depth[team]
			if _trace:
				_poss_defence = _describe_defence(reg, team)
		if _prev_live and _prev_depth[team] < GameRules.BLUE_LINE_Z \
				and depth[team] >= GameRules.BLUE_LINE_Z:
			_end_rush("re-entry")
			_open_rush(reg, carrier, team)
	if _trace and _live_ticks % _RING_EVERY_TICKS == 0:
		_note_ring(reg, carrier)
	_follow_rush(reg, carrier, team, depth)
	_prev_depth = depth
	_prev_live = true


static func _attack_z(team_id: int) -> float:
	return -PlayerRules.own_goal_dir(team_id)


func _open_rush(reg: PlayerRegistry, carrier: Skater, team: int) -> void:
	var az: float = _attack_z(team)
	var c: Vector3 = carrier.global_position
	var c_depth: float = c.z * az
	var c_pace: float = carrier.velocity.z * az
	var attackers: int = 0
	var defenders: int = 0
	var near_gap: float = INF
	var near_pace: float = 0.0
	var near_x: float = 0.0
	for skater: Skater in reg.skaters():
		if skater.in_box:
			continue
		var d: float = skater.global_position.z * az
		if reg.resolve_team_id(skater) == team:
			if d >= c_depth - _RUSH_SUPPORT_M:
				attackers += 1
		elif d >= c_depth + _GOAL_SIDE_M:
			defenders += 1
			var gap: float = skater.global_position.distance_to(c)
			if gap < near_gap:
				near_gap = gap
				near_pace = skater.velocity.z * az
				near_x = skater.global_position.x - c.x
	if defenders == 0:
		_rush_class = "breakaway"
	elif attackers > defenders:
		_rush_class = "odd"
	elif attackers == defenders:
		_rush_class = "even"
	else:
		_rush_class = "covered"
	_entries[_rush_class] = int(_entries.get(_rush_class, 0)) + 1
	var origin: String = "own zone" if _poss_depth < -GameRules.BLUE_LINE_Z else \
			("neutral zone" if _poss_depth < GameRules.BLUE_LINE_Z else "their zone")
	_origins[origin] = int(_origins.get(origin, 0)) + 1
	if defenders > 0:
		_read_entries += 1
		_gap_sum += near_gap
		_carrier_pace_sum += c_pace
		var share: float = near_pace / maxf(c_pace, 1.0)
		_pace_share_sum += share
		if share < _FLAT_PACE_SHARE:
			_flat_entries += 1
	_rush_team = team
	_rush_tick = _live_ticks
	_rush_walked_in = false
	_rush_xg = 0.0
	_rush_shots = 0
	var tps: float = float(Engine.physics_ticks_per_second)
	_rush_line = "%s %dv%d team %d x=%+.1f pace %.1f | nearest D gap %.1f m, %+.1f across, pace %+.1f | won %.1f s ago in the %s" % [
		_rush_class, attackers, defenders, team, c.x, c_pace, near_gap, near_x, near_pace,
		float(_live_ticks - _poss_tick) / tps, origin]
	if _trace and (_rush_class == "breakaway" or _rush_class == "odd"):
		_rush_line += "\n[rush-hunt]     as it was won: %s\n[rush-hunt]     at the line:   %s" % [
				_poss_defence, _describe_defence(reg, team)]
		if _rush_class == "breakaway" and not _ring.is_empty():
			_print_ring()


# Both sides in team 0's attacking frame (it attacks toward +d), the carrier
# starred.
func _note_ring(reg: PlayerRegistry, carrier: Skater) -> void:
	if _ring.is_empty():
		_ring.resize(_RING_SIZE)
		_ring.fill("")
	var az: float = _attack_z(0)
	var line: String = "t=%.1f puck d%+.1f |" % [
			float(_live_ticks) / float(Engine.physics_ticks_per_second),
			GameManager.puck.global_position.z * az]
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec == null or rec.skater == null or rec.team == null:
			continue
		var s: Skater = rec.skater
		var role: String = ""
		if rec.controller is AIController:
			var agent: SkaterAgent = rec.controller.get("_agent")
			if agent != null:
				role = agent.debug_role()
		var facing: Vector3 = -s.global_transform.basis.z
		line += " %s%d.%d d%+.1f x%+.1f v%+.1f/%.1f f%+.1f %s |" % [
				"*" if s == carrier else "", rec.team.team_id, rec.team_slot,
				s.global_position.z * az, s.global_position.x, s.velocity.z * az,
				Vector2(s.velocity.x, s.velocity.z).length(), facing.z * az, role]
	_ring[_ring_head] = line
	_ring_head = (_ring_head + 1) % _RING_SIZE


func _print_ring() -> void:
	for i: int in _RING_SIZE:
		var line: String = _ring[(_ring_head + i) % _RING_SIZE]
		if not line.is_empty():
			print("[rush-hunt]       " + line)


# The side defending `team`'s attack, a man each: depth past the red line toward
# its own net (their blue line is GameRules.BLUE_LINE_Z), x, pace toward its net, and its role.
func _describe_defence(reg: PlayerRegistry, team: int) -> String:
	var az: float = _attack_z(team)
	var out: String = ""
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec == null or rec.skater == null or rec.team == null or rec.team.team_id == team:
			continue
		var s: Skater = rec.skater
		var intent: String = ""
		if rec.controller is AIController:
			var agent: SkaterAgent = rec.controller.get("_agent")
			if agent != null:
				intent = agent.debug_role()
		out += "[%d d%+.1f x%+.1f v%+.1f %s] " % [rec.team_slot, s.global_position.z * az,
				s.global_position.x, s.velocity.z * az, intent]
	return out


func _follow_rush(reg: PlayerRegistry, carrier: Skater, team: int, depth: Array[float]) -> void:
	if _rush_team == -1:
		return
	if team == 1 - _rush_team:
		_end_rush("lost")
		return
	if depth[_rush_team] < GameRules.BLUE_LINE_Z:
		_end_rush("out")
		return
	if float(_live_ticks - _rush_tick) / float(Engine.physics_ticks_per_second) > _RUSH_WINDOW_S:
		_end_rush("settled")
		return
	if carrier == null or _rush_walked_in:
		return
	var az: float = _attack_z(_rush_team)
	var c: Vector3 = carrier.global_position
	var c_depth: float = c.z * az
	if c_depth < GameRules.GOAL_LINE_Z - _SLOT_DEPTH_M or c_depth > GameRules.GOAL_LINE_Z \
			or absf(c.x) > _SLOT_HALF_WIDTH_M:
		return
	for skater: Skater in reg.skaters():
		if skater.in_box or reg.resolve_team_id(skater) == _rush_team:
			continue
		if skater.global_position.z * az >= c_depth:
			return
	_rush_walked_in = true
	_walk_ins[_rush_class] = int(_walk_ins.get(_rush_class, 0)) + 1


func _end_rush(how: String) -> void:
	if _rush_team == -1:
		return
	if _rush_shots > 0 and how != "goal":
		how += " after a shot"
	_ends[how] = int(_ends.get(how, 0)) + 1
	_class_xg[_rush_class] = float(_class_xg.get(_rush_class, 0.0)) + _rush_xg
	if _trace:
		print("[rush-hunt] %s -> %s%s, xG %.2f, %.1f s" % [_rush_line, how,
				" (walked in)" if _rush_walked_in else "", _rush_xg,
				float(_live_ticks - _rush_tick) / float(Engine.physics_ticks_per_second)])
	_rush_team = -1


func _on_goal(scoring_team: Team, _scorer: String, _a1: String, _a2: String) -> void:
	_goals += 1
	if scoring_team.team_id == _rush_team:
		_end_rush("goal")


func _on_shot(event: ShotEvent) -> void:
	_shots += 1
	_xg += event.xg
	if event.team_id == _rush_team:
		_rush_xg += event.xg
		_rush_shots += 1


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
			push_error("[rush-hunt] the match never started")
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
