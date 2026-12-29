extends "res://tools/rush_hunt_runner.gd"

# The work behind tools/coverage_hunt.gd: an all-bot match (started by its rush
# sibling) read for what the side without the puck gives up in its own zone.
# Off the puck, ten times a second while the other side has it there:
#   held      a man with a defender goal-side of him inside the bots' own cover
#             envelope (AIRushRead.cover_envelope_m); any other man is open
#   in behind a man in front of the net nearer it than every defender
#   idle      a defender in a zone role with no man, not the nearest to the
#             puck, while a man in the zone is nobody's
#   doubled   a man two defenders are both assigned
#   net       a defenseman inside a cover envelope of the net front, the spot
#             the weak D rests at
#   switch    a defender given another man than the one he had
# On the puck, every tick: a cut across in front of the net, with or without a
# defender's stick in reach of it, and the shots and goals inside two seconds.
# A puck that has sat still in the zone for _STILL_S prints a STILL line, with
# everybody's place and role, and another each time as long again.
# Counts, not rates: tools/coverage_report.py adds matches up.

const _SAMPLE_EVERY_TICKS: int = 9
# A possession this long in the zone is set; before it, still the rush.
const _RUSH_S: float = 4.0
# The slot: the house's width, out to the tops of the circles.
const _HOUSE_HALF_WIDTH_M: float = AIZoneCoverage.SLOT_HALF_WIDTH_M
const _HOUSE_DEPTH_M: float = AIZoneCoverage.HOUSE_TOP_DEPTH_M
# A cut: this far across the puck's line to the net in the time the Hard
# keeper takes to drop and load a push, from inside this range.
const _CUT_ACROSS_M: float = 1.0
const _CUT_S: float = 0.32
const _CUT_RANGE_M: float = 6.0
const _CUT_FOLLOW_S: float = 2.0
# An open spell shorter than this is a man passing between two defenders.
const _SPELL_S: float = 0.5
# The puck is still while it stays this near one spot.
const _STILL_M: float = 1.5
const _STILL_S: float = 8.0

var _n: Dictionary = {}
var _zone_since: int = -1
var _spells: Dictionary = {}
# Where the puck last moved from, and when (_live_ticks).
var _still_at := Vector3.INF
var _still_since: int = 0
# Each defender's last man this possession.
var _last_man: Dictionary = {}
# The puck since this carrier had it, newest last.
var _path: Array[Vector3] = []
var _path_peer: int = -1
var _cut_until: int = -1
var _cut_team: int = -1
var _cut_kind: String = ""
# Whether each man was open when the puck was last on his stick.
var _open_on_puck: Dictionary = {}


func begin(team_size: int, seconds: float, difficulty: int, trace: bool) -> void:
	_trace = trace
	await _start_match(team_size, difficulty)
	(load("res://tools/tactics_env.gd") as GDScript).call("apply")
	var tracker: ShotOnGoalTracker = GameManager.get("_shot_tracker")
	tracker.shot_resolved.connect(_on_shot)
	process_physics_priority = 1_000_000_000
	var target: int = int(seconds * Engine.physics_ticks_per_second)
	while _live_ticks < target:
		await get_tree().physics_frame
	_n["live_s"] = seconds
	print("[coverage] SUMMARY %s" % JSON.stringify(_n))
	get_tree().quit()


func _add(key: String, by: float = 1.0) -> void:
	_n[key] = float(_n.get(key, 0.0)) + by


func _physics_process(_delta: float) -> void:
	if GameManager.puck == null:
		return
	var sm: GameStateMachine = GameManager.get("_state_machine")
	if GameManager.is_movement_locked() or sm.current_phase != GamePhase.Phase.PLAYING:
		_poss_team = -1
		_leave_zone()
		return
	_live_ticks += 1
	var reg: PlayerRegistry = GameManager.get("_registry")
	var carrier: Skater = GameManager.get_puck_carrier()
	if carrier != null:
		var team: int = reg.resolve_team_id(carrier)
		if team != _poss_team:
			_poss_team = team
			_leave_zone()
	if _poss_team == -1:
		return
	var puck: Vector3 = GameManager.puck.global_position
	if puck.z * _attack_z(_poss_team) < GameRules.BLUE_LINE_Z:
		_leave_zone()
		return
	if _zone_since == -1:
		_zone_since = _live_ticks
		_add("zone_possessions")
	var net := Vector3(0.0, 0.0, _attack_z(_poss_team) * GameRules.GOAL_LINE_Z)
	_watch_for_a_standstill(reg, carrier, puck)
	_follow_cut(reg, carrier, puck, net)
	_note_shooters(reg, puck, net)
	if _live_ticks % _SAMPLE_EVERY_TICKS == 0:
		_sample(reg, carrier, puck, net)


