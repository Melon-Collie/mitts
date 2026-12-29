extends GutTest

# How far the time KeeperRoute plans for a way is from the time KeeperMotor
# takes over it, from a standstill: every start against every goal, worst
# first, and for the ways past ROUTE_TIMING_TRACE_S (default two ticks) each
# move he made with the plan's remaining time as it began.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const GOAL_LINE_Z: float = 0.35
const LIMIT_S: float = 8.0
const R := KeeperRoute.Rest
const DO := KeeperRoute.Do

const STARTS: Array = [
	[R.FEET, Vector2(0.0, -0.6), 0.0], [R.FEET, Vector2(0.5, -0.3), 0.4],
	[R.DOWN, Vector2(-0.3, -0.5), 0.0], [R.DOWN, Vector2(0.6, -0.9), 0.0],
	[R.POST, Vector2(1.0, 0.0), 0.0], [R.POST, Vector2(-1.0, 0.0), 0.0],
]
const GOALS: Array = [
	[R.FEET, Vector2(-0.8, -0.5), -0.3], [R.FEET, Vector2(0.0, -1.2), 0.0],
	[R.FEET, Vector2(0.4, -1.3), 0.0], [R.FEET, Vector2(0.15, -0.6), 0.0],
	[R.FEET, Vector2(-0.05, -0.62), 0.0], [R.FEET, Vector2(1.6, -0.9), 0.5],
	[R.DOWN, Vector2(0.9, -0.4), 0.0], [R.DOWN, Vector2(-0.2, -0.6), 0.0],
	[R.DOWN, Vector2(0.3, -0.7), -0.5], [R.DOWN, Vector2(0.05, -0.55), 0.0],
	[R.DOWN, Vector2(-0.9, -1.0), 0.6],
	[R.POST, Vector2(1.0, 0.0), 0.0], [R.POST, Vector2(-1.0, 0.0), 0.0],
]

var _motor: KeeperMotor = null


func _iron(post_side: float) -> Vector2:
	return Vector2(post_side * GameRules.NET_HALF_WIDTH, GOAL_LINE_Z)


func _place(rest: int, at: Vector2, turn: float) -> void:
	_motor = KeeperMotor.new()
	if rest == R.POST:
		_motor.z = -0.5
		_motor.seal(_iron(signf(at.x)), signf(at.x))
		while not _motor.is_idle():
			_motor.step(DT)
		return
	_motor.rest = rest
	_motor.x = at.x
	_motor.z = at.y
	_motor.yaw = turn


func _ask(goal: Array) -> void:
	var spot: Vector2 = goal[1]
	if goal[0] == R.POST:
		_motor.seal(_iron(signf(spot.x)), signf(spot.x))
	else:
		_motor.go_to(spot, goal[2], goal[0])


# Steps him to idle; the time it took, each move he started appended to `moves`
# with the time it began at and what the plan had left then.
func _run(moves: Array[String]) -> float:
	var t: float = 0.0
	while not _motor.is_idle() and t < LIMIT_S:
		var at_rest: bool = _motor._mover == KeeperMotor.Mover.NONE
		var left: float = _motor.time_to_goal() if at_rest else 0.0
		var first: int = _motor.route.first
		var from := Vector2(_motor.x, _motor.z)
		var rest: int = _motor.rest
		_motor.step(DT)
		if at_rest:
			moves.append("    t %.3f  %s at (%.2f, %.2f)  %s  plan left %.3f  (ends %.3f)" % [
					t, R.keys()[rest], from.x, from.y, DO.keys()[first], left, t + left])
		t += DT
	return t


func test_report_planned_against_taken() -> void:
	var trace_s: float = float(OS.get_environment("ROUTE_TIMING_TRACE_S")) if OS.has_environment("ROUTE_TIMING_TRACE_S") else 2.0 * DT
	var rows: Array = []
	var total: float = 0.0
	for start: Array in STARTS:
		for goal: Array in GOALS:
			_place(start[0], start[1], start[2])
			_ask(goal)
			var planned: float = _motor.time_to_goal()
			var moves: Array[String] = []
			var took: float = _run(moves)
			var what: String = "%s %s %.1f -> %s %s %.1f" % [
					R.keys()[start[0]], start[1], start[2], R.keys()[goal[0]], goal[1], goal[2]]
			rows.append([took - planned, what, planned, took, moves, _motor.is_idle(), _motor.refused])
			total += absf(took - planned)
	rows.sort_custom(func(a: Array, b: Array) -> bool: return absf(a[0]) > absf(b[0]))
	gut.p("Planned against taken, %d ways at %.0f Hz: mean |gap| %.1f ms, worst %+.0f ms" % [
			rows.size(), 1.0 / DT, 1000.0 * total / rows.size(), 1000.0 * rows[0][0]])
	for row: Array in rows:
		gut.p("%+5.0f ms (%+.1f ticks)  planned %.3f took %.3f  %s%s%s" % [1000.0 * row[0], row[0] / DT, row[2], row[3], row[1],
				"" if row[5] else "  NEVER THERE", "  refused %d" % row[6] if row[6] > 0 else ""])
		if absf(row[0]) > trace_s + 1e-6:
			for line: String in row[4]:
				gut.p(line)
	assert_true(true)
