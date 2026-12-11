extends GutTest

# The live keeper against a carrier of theirs working the posts: driven at one
# from wide, pulled up beside it, walked across the front of the crease to the
# far one, wrapped round the back of the cage, and held beside a post. Per move
# it says how far any piece of him got into either post past what it gives
# (`in iron`, the deepest and which, 0 clean), and once the carrier has stood
# still for HOLD_S how much of the near post's low corner the puck sees past him (`gap`,
# a share), with what his brain had him doing. POST_PLAY_TRACE names one move
# to print tick by tick.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PUCK_AHEAD_M: float = 0.45
const HOLD_S: float = 1.6

var _goalie: Goalie = null
var _puck: Puck = null
var _keeper: KeeperController = null
var _carrier: Skater = null


func before_each() -> void:
	_goalie = (load("res://Scenes/Goalie.tscn") as PackedScene).instantiate() as Goalie
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	_carrier = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	_keeper = KeeperController.new()
	add_child_autofree(_goalie)
	add_child_autofree(_puck)
	add_child_autofree(_carrier)
	add_child_autofree(_keeper)
	_keeper.setup(_goalie, _puck, GameRules.GOAL_LINE_Z, true)
	_keeper.set_skater_getter(func() -> Array: return [_carrier])
	_puck.set_carrier(_carrier)


# Each move: its name, the pace skated, and the body's waypoints in the net's
# frame (x across, z back into the net, so in front is −z).
func _moves() -> Array:
	var moves: Array = []
	for side: float in [1.0, -1.0]:
		var s: String = "%+.0f" % side
		moves.append(["set at a sharp angle %s" % s, 3.0, [Vector2(side * 7.0, -2.5), Vector2(side * 6.0, -2.5)]])
		moves.append(["drive at the post %s" % s, 6.0, [Vector2(side * 4.0, -4.0), Vector2(side * 1.5, -0.5)]])
		moves.append(["drive, pull up beside the post %s" % s, 6.0, [Vector2(side * 4.0, -4.0), Vector2(side * 1.9, -1.2)]])
		moves.append(["drive, pull up at the line %s" % s, 6.0, [Vector2(side * 4.0, -3.0), Vector2(side * 1.9, -0.6)]])
		moves.append(["down the line at the post %s" % s, 5.0, [Vector2(side * 5.0, -0.8), Vector2(side * 1.6, -0.4)]])
		moves.append(["post to far post, tight %s" % s, 5.0,
				[Vector2(-side * 4.0, -3.0), Vector2(-side * 1.5, -0.6), Vector2(side * 1.6, -0.6)]])
		moves.append(["post to far post, fast %s" % s, 8.0,
				[Vector2(-side * 4.0, -3.0), Vector2(-side * 1.5, -1.0), Vector2(side * 2.2, -0.8)]])
		moves.append(["across the top, to the far post %s" % s, 7.0,
				[Vector2(-side * 3.0, -2.5), Vector2(side * 1.0, -1.8), Vector2(side * 1.5, -0.4)]])
		moves.append(["slot, cut to the post %s" % s, 6.0,
				[Vector2(0.0, -6.0), Vector2(0.0, -2.2), Vector2(side * 1.5, -0.5)]])
		moves.append(["wrap round the back %s" % s, 6.0,
				[Vector2(-side * 3.0, -1.0), Vector2(-side * 1.8, 1.2), Vector2(side * 1.8, 1.2), Vector2(side * 1.5, -0.3)]])
		moves.append(["behind, post to post %s" % s, 6.0,
				[Vector2(-side * 2.5, 0.8), Vector2(side * 2.5, 0.8), Vector2(-side * 2.5, 0.8)]])
		moves.append(["fake the wrap, back to the post %s" % s, 6.0,
				[Vector2(side * 3.0, -1.5), Vector2(side * 1.6, 0.6), Vector2(side * 1.5, -0.4)]])
	return moves


func test_report_post_play() -> void:
	print("\n%-40s %8s %8s %8s  %s" % ["move", "in iron", "at", "gap", "at rest"])
	var only: String = OS.get_environment("POST_PLAY_TRACE")
	for m: Array in _moves():
		if only != "" and m[0] != only:
			continue
		_trace = only != ""
		before_each()
		var pts: Array = m[2]
		var pace: float = m[1]
		var body: Vector2 = pts[0]
		var worst: float = 0.0
		var worst_what: String = ""
		for i: int in range(1, pts.size()):
			var to: Vector2 = pts[i]
			while body.distance_to(to) > pace * DT:
				var way: Vector2 = (to - body).normalized()
				body += way * pace * DT
				_tick(body, way * pace)
				var deep: Array = _in_iron()
				if deep[0] > worst:
					worst = deep[0]
					worst_what = deep[1]
		for i: int in int(HOLD_S / DT):
			_tick(body, Vector2.ZERO)
			var deep: Array = _in_iron()
			if deep[0] > worst:
				worst = deep[0]
				worst_what = deep[1]
		var side: float = signf(body.x)
		print("%-40s %8.3f %8s %8.3f  %s" % [m[0], worst, worst_what, _gap(side), _doing()])
	assert_true(true)