func _watch_for_a_standstill(reg: PlayerRegistry, carrier: Skater, puck: Vector3) -> void:
	if puck.distance_to(_still_at) > _STILL_M:
		_still_at = puck
		_still_since = _live_ticks
		return
	var ticks: int = _live_ticks - _still_since
	if ticks == 0 or ticks % int(_STILL_S * Engine.physics_ticks_per_second) != 0:
		return
	var line: String = "[coverage] STILL %.0f s, puck %s, carrier %d:" % [_seconds(ticks), puck,
			reg.resolve_peer_id(carrier) if carrier != null else -1]
	for team_id: int in 2:
		for rec: PlayerRecord in _side(reg, team_id):
			var at: Vector3 = rec.skater.global_position
			line += " %d/%s(%.1f,%.1f)" % [rec.peer_id, _role_of(rec), at.x, at.z]
	print(line)


func _leave_zone() -> void:
	_still_at = Vector3.INF
	_zone_since = -1
	for peer: int in _spells:
		_close_spell(peer)
	_spells.clear()
	_last_man.clear()
	_path.clear()
	_path_peer = -1


func _seconds(ticks: int) -> float:
	return float(ticks) / float(Engine.physics_ticks_per_second)


# Every record on the ice for `team_id`.
static func _side(reg: PlayerRegistry, team_id: int) -> Array[PlayerRecord]:
	var out: Array[PlayerRecord] = []
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec != null and rec.skater != null and rec.team != null \
				and rec.team.team_id == team_id and not rec.skater.in_box:
			out.append(rec)
	return out


static func _agent(rec: PlayerRecord) -> SkaterAgent:
	return rec.controller.get("_agent") if rec.controller is AIController else null


# Who this bot is assigned, -1 for nobody.
static func _man_of(rec: PlayerRecord) -> int:
	var agent: SkaterAgent = _agent(rec)
	return -1 if agent == null else agent._sm._prev_locked_man_pid


# His role's short name, without the shape it belongs to.
static func _role_of(rec: PlayerRecord) -> String:
	var agent: SkaterAgent = _agent(rec)
	return "-" if agent == null else agent.debug_role().get_slice(": ", 1)


# Whether a defender is goal-side of a man at `at` and inside the cover envelope.
static func _held(at: Vector3, defenders: Array[PlayerRecord], net: Vector3) -> bool:
	var to_net: Vector3 = net - at
	to_net.y = 0.0
	for d: PlayerRecord in defenders:
		var off: Vector3 = d.skater.global_position - at
		off.y = 0.0
		if off.length() <= AIRushRead.cover_envelope_m() and off.dot(to_net) >= 0.0:
			return true
	return false


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


