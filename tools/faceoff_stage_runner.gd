extends "res://tools/own_goal_hunt_runner.gd"

# The work behind tools/faceoff_stage.gd: in an all-bot match, a faceoff is
# whistled at each end-zone dot in turn and won clean one way, and from the drop
# every bot's slot, agent state, position, speed and role target is sampled. Per
# trial it prints who took the draw and how long each bot stood (under
# STAND_M_S) after it.

const WATCH_S: float = 5.0
const SAMPLE_TICKS: int = 9
const STAND_M_S: float = 1.0

var _trace: bool = false
# The team whose bots stand scripted this trial, -1 for none.
var _winner: int = -1
var _win: String = "defend"
var _to_wall: bool = false
var _to_center: bool = false


func begin_staged(team_size: int, trials: int, trace: bool, win: String) -> void:
	_trace = trace
	_win = win.trim_suffix("-wall").trim_suffix("-center")
	_to_center = win.ends_with("-center")
	_to_wall = win.ends_with("-wall")
	_ring.resize(_RING_TICKS)
	_ring.fill("")
	await _start_match(team_size)
	process_physics_priority = 1_000_000_000
	for trial: int in trials:
		for dot: Vector2 in GameRules.END_ZONE_FACEOFF_DOTS:
			await _wait_live(45)
			_script_team(_winner, false)
			GameManager.call("_whistle_and_faceoff", dot)
			await _wait_live(1)
			var defending: int = 0 if dot.y > 0.0 else 1
			_winner = -1
			if _win == "attack":
				_winner = 1 - defending
			elif _win == "defend":
				_winner = defending
			if _winner != -1 and _to_center:
				_center_takes_it(_winner)
				_winner = -1
			elif _winner != -1:
				_clean_win(_winner, dot)
			await _watch(trial, dot)
	get_tree().quit()


# Team `team` plays the draw as people who win it clean: its bots stand where
# they lined up, out of their brain, and the draw goes straight back to its
# defenseman nearest its own goal line, who walks the puck back from there.
func _clean_win(team: int, dot: Vector2) -> void:
	_script_team(team, true)
	var reg: PlayerRegistry = GameManager.get("_registry")
	var own: float = 1.0 if team == 0 else -1.0
	var back: PlayerRecord = null
	for rec: PlayerRecord in reg.all().values():
		if rec.team.team_id != team or rec.skater == null or rec.skater.is_faceoff_center:
			continue
		if back == null or _score(rec, own, dot) > _score(back, own, dot):
			back = rec
	GameManager.puck_controller.apply_scripted_grant(back.skater)
	var at: Vector3 = back.skater.global_position
	(back.controller as AIController).script_move_to(
			Vector3(at.x - signf(dot.x) * 3.0, 0.0, at.z + own * 3.0))


# The other center misses: `team`'s takes the puck clean off the drop, and every
# bot plays on.
func _center_takes_it(team: int) -> void:
	var reg: PlayerRegistry = GameManager.get("_registry")
	for rec: PlayerRecord in reg.all().values():
		if rec.team.team_id == team and rec.skater != null and rec.skater.is_faceoff_center:
			GameManager.puck_controller.apply_scripted_grant(rec.skater)


# How good a man is to draw the puck back to: the one nearest his own goal line,
# or for a "-wall" draw the one nearest the boards on the dot's side.
func _score(rec: PlayerRecord, own: float, dot: Vector2) -> float:
	var at: Vector3 = rec.skater.global_position
	return signf(dot.x) * at.x if _to_wall else own * at.z


func _script_team(team: int, on: bool) -> void:
	if team < 0:
		return
	var reg: PlayerRegistry = GameManager.get("_registry")
	var coord: AICoordinator = GameManager.get("_ai_coordinator")
	for rec: PlayerRecord in reg.all().values():
		if rec.team.team_id != team or not (rec.controller is AIController):
			continue
		(rec.controller as AIController).set_scripted_mode(on)
		if on:
			coord.queue_exclude_skater(team, rec.peer_id)
		else:
			coord.queue_include_skater(team, rec.peer_id)


func _wait_live(ticks: int) -> void:
	var settled: int = 0
	while settled < ticks:
		await get_tree().physics_frame
		settled = settled + 1 if not GameManager.is_movement_locked() else 0