func _tick(body: Vector2, moving: Vector2) -> void:
	_carrier.global_position = _keeper._net * Vector3(body.x, 0.0, body.y)
	_carrier.velocity = _keeper._net.basis * Vector3(moving.x, 0.0, moving.y)
	var ahead: Vector2 = moving.normalized() * PUCK_AHEAD_M if moving.length() > 0.01 else _held
	_held = ahead
	var on_blade: Vector2 = body + ahead
	_puck.global_position = _keeper._net * Vector3(on_blade.x, GameRules.PUCK_COLLISION_HALF_HEIGHT, on_blade.y)
	_keeper._view.invalidate()
	_keeper._physics_process(DT)
	if _trace and _keeper._ticks % 3 == 0:
		var deep: Array = _in_iron()
		print("  puck (%.2f, %.2f)  iron %.3f %s  gap %.3f  mover %d  to (%.2f, %.2f)  %s" % [on_blade.x, on_blade.y, deep[0], deep[1],
				_gap(signf(on_blade.x)), _keeper.motor._mover, _keeper.motor.route.spot.x, _keeper.motor.route.spot.y, _doing()])


var _trace: bool = false
var _held := Vector2.ZERO


func _doing() -> String:
	var rest: String = ["feet", "down", "post"][_keeper.motor.rest]
	return "%s zone %d planted %s kept_down %s racing %s at (%.2f, %.2f) yaw %.0f" % [rest, _keeper.brain.zone,
			_keeper.brain.planted, _keeper.brain.kept_down, _keeper.brain._racing, _keeper.motor.x, _keeper.motor.z,
			rad_to_deg(_keeper.motor.yaw)]


# The deepest any piece of him sits in either post past what it gives
# (KeeperIron.GIVE_M, a skate's SKATE_GIVE_M), and which.
func _in_iron() -> Array:
	var worst: float = 0.0
	var what: String = ""
	var root: Transform3D = _goalie.global_transform
	for part: int in KeeperGear.PART_COUNT:
		var skate: bool = part == KeeperGear.Part.SKATE_G or part == KeeperGear.Part.SKATE_B
		var half: Vector3 = KeeperGear.half_extents(part) + Vector3.ONE * (GameRules.NET_POST_RADIUS
				- (KeeperIron.SKATE_GIVE_M if skate else KeeperIron.GIVE_M))
		var inv: Transform3D = (root * _keeper._seat_boxes[part]).affine_inverse()
		for side: float in [-1.0, 1.0]:
			for k: int in 62:
				var at: Vector3 = _keeper._net * Vector3(side * GameRules.NET_HALF_WIDTH, 0.02 * k, 0.0)
				var l: Vector3 = inv * at
				var deep: float = minf(minf(half.x - absf(l.x), half.y - absf(l.y)), half.z - absf(l.z))
				if deep > worst:
					worst = deep
					what = "%s%+.0f" % [KeeperGear.Part.keys()[part], side]
	return [worst, what]


# How much of the near post's low corner the puck can see past him: of the
# lines from the puck to the goal line inside the post on `side` (a quarter
# metre in, 0.3 up), the share his gear does not meet.
func _gap(side: float) -> float:
	var r: float = GameRules.PUCK_COLLISION_RADIUS
	var inside: float = GameRules.NET_HALF_WIDTH - GameRules.NET_POST_RADIUS - r
	var hit := SweptDiscOBB.Result.new()
	var scratch := SweptDiscOBB.Result.new()
	var skel: KeeperSkeleton = _keeper._keeper.skeleton
	var into := Basis(Vector3.UP, _keeper.motor.yaw).inverse()
	var on := Vector3(_keeper.motor.x, 0.0, _keeper.motor.z)
	var puck: Vector3 = _keeper._net.affine_inverse() * _puck.global_position
	var from: Vector3 = into * (Vector3(puck.x, KeeperShotRead.ON_ICE_Y, puck.z) - on)
	var open: int = 0
	var all: int = 0
	var x: float = inside - 0.25
	while x <= inside + 1e-6:
		var y: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
		while y <= 0.3 + 1e-6:
			all += 1
			if KeeperGear.nearest(skel, from, into * (Vector3(x * side, y, 0.0) - on), r, hit, scratch) < 0:
				open += 1
			y += 0.03
		x += 0.025
	return float(open) / float(all)
