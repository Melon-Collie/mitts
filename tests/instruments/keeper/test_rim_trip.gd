extends GutTest

# The trip behind his net and back as the motor skates it (KeeperRim.skate,
# asked at the planner's rate) against what KeeperRim prices it at
# (trip_time): from the top of his crease, the back of it and each post, to
# where he stands for a rim on each side, then home to that side's post. Per
# trip: the plan's time, the time he is on his spot, the time he is turned
# and settled there too, and his top speed on the way.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PLANNER_EVERY: int = 3
const STARTS: Array[Vector2] = [Vector2(0.0, -1.83), Vector2(0.0, -0.6), Vector2(0.9, -0.4), Vector2(-0.9, -0.4)]
# Where he stands on the near side (behind the cage) and the far (out past it).
const STANDS: Array[Vector2] = [Vector2(0.58, 2.63), Vector2(2.58, 2.63)]


func test_report() -> void:
	var lines: PackedStringArray = ["start          to             | plan   there  set    top  | back: plan there"]
	for start: Vector2 in STARTS:
		for stand: Vector2 in STANDS:
			lines.append(_trip(start, stand))
	gut.p("\n" + "\n".join(lines))
	assert_true(true)


func _trip(start: Vector2, stand: Vector2) -> String:
	var motor := KeeperMotor.new()
	motor.x = start.x
	motor.z = start.y
	var s: float = 1.0
	var facing: float = KeeperPositioning.facing(stand, stand + Vector2(1.0, 0.5))
	var plan: float = KeeperRim.trip_time(start, stand, s, motor)
	var out: Vector3 = _skate(motor, stand, facing, s)
	var post := Vector2(s * GameRules.NET_HALF_WIDTH, 0.0)
	var home: Vector2 = motor.post.overlap_spot(post, s)
	var back_plan: float = KeeperRim.trip_time(stand, home, s, motor)
	var back: Vector3 = _skate(motor, home, 0.0, s)
	return "(%4.1f,%5.2f)  (%4.2f,%4.2f)  | %.2f   %.2f   %.2f   %.1f  |       %.2f %.2f" % [start.x, start.y,
			stand.x, stand.y, plan, out.x, out.y, out.z, back_plan, back.x]


# Skates him to `to`: when he is first within 5 cm of it, when he is idle
# there, and his top speed.
func _skate(motor: KeeperMotor, to: Vector2, facing: float, s: float) -> Vector3:
	var there: float = -1.0
	var top: float = 0.0
	var was := Vector2(motor.x, motor.z)
	for tick: int in 600:
		if tick % PLANNER_EVERY == 0:
			KeeperRim.skate(motor, to, facing, s)
		motor.step(DT)
		var at := Vector2(motor.x, motor.z)
		top = maxf(top, at.distance_to(was) / DT)
		was = at
		if there < 0.0 and at.distance_to(to) < 0.05:
			there = float(tick + 1) * DT
		if there >= 0.0 and motor.is_idle():
			return Vector3(there, float(tick + 1) * DT, top)
	return Vector3(there, -1.0, top)
