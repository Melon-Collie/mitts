extends "res://tools/rush_hunt_runner.gd"

# The work behind tools/faceoff_rush.gd: a draw whistled at every dot in turn,
# both centers' bots taking it, and the rushes (as the parent classes them) that
# open inside WATCH_S of the drop, split by the zone the draw was in for the side
# that rushed. Beside the entries: the xG each side made in the same window.

const WATCH_S: float = 8.0
const _BOTS_HARD: int = 2
const _SHORT_TEAM: int = 1

var _boxed: Array[int] = []
var _dot: Vector2 = Vector2.ZERO
var _drop_tick: int = 0
var _draws: int = 0
var _bad: Dictionary = {}      # "<zone> <class>" -> entries
var _all: Dictionary = {}      # zone -> entries
var _draw_xg: Array[float] = [0.0, 0.0]


func begin_draws(team_size: int, trials: int, first_dot: int, boxed: Array[int],
		trace: bool) -> void:
	_trace = trace
	_boxed = boxed
	await _start_match(team_size, _BOTS_HARD)
	(load("res://tools/tactics_env.gd") as GDScript).call("apply")
	var tracker: ShotOnGoalTracker = GameManager.get("_shot_tracker")
	tracker.shot_resolved.connect(_on_shot)
	GameManager.goal_scored.connect(_on_goal)
	process_physics_priority = 1_000_000_000
	var dots: Array[Vector2] = [GameRules.CENTER_ICE_DOT]
	dots.append_array(GameRules.END_ZONE_FACEOFF_DOTS)
	dots.append_array(GameRules.NEUTRAL_ZONE_FACEOFF_DOTS)
	for trial: int in trials:
		for i: int in dots.size():
			var dot: Vector2 = dots[(first_dot + i) % dots.size()]
			await _wait_live(45)
			_box_seats(team_size)
			_dot = dot
			GameManager.call("_whistle_and_faceoff", dot)
			await _wait_live(1)
			_drop_tick = _live_ticks
			_ring.clear()
			_draws += 1
			if _trace:
				print("[rush-hunt] DRAW %d at (%.1f, %.1f): T0 %s| T1 %s" % [_draws, dot.x, dot.y,
						_lineup(0), _lineup(1)])
			await _watch()
			_end_rush("watched")
	print("[rush-hunt] DRAWS SUMMARY %s" % JSON.stringify({
		"team_size": team_size, "boxed": boxed, "draws": _draws, "entries": _all,
		"by_class": _bad, "goals": _goals,
		"team_xg_per_draw": [snappedf(_draw_xg[0] / _draws, 0.001),
				snappedf(_draw_xg[1] / _draws, 0.001)]}))
	get_tree().quit()


func _watch() -> void:
	var end: int = _drop_tick + int(WATCH_S * Engine.physics_ticks_per_second)
	while _live_ticks < end and not GameManager.is_movement_locked():
		await get_tree().physics_frame


func _wait_live(ticks: int) -> void:
	var settled: int = 0
	while settled < ticks:
		await get_tree().physics_frame
		settled = settled + 1 if not GameManager.is_movement_locked() else 0


func _lineup(team_id: int) -> String:
	var out: String = ""
	var reg: PlayerRegistry = GameManager.get("_registry")
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec.skater != null and rec.team != null and rec.team.team_id == team_id:
			out += "%d%s(%.1f,%.1f) " % [rec.team_slot, "box" if rec.skater.in_box else "",
					rec.skater.global_position.x, rec.skater.global_position.z]
	return out


func _open_rush(reg: PlayerRegistry, carrier: Skater, team: int) -> void:
	super(reg, carrier, team)
	if _trace and _rush_class == "odd":
		_print_ring()
	var depth: float = _dot.y * _attack_z(team)
	var zone: String = "own-zone draw" if depth < -GameRules.BLUE_LINE_Z else \
			("neutral draw" if depth < GameRules.BLUE_LINE_Z else "their-zone draw")
	_all[zone] = int(_all.get(zone, 0)) + 1
	var key: String = "%s %s" % [zone, _rush_class]
	_bad[key] = int(_bad.get(key, 0)) + 1
	_rush_line = "draw %d (%s) +%.1f s: %s" % [_draws, zone,
			float(_live_ticks - _drop_tick) / float(Engine.physics_ticks_per_second), _rush_line]


func _on_shot(event: ShotEvent) -> void:
	super(event)
	if event.team_id == 0 or event.team_id == 1:
		_draw_xg[event.team_id] += event.xg


func _box_seats(team_size: int) -> void:
	var penalties: PenaltyTracker = GameManager.get("_penalties")
	var sm: GameStateMachine = GameManager.get("_state_machine")
	var reg: PlayerRegistry = GameManager.get("_registry")
	for peer_id: int in reg.all():
		var rec: PlayerRecord = reg.get_record(peer_id)
		if rec == null or rec.team == null or rec.skater == null or rec.skater.in_box \
				or rec.team.team_id != _SHORT_TEAM or not _boxed.has(rec.team_slot):
			continue
		penalties.ledger.call_foul(peer_id, _SHORT_TEAM, PenaltyRules.Foul.INTERFERENCE)
		penalties.assess_pending(sm.period_duration, team_size)