func _watch(trial: int, dot: Vector2) -> void:
	var reg: PlayerRegistry = GameManager.get("_registry")
	var coord: AICoordinator = GameManager.get("_ai_coordinator")
	var tick_s: float = 1.0 / float(Engine.physics_ticks_per_second)
	# Team 0 defends +z.
	var defending: int = 0 if dot.y > 0.0 else 1
	var first_carrier: int = -1
	var first_carry_t: float = -1.0
	var stood_s: Dictionary = {}     # peer -> seconds under STAND_M_S since the win
	var moving: Dictionary = {}      # peer -> true once he has moved after the win
	print("[faceoff] TRIAL %d dot (%.1f, %.1f): team %d defends" % [trial, dot.x, dot.y, defending])
	for i: int in int(WATCH_S * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
		if GameManager.is_movement_locked():
			print("[faceoff]   whistle at %.2f s" % (i * tick_s))
			break
		var carrier: Skater = GameManager.get_puck_carrier()
		if carrier != null and first_carrier == -1:
			first_carrier = reg.resolve_peer_id(carrier)
			first_carry_t = i * tick_s
		if first_carrier != -1:
			for rec: PlayerRecord in reg.all().values():
				if rec.skater == null or moving.has(rec.peer_id):
					continue
				if rec.skater.velocity.length() < STAND_M_S:
					stood_s[rec.peer_id] = float(stood_s.get(rec.peer_id, 0.0)) + tick_s
				else:
					moving[rec.peer_id] = true
		if not _trace or i % SAMPLE_TICKS != 0:
			continue
		coord.await_idle()
		var p: Vector3 = GameManager.puck.global_position
		print("[faceoff]   t=%.1f puck=(%.1f,%.1f) carrier=%d states=%s/%s" % [i * tick_s, p.x, p.z,
				reg.resolve_peer_id(carrier) if carrier != null else -1,
				AIPossessionState.State.keys()[coord.brain_state(0)],
				AIPossessionState.State.keys()[coord.brain_state(1)]])
		for brain: TeamBrain in GameManager.team_brains:
			print("[faceoff]     brain T%d held_by=%d owner=%d override=%s rush=%s threats=%s" % [
					brain.team_id, brain.get("_held_by"), brain.get("_pressure_owner_peer"),
					AIRoleSlots.label(brain.pressure_slot_override()),
					AIRushRead.Mode.keys()[brain.rush_read.mode], brain.threat_assignments])
		for rec: PlayerRecord in reg.all().values():
			if rec.skater == null or not (rec.controller is AIController):
				continue
			if rec.team.team_id == _winner:
				print("[faceoff]     T%d peer %d slot=%d (scripted) pos=(%5.1f,%5.1f)" % [rec.team.team_id,
						rec.peer_id, rec.team_slot, rec.skater.global_position.x, rec.skater.global_position.z])
				continue
			var agent: SkaterAgent = rec.controller.get("_agent")
			var s: Skater = rec.skater
			var sm: SkaterAgentStateMachine = agent.get("_sm")
			var dec: RoleDecision = sm.get("_cached_role_decision")
			var plan: String = ""
			if dec != null:
				plan = " to=(%5.1f,%5.1f) ride=(%.1f,%.1f) cap=%.1f floor_r=%.1f" % [
						dec.target_position.x, dec.target_position.z,
						dec.target_velocity.x, dec.target_velocity.z,
						dec.advance_cap_m_s, dec.retreat_floor_radius_m]
				plan += " man=%d eng=%d" % [dec.locked_man_pid, dec.engaged_peer_id]
			print("[faceoff]     T%d peer %d slot=%d %-22s %-10s pos=(%5.1f,%5.1f) v=%.1f%s" % [
					rec.team.team_id, rec.peer_id, rec.team_slot, agent.debug_role(),
					SkaterAgentStateMachine.State.keys()[agent.get_state()],
					s.global_position.x, s.global_position.z, s.velocity.length(), plan])
	var win_team: int = reg.resolve_team_id_for_peer(first_carrier) if first_carrier != -1 else -1
	var stood: Array[String] = []
	for rec: PlayerRecord in reg.all().values():
		if rec.skater == null:
			continue
		stood.append("T%d/%d:%.1f" % [rec.team.team_id, rec.team_slot,
				float(stood_s.get(rec.peer_id, 0.0))])
	print("[faceoff] RESULT trial %d dot (%.1f, %.1f) defending=%d won_by=%d at %.2f s stood %s" % [
			trial, dot.x, dot.y, defending, win_team, first_carry_t, " ".join(stood)])
