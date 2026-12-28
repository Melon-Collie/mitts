extends Node

# The work behind tools/special_teams.gd. Team 1 is the team held short: every
# tick it has five on the ice in live play, its right wing is called for a
# minor, assessed on the spot. Team 0's numbers are the power play's, team 1's
# the kill's. Counted over live play: goals, shots on goal and xG a side, the
# share of it the puck is in each end and carried by each side, and each of
# team 0's possessions in the attacking zone (how long, and how it ended).

const _START_TIMEOUT_FRAMES: int = 6000
const _PERIOD_SEC: float = 36000.0
const _SHORT_TEAM: int = 1
const _BOXED_SEAT: int = 2

var _mode: String = "pp"
var _live_ticks: int = 0
var _goals: Array[int] = [0, 0]
var _sog: Array[int] = [0, 0]
var _xg: Array[float] = [0.0, 0.0]
var _carried_ticks: Array[int] = [0, 0]
# Ticks the puck is in the end team 0 attacks, and the end it defends.
var _attack_ticks: int = 0
var _defend_ticks: int = 0
# Team 0's possession in its attacking zone: running ticks, 0 when none is on.
var _oz_ticks: int = 0
var _oz_count: int = 0
var _oz_total_ticks: int = 0
var _oz_ends: Dictionary = {}
var _shot_this_oz: bool = false
# Team 0's skaters without the puck, over its possessions in the attacking
# zone: their summed speed and the skater-ticks it is over.
var _oz_off_puck_speed: float = 0.0
var _oz_off_puck_ticks: int = 0
# Changes of team 0's carrier inside one such possession.
var _oz_carrier: Skater = null
var _oz_handoffs: int = 0
# Team 0's last carried tick in the zone: who, where, how long he had held it,
# and how far their nearest skater stood; then the puck's top speed loose since.
var _last_carry_tick: int = -1
var _last_carry_pos: Vector3 = Vector3.ZERO
var _last_carry_slot: int = -1
var _last_carry_held_ticks: int = 0
var _last_carry_gap_m: float = 0.0
var _loose_top_speed: float = 0.0


func begin(mode: String, seconds: float, difficulty: int, shape: bool,
		clubs: Vector2i) -> void:
	_mode = mode
	AIPowerPlayShape.off_for_measurement = not shape
	await _start_match(difficulty, clubs)
	(load("res://tools/tactics_env.gd") as GDScript).call("apply")
	GameManager.goal_scored.connect(_on_goal)
	var tracker: ShotOnGoalTracker = GameManager.get("_shot_tracker")
	tracker.shot_resolved.connect(_on_shot)
	process_physics_priority = 1_000_000_000
	var target: int = int(seconds * Engine.physics_ticks_per_second)
	while _live_ticks < target:
		await get_tree().physics_frame
	var mins: float = seconds / 60.0
	var live: float = float(maxi(_live_ticks, 1))
	print("[special-teams] SUMMARY %s" % JSON.stringify({
		"clubs": [clubs.x, clubs.y], "rosters": [_names(0), _names(1)],
		"mode": mode, "shape": shape, "difficulty": difficulty, "live_min": mins,
		"goals_per_min": [_goals[0] / mins, _goals[1] / mins],
		"sog_per_min": [_sog[0] / mins, _sog[1] / mins],
		"xg_per_min": [_xg[0] / mins, _xg[1] / mins],
		"goals": _goals, "sog": _sog,
		"carried_share": [_carried_ticks[0] / live, _carried_ticks[1] / live],
		"puck_in_team0_attack_end": _attack_ticks / live,
		"puck_in_team0_own_end": _defend_ticks / live,
		"oz_possessions": _oz_count,
		"oz_possession_mean_s": float(_oz_total_ticks) / float(maxi(_oz_count, 1))
				/ float(Engine.physics_ticks_per_second),
		"oz_ends": _oz_ends,
		"oz_off_puck_speed_m_s": _oz_off_puck_speed / float(maxi(_oz_off_puck_ticks, 1)),
		"oz_handoffs_per_possession": float(_oz_handoffs) / float(maxi(_oz_count, 1)),
	}))
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	if GameManager.puck == null or GameManager.is_movement_locked():
		return
	_live_ticks += 1
	if _mode == "pp":
		_keep_short()
	var reg: PlayerRegistry = GameManager.get("_registry")
	var carrier: Skater = GameManager.get_puck_carrier()
	var team: int = -1
	if carrier != null:
		team = reg.resolve_team_id_for_peer(reg.resolve_peer_id(carrier))
		if team == 0 or team == 1:
			_carried_ticks[team] += 1
	var attack_z: float = -PlayerRules.own_goal_dir(0)
	var depth: float = GameManager.puck.global_position.z * attack_z
	if depth > GameRules.BLUE_LINE_Z:
		_attack_ticks += 1
	elif depth < -GameRules.BLUE_LINE_Z:
		_defend_ticks += 1
	var in_zone: bool = depth > GameRules.BLUE_LINE_Z
	if _oz_ticks == 0:
		if in_zone and team == 0:
			_oz_ticks = 1
			_shot_this_oz = false
			_oz_carrier = carrier
			_last_carry_held_ticks = 0
			_note_carry(reg, carrier)
		return
	if not in_zone:
		_end_oz("out")
	elif team == 1:
		_print_loss(attack_z)
		_end_oz("lost")
	else:
		_oz_ticks += 1
		if team == 0 and carrier != _oz_carrier:
			_oz_handoffs += 1
			_oz_carrier = carrier
			_last_carry_held_ticks = 0
		if team == 0:
			_note_carry(reg, carrier)
		else:
			_loose_top_speed = maxf(_loose_top_speed, GameManager.puck.linear_velocity.length())
		for skater: Skater in reg.skaters():
			if skater != carrier and reg.resolve_team_id(skater) == 0:
				_oz_off_puck_speed += Vector2(skater.velocity.x, skater.velocity.z).length()
				_oz_off_puck_ticks += 1