func _sample(reg: PlayerRegistry, carrier: Skater, puck: Vector3, net: Vector3) -> void:
	var attackers: Array[PlayerRecord] = _side(reg, _poss_team)
	var defenders: Array[PlayerRecord] = _side(reg, 1 - _poss_team)
	var phase: String = "rush" if _seconds(_live_ticks - _zone_since) < _RUSH_S else "set"
	_add(phase + "_samples")
	var on_puck: PlayerRecord = null
	var nearest_to_net: float = INF
	var takers: Dictionary = {}
	for d: PlayerRecord in defenders:
		nearest_to_net = minf(nearest_to_net, _flat_distance(d.skater.global_position, net))
		if on_puck == null or _flat_distance(d.skater.global_position, puck) \
				< _flat_distance(on_puck.skater.global_position, puck):
			on_puck = d
		if _man_of(d) != -1:
			takers[_man_of(d)] = int(takers.get(_man_of(d), 0)) + 1
	var az: float = signf(net.z)
	var open_in_slot: bool = false
	var behind: bool = false
	var nobodys: bool = false
	var doubled: bool = false
	for a: PlayerRecord in attackers:
		var at: Vector3 = a.skater.global_position
		if a.skater == carrier or at.z * az < GameRules.BLUE_LINE_Z:
			_end_spell(a.peer_id)
			continue
		var depth: float = (net.z - at.z) * az
		var in_slot: bool = depth >= 0.0 and depth <= _HOUSE_DEPTH_M and absf(at.x) <= _HOUSE_HALF_WIDTH_M
		if in_slot and not _held(at, defenders, net):
			open_in_slot = true
			if not _spells.has(a.peer_id):
				_spells[a.peer_id] = [_live_ticks, phase, _describe(a, attackers, defenders, carrier, net)]
		else:
			_end_spell(a.peer_id)
		if in_slot and _flat_distance(at, net) < nearest_to_net:
			behind = true
		nobodys = nobodys or not takers.has(a.peer_id)
		doubled = doubled or int(takers.get(a.peer_id, 0)) > 1
	if open_in_slot:
		_add(phase + "_open_in_slot")
	if behind:
		_add(phase + "_behind")
	if doubled:
		_add(phase + "_doubled")
	if _d_at_the_net(defenders, net):
		_add(phase + "_net")
	for d: PlayerRecord in defenders:
		var man: int = _man_of(d)
		if man != -1:
			if _last_man.has(d.peer_id) and _last_man[d.peer_id] != man:
				_add(phase + "_switches")
			_last_man[d.peer_id] = man
		_sample_defender(reg, d, d == on_puck, nobodys, phase, net)


static func _d_at_the_net(defenders: Array[PlayerRecord], net: Vector3) -> bool:
	var front := Vector3(0.0, 0.0, net.z - signf(net.z) * AIZoneCoverage.D_WEAK_REST_DEPTH_M)
	for d: PlayerRecord in defenders:
		var brain: TeamBrain = GameManager.team_brains[d.team.team_id]
		if PlayerRules.is_defense_slot(brain.position_of(d.peer_id)) \
				and _flat_distance(d.skater.global_position, front) <= AIRushRead.cover_envelope_m():
			return true
	return false


func _sample_defender(reg: PlayerRegistry, d: PlayerRecord, on_puck: bool, nobodys: bool,
		phase: String, net: Vector3) -> void:
	var role: String = _role_of(d)
	if on_puck:
		_add("onpuck_%s" % role)
	if _man_of(d) == -1:
		if nobodys and not on_puck and role.begins_with("Z"):
			_add("%s_idle_%s" % [phase, role])
		return
	var man: PlayerRecord = reg.get_record(_man_of(d))
	if man == null or man.skater == null:
		return
	var at: Vector3 = man.skater.global_position
	var to_net: Vector3 = net - at
	var off: Vector3 = d.skater.global_position - at
	to_net.y = 0.0
	off.y = 0.0
	var way: Vector3 = to_net.normalized()
	_add("man_%s" % role)
	_add("man_wide_m_%s" % role, off.cross(way).length())
	if off.dot(way) >= 0.0:
		_add("man_goal_side_%s" % role)
	if off.dot(way) >= 0.0 and off.length() <= AIRushRead.cover_envelope_m():
		_add("man_held_%s" % role)
	_sample_ice(d.peer_id, role, at, net)


# Whether his man stands outside his own area, and there, whether it is in the
# area of the role on the puck, which any zone role may be sent into.
func _sample_ice(peer: int, role: String, at: Vector3, net: Vector3) -> void:
	var brain: TeamBrain = GameManager.team_brains[1 - _poss_team]
	if not AIRoleSlots5.is_zone_slot(brain.get_slot(peer)):
		return
	var slot: int = brain.area_slot(peer)
	var strong: float = brain.strong_x()
	var shape: int = brain.coverage_shape()
	if AIZoneCoverage.in_area(slot, strong, net.z, at, AIZoneCoverage.AREA_RELEASE_MARGIN_M, shape):
		return
	_add("man_out_%s" % role)
	var on_puck: int = AIZoneCoverage.pressure_slot(brain, strong, net.z,
			GameManager.puck.global_position)
	if AIZoneCoverage.in_area(on_puck, strong, net.z, at, 0.0, shape):
		_add("man_out_by_puck_%s" % role)