func _note_carry(reg: PlayerRegistry, carrier: Skater) -> void:
	_last_carry_tick = _live_ticks
	_last_carry_pos = carrier.global_position
	_last_carry_held_ticks += 1
	_loose_top_speed = 0.0
	var rec: PlayerRecord = reg.get_record(reg.resolve_peer_id(carrier))
	_last_carry_slot = rec.team_slot if rec != null else -1
	_last_carry_gap_m = INF
	for skater: Skater in reg.skaters():
		if reg.resolve_team_id(skater) == 1:
			_last_carry_gap_m = minf(_last_carry_gap_m,
					skater.global_position.distance_to(carrier.global_position))


# One line a possession lost: a strip (theirs within a blink of our last touch),
# a pass or shot (the puck left fast), or a puck knocked loose.
func _print_loss(attack_z: float) -> void:
	var tps: float = float(Engine.physics_ticks_per_second)
	var loose_s: float = float(_live_ticks - _last_carry_tick) / tps
	var kind: String = "strip" if loose_s < 0.25 else \
			("release" if _loose_top_speed > 9.0 else "loose")
	print("[special-teams] LOST %s%s | seat %d at (%.1f, %.1f out) held %.1f s, nearest %.1f m | loose %.2f s top %.1f m/s | %.1f s in" % [
		kind, " after a shot" if _shot_this_oz else "", _last_carry_slot, _last_carry_pos.x,
		GameRules.GOAL_LINE_Z - _last_carry_pos.z * attack_z,
		float(_last_carry_held_ticks) / tps, _last_carry_gap_m, loose_s, _loose_top_speed,
		float(_oz_ticks) / tps])


func _end_oz(how: String) -> void:
	if _oz_ticks == 0:
		return
	if _shot_this_oz and how != "goal":
		how += " after a shot"
	_oz_count += 1
	_oz_total_ticks += _oz_ticks
	_oz_ends[how] = int(_oz_ends.get(how, 0)) + 1
	_oz_ticks = 0


func _keep_short() -> void:
	var penalties: PenaltyTracker = GameManager.get("_penalties")
	var sm: GameStateMachine = GameManager.get("_state_machine")
	if penalties == null or penalties.ledger.strength(_SHORT_TEAM, sm.team_size) < sm.team_size:
		return
	var reg: PlayerRegistry = GameManager.get("_registry")
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec == null or rec.team == null or rec.team.team_id != _SHORT_TEAM \
				or rec.team_slot != _BOXED_SEAT:
			continue
		penalties.ledger.call_foul(peer_id, _SHORT_TEAM, PenaltyRules.Foul.INTERFERENCE)
		penalties.assess_pending(sm.period_duration, sm.team_size)
		return


func _on_goal(scoring_team: Team, _scorer: String, _a1: String, _a2: String) -> void:
	_goals[scoring_team.team_id] += 1
	if scoring_team.team_id == 0:
		_end_oz("goal")
	else:
		_oz_ticks = 0


func _on_shot(event: ShotEvent) -> void:
	if event.team_id != 0 and event.team_id != 1:
		return
	_xg[event.team_id] += event.xg
	if event.on_net:
		_sog[event.team_id] += 1
	if event.team_id == 0:
		_shot_this_oz = true


# `clubs`: the club each team plays as, (-1, -1) for the lobby's own.
func _start_match(difficulty: int, clubs: Vector2i) -> void:
	var tree: SceneTree = get_tree()
	PlayerPrefs.preferred_team_size = 5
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
	if clubs.x >= 0:
		lobby.set("_home_color_slot", clubs.x)
		lobby.set("_away_color_slot", clubs.y)
	lobby.call("_on_spectate_pressed")
	await tree.process_frame
	await tree.process_frame
	var taken: Dictionary = lobby.get("_lobby_slots")
	for s: int in 5:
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
			push_error("[special-teams] the match never started")
			break
	while GameManager.puck == null:
		await tree.process_frame


func _names(team_id: int) -> Array[String]:
	var out: Array[String] = []
	for rec: PlayerRecord in (GameManager.get("_registry") as PlayerRegistry).all().values():
		if rec.team != null and rec.team.team_id == team_id:
			out.append(rec.player_name)
	return out


func _find_lobby(node: Node) -> LobbyManager:
	if node is LobbyManager:
		return node
	for child: Node in node.get_children():
		var found: LobbyManager = _find_lobby(child)
		if found != null:
			return found
	return null