func _end_spell(peer: int) -> void:
	if _spells.has(peer):
		_close_spell(peer)
		_spells.erase(peer)


func _close_spell(peer: int) -> void:
	var spell: Array = _spells[peer]
	var lasted: float = _seconds(_live_ticks - int(spell[0]))
	if lasted < _SPELL_S:
		return
	_add("%s_open_spells" % spell[1])
	if _trace:
		print("[coverage] open %.1f s, %s: %s" % [lasted, spell[1], spell[2]])


# Everybody as an open spell began: metres across, and out from the goal line.
func _describe(man: PlayerRecord, attackers: Array[PlayerRecord], defenders: Array[PlayerRecord],
		carrier: Skater, net: Vector3) -> String:
	if not _trace:
		return ""
	var out: String = "t=%.1f" % _seconds(_live_ticks)
	for a: PlayerRecord in attackers:
		var tag: String = "*" if a.skater == carrier else ("!" if a == man else "")
		out += " %s%d(%.1f,%.1f)" % [tag, a.peer_id, a.skater.global_position.x,
				absf(net.z) - a.skater.global_position.z * signf(net.z)]
	out += " |"
	for d: PlayerRecord in defenders:
		out += " %s(%.1f,%.1f)>%d" % [_role_of(d),
				d.skater.global_position.x, absf(net.z) - d.skater.global_position.z * signf(net.z),
				_man_of(d)]
	return out


func _follow_cut(reg: PlayerRegistry, carrier: Skater, puck: Vector3, net: Vector3) -> void:
	var peer: int = -1 if carrier == null else carrier.get_instance_id()
	if peer != _path_peer:
		_path.clear()
		_path_peer = peer
	if carrier == null:
		return
	_path.append(puck)
	if _path.size() <= int(_CUT_S * Engine.physics_ticks_per_second):
		return
	var from: Vector3 = _path.pop_front()
	if _live_ticks <= _cut_until or _flat_distance(puck, net) > _CUT_RANGE_M \
			or absf(puck.z) > GameRules.GOAL_LINE_Z:
		return
	var way: Vector3 = net - from
	var moved: Vector3 = puck - from
	way.y = 0.0
	moved.y = 0.0
	if moved.cross(way.normalized()).length() < _CUT_ACROSS_M:
		return
	_cut_kind = "free"
	for d: PlayerRecord in _side(reg, 1 - _poss_team):
		if _flat_distance(d.skater.global_position, puck) <= AIBotMechanics.BLADE_REACH_M:
			_cut_kind = "met"
	_cut_team = _poss_team
	_cut_until = _live_ticks + int(_CUT_FOLLOW_S * Engine.physics_ticks_per_second)
	_add("cuts_" + _cut_kind)


func _note_shooters(reg: PlayerRegistry, puck: Vector3, net: Vector3) -> void:
	var defenders: Array[PlayerRecord] = _side(reg, 1 - _poss_team)
	for a: PlayerRecord in _side(reg, _poss_team):
		if _flat_distance(a.skater.global_position, puck) <= AIBotMechanics.BLADE_REACH_M:
			_open_on_puck[a.peer_id] = not _held(a.skater.global_position, defenders, net)


func _on_shot(event: ShotEvent) -> void:
	var goal: bool = event.outcome == ShotEvent.Outcome.GOAL
	var kind: String = "open" if _open_on_puck.get(event.shooter_peer, false) else "held"
	_add("shots_" + kind)
	_add("xg_" + kind, event.xg)
	if goal:
		_add("goals_" + kind)
	if _live_ticks <= _cut_until and event.team_id == _cut_team:
		_add("cut_shots_" + _cut_kind)
		_add("cut_xg_" + _cut_kind, event.xg)
		if goal:
			_add("cut_goals_" + _cut_kind)
