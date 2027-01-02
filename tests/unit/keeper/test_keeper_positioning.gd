extends GutTest

# The first brain (KeeperPositioning), from the puck alone: in the zone on the
# line from the puck to the net's centre at the top of the crease, square to
# it; out of the zone in the middle of the crease; at a sharp angle below the
# dots on the near post, turned to the puck; below the goal line sealed on the
# post on its side, and behind the net on the post he holds until the puck
# will be out the other side before he could get across; a puck on a boundary
# never flipping him; a puck carried round the zone tracked, every tick
# unbroken, to rest where it stops; and his depth answering the play: the top
# of the crease against a still or slow puck, deeper against one coming at him
# or swinging across him or with an open receiver across the slot, no deeper
# than the floor; a carrier of theirs met no further back than hides both posts
# from the puck. A pass he reads he skates to where its stick meets it, set
# there, turned to it, and set by the time a loaded stick strikes it, short of
# the spot for a pass too hard to beat across. A rebound an opponent gets to
# before he could be up he waits on down. A carrier of theirs out of tight holding the puck out to
# one side he squares to the puck, not the body, and one in tight he meets
# down on the puck's line. In front of the net he sinks into the low ready once a
# shot could reach him before his legs and his drop could answer it. At a sharp
# angle his pad seals the near post along the ice; a carrier driving at a post
# finds it sealed once he is in tight, one who feints at it from range finds
# him still on the angle, and one who cuts back out brings him back up. A
# carrier of theirs in tight beside a post he meets planted in the butterfly
# on it, and a cut across the front of the crease from there he slides with
# on his knees, never standing up into it.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PLANNER_EVERY: int = 4
const PAD_GIVE_M: float = 0.025
const HARD_GIVE_M: float = 0.005
const MAX_BONE_STEP_M: float = 12.0 * DT  # nothing on him moves 12 m/s
# How far out from the goal line a carrier driving at the post has it in reach,
# and how high a puck jammed in there along the ice comes.
const AT_POST_M: float = 0.4
const JAMMED_M: float = 0.2
const Z := KeeperPositioning.Zone
const R := KeeperRoute.Rest

var _brain: KeeperPositioning = null
var _motor: KeeperMotor = null


func before_each() -> void:
	_brain = KeeperPositioning.new()
	_motor = KeeperMotor.new()


func _forward(turn: float) -> Vector2:
	return Vector2(-sin(turn), -cos(turn))


func _faces(at: Vector2, puck: Vector2, what: String) -> void:
	assert_almost_eq(_forward(_motor.route.facing).dot((puck - at).normalized()), 1.0, 1e-4,
			"%s: square to the puck" % what)


func test_in_the_zone_he_stands_on_the_angle_line_at_the_top_of_the_crease() -> void:
	for puck: Vector2 in [Vector2(0.0, -8.0), Vector2(-4.0, -8.0), Vector2(3.0, -5.0), Vector2(-6.0, -9.0)]:
		_brain.decide(puck, Vector2.ZERO, _motor)
		var what: String = "%s" % puck
		assert_eq(_brain.zone, Z.FRONT, what)
		assert_eq(_motor.route.rest, R.FEET, "%s: on his feet" % what)
		var spot: Vector2 = _motor.route.spot
		assert_almost_eq(spot.normalized().dot(puck.normalized()), 1.0, 1e-5, "%s: on the angle line" % what)
		_faces(spot, puck, what)
		# On the crease's outline: its arc, or one of its sides.
		var on_arc: bool = absf(spot.length() - CreaseRules.ARC_RADIUS) < 1e-4
		var on_side: bool = absf(absf(spot.x) - CreaseRules.HALF_WIDTH) < 1e-4
		assert_true(on_arc or on_side, "%s: at the top of the crease (%s)" % [what, spot])
		assert_lte(spot.length(), CreaseRules.ARC_RADIUS + 1e-4, what)
		assert_lte(absf(spot.x), CreaseRules.HALF_WIDTH + 1e-4, what)


func test_out_of_the_zone_he_waits_in_the_middle_of_the_crease() -> void:
	var puck := Vector2(2.0, -25.0)
	_brain.decide(puck, Vector2.ZERO, _motor)
	assert_eq(_brain.zone, Z.AWAY)
	var spot: Vector2 = _motor.route.spot
	assert_almost_eq(spot.length(), KeeperPositioning.AWAY_DEPTH_SHARE * CreaseRules.ARC_RADIUS, 1e-3)
	_faces(spot, puck, "away")


func test_at_a_sharp_angle_he_stands_on_the_near_post_turned_to_the_puck() -> void:
	for puck: Vector2 in [Vector2(6.0, -2.0), Vector2(-5.0, -1.5)]:
		_brain.decide(puck, Vector2.ZERO, _motor)
		var what: String = "%s" % puck
		assert_eq(_brain.zone, Z.SHARP, what)
		var side: float = signf(puck.x)
		var spot: Vector2 = _motor.route.spot
		_faces(spot, puck, what)
		# His edge on the post's side, turned with him, on the post's face.
		var skel := KeeperSkeleton.new()
		var ready_pose := KeeperPose.new()
		KeeperPoses.ready(ready_pose)
		skel.pose(ready_pose)
		var edge: Vector3 = Basis(Vector3.UP, _motor.route.facing) * KeeperGear.post_contact(skel, side)
		var on := Vector2(spot.x + edge.x, spot.y + edge.z)
		var post := Vector2(side * GameRules.NET_HALF_WIDTH, 0.0)
		assert_almost_eq(on.distance_to(post), GameRules.NET_POST_RADIUS, 0.01, "%s: his edge on the post" % what)


# At a sharp angle the near post is sealed along the ice as the puck sees it:
# his pad overlaps it, not his stick's shaft held out wider than the pad.
func test_at_a_sharp_angle_his_pad_seals_the_near_post_along_the_ice() -> void:
	var pose := KeeperPose.new()
	var skel := KeeperSkeleton.new()
	KeeperPoses.ready(pose)
	skel.pose(pose)
	for side: float in [1.0, -1.0]:
		for off: Vector2 in [Vector2(6.0, -2.0), Vector2(3.0, -1.0), Vector2(2.0, -0.8), Vector2(1.5, -0.6)]:
			var puck := Vector2(off.x * side, off.y)
			_brain = KeeperPositioning.new()
			_brain.decide(puck, Vector2.ZERO, _motor)
			var what: String = "%s" % puck
			assert_eq(_brain.zone, Z.SHARP, what)
			_assert_near_post_met(puck, side, _motor.route.spot, _motor.route.facing, skel, what)


# The ice inside the near post on `side`, a quarter metre in and up to `up_to`,
# met by his gear (`skel`, standing at `at` turned `turn`) as a puck at `puck`
# sees it. Only a miss is asserted.
func _assert_near_post_met(puck: Vector2, side: float, at: Vector2, turn: float, skel: KeeperSkeleton,
		what: String, up_to: float = 0.3) -> void:
	var r: float = GameRules.PUCK_COLLISION_RADIUS
	var inside: float = GameRules.NET_HALF_WIDTH - GameRules.NET_POST_RADIUS - r
	var hit := SweptDiscOBB.Result.new()
	var scratch := SweptDiscOBB.Result.new()
	var into := Basis(Vector3.UP, turn).inverse()
	var on := Vector3(at.x, 0.0, at.y)
	var from: Vector3 = into * (Vector3(puck.x, KeeperShotRead.ON_ICE_Y, puck.y) - on)
	var x: float = inside - 0.25
	while x <= inside + 1e-6:
		var y: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
		while y <= up_to + 1e-6:
			var met: int = KeeperGear.nearest(skel, from, into * (Vector3(x * side, y, 0.0) - on), r, hit, scratch)
			if met < 0:
				assert_gte(met, 0, "%s: %.2f in from the post, %.2f up, met" % [what, inside - x, y])
			y += 0.05
		x += 0.05


func test_below_the_goal_line_he_seals_the_post_on_its_side() -> void:
	for puck: Vector2 in [Vector2(3.0, 1.0), Vector2(-2.0, 0.5)]:
		_brain = KeeperPositioning.new()
		_brain.decide(puck, Vector2.ZERO, _motor)
		assert_eq(_brain.zone, Z.BELOW)
		assert_eq(_motor.route.rest, R.POST)
		assert_eq(_motor.route.side, signf(puck.x), "%s: the post on its side" % puck)
		assert_eq(_motor.route.iron, Vector2(signf(puck.x) * GameRules.NET_HALF_WIDTH, 0.0))


# Behind the net he holds his post, and goes for the other once the puck's own
# motion carries it out past that post in the time he would take to seal it.
func test_behind_the_net_he_holds_his_post_until_the_puck_will_beat_him_across() -> void:
	_brain.decide(Vector2(3.0, 1.2), Vector2.ZERO, _motor)
	assert_eq(_brain.post_side, 1.0)
	var behind := Vector2(0.2, 1.4)
	var across: float = _motor.time_to_seal(Vector2(-GameRules.NET_HALF_WIDTH, 0.0), -1.0)
	var needed: float = (behind.x + GameRules.NET_HALF_WIDTH) / across
	_brain.decide(behind, Vector2(-0.9 * needed, 0.0), _motor)
	assert_eq(_brain.post_side, 1.0, "slower than he can get across: held")
	assert_eq(_motor.route.side, 1.0)
	_brain.decide(behind, Vector2(-1.1 * needed, 0.0), _motor)
	assert_eq(_brain.post_side, -1.0, "faster: he goes for the other post")
	assert_eq(_motor.route.side, -1.0)


# Into a zone, then back and forth across the line that took him in: he holds
# it.
func test_a_puck_on_a_boundary_does_not_flip_him() -> void:
	var blue: float = KeeperPositioning.BLUE_LINE_M + KeeperPositioning.MARGIN_M
	_check_held(Vector2(0.0, -10.0), [Vector2(0.0, -blue - 0.2), Vector2(0.0, -blue + 0.2)], "the blue line")
	var sharp: float = KeeperPositioning.SHARP_RAD
	var out: float = 3.0
	_check_held(Vector2(0.0, -out), [Vector2(out * tan(sharp + 0.03), -out), Vector2(out * tan(sharp - 0.03), -out)],
			"the sharp angle")
	_check_held(Vector2(3.0, -2.0), [Vector2(3.0, 0.2), Vector2(3.0, -0.2)], "the goal line")


func _check_held(from: Vector2, across: Array[Vector2], what: String) -> void:
	_brain = KeeperPositioning.new()
	_brain.decide(from, Vector2.ZERO, _motor)
	var first: int = _brain.zone
	_brain.decide(across[0], Vector2.ZERO, _motor)
	var entered: int = _brain.zone
	assert_ne(first, entered, "%s: crossing it changes the zone" % what)
	for i: int in 6:
		_brain.decide(across[i % 2], Vector2.ZERO, _motor)
		assert_eq(_brain.zone, entered, "%s: back and forth across it holds" % what)


# A puck carried round the zone: in from beyond the blue line to the slot, out
# wide, down the wall to a sharp angle, below the line, behind the net and out
# the other side, back to the slot.
func test_he_tracks_a_puck_round_the_zone_unbroken() -> void:
	var path: Array[Vector2] = [
		Vector2(-3.0, -22.0), Vector2(0.0, -9.0), Vector2(8.0, -6.0), Vector2(6.0, -1.5), Vector2(3.0, 1.5),
		Vector2(-0.3, 1.8), Vector2(-4.0, 1.2), Vector2(-5.0, -3.0), Vector2(-2.0, -8.0),
	]
	var speed: float = 4.0
	var pose := KeeperPose.new()
	var skel := KeeperSkeleton.new()
	var was: Array[Vector3] = []
	var zones: Dictionary = {}
	var puck: Vector2 = path[0]
	var leg: int = 0
	var t: float = 0.0
	while t < 20.0:
		var velocity := Vector2.ZERO
		if leg < path.size() - 1:
			velocity = (path[leg + 1] - puck).normalized() * speed
			puck = puck.move_toward(path[leg + 1], speed * DT)
			if puck == path[leg + 1]:
				leg += 1
		if roundi(t / DT) % PLANNER_EVERY == 0:
			_brain.decide(puck, velocity, _motor)
			zones[_brain.zone] = true
		_motor.step(DT)
		t += DT
		_motor.pose(pose)
		skel.pose(pose)
		var basis := Basis(Vector3.UP, _motor.yaw)
		var at: Array[Vector3] = []
		for b: int in KeeperSkeleton.BONE_COUNT:
			at.append(basis * skel.xf[b].origin + Vector3(_motor.x, 0.0, _motor.z))
		if not was.is_empty():
			for b: int in KeeperSkeleton.BONE_COUNT:
				assert_lt(at[b].distance_to(was[b]), MAX_BONE_STEP_M, "t %.3f bone %d" % [t, b])
		was = at
		for part: int in KeeperGear.PART_COUNT:
			var box: Transform3D = KeeperGear.box(skel, part)
			var h: Vector3 = KeeperGear.half_extents(part)
			var low: float = box.origin.y - absf(box.basis.x.y) * h.x - absf(box.basis.y.y) * h.y \
					- absf(box.basis.z.y) * h.z
			var soft: bool = KeeperGear.save_part(part) == GoalieSaveRules.SavePart.PAD
			assert_gte(low, -(PAD_GIVE_M if soft else HARD_GIVE_M), "t %.3f %s" % [t, KeeperGear.Part.keys()[part]])
		if leg == path.size() - 1 and _motor.is_idle():
			break
	assert_eq(zones.size(), 4, "every zone on the way")
	assert_true(_motor.is_idle(), "at rest where the puck stopped")
	assert_eq(_motor.refused, 0)
	assert_almost_eq(Vector2(_motor.x, _motor.z), _motor.route.spot, Vector2.ONE * KeeperRoute.THERE_M)


# A carrier in down the middle who cuts across the slot at a skating pace: he
# stays on the line from the puck to the net's centre as it swings, skated
# with it rather than stepped after it.
func test_a_carrier_cutting_across_the_slot_is_tracked_on_the_angle() -> void:
	var path: Array[Vector2] = [Vector2(0.5, -19.0), Vector2(0.0, -7.0), Vector2(-3.5, -3.0)]
	var speed: float = 8.0
	_motor.z = -1.3
	var puck: Vector2 = path[0]
	var leg: int = 0
	var worst: float = 0.0
	var tick: int = 0
	while leg < path.size() - 1:
		var to: Vector2 = path[leg + 1]
		var velocity: Vector2 = (to - puck).normalized() * speed
		puck = puck.move_toward(to, speed * DT)
		if puck == to:
			leg += 1
		if tick % PLANNER_EVERY == 0:
			_brain.decide(puck, velocity, _motor)
		_motor.step(DT)
		tick += 1
		var at := Vector2(_motor.x, _motor.z)
		var line: Vector2 = puck.normalized()
		if tick * DT > 0.5:
			worst = maxf(worst, absf(at.x * line.y - at.y * line.x))
	assert_lt(worst, 0.2, "on the angle line as it swings")


# A carrier driving down the wing at `side`'s post at `speed`, turning out to
# the slot once `turn_at` from the goal line (never, -INF): the brain at the
# planner's rate, the motor every tick, until the puck is `stop_out` from the
# goal line or `after` past the turn. Asserts he stays on his feet while the carrier, not
# yet turned, is further than a stick's length from the post.
func _drive_at_post(side: float, speed: float, turn_at: float, after: float, stop_out: float = 0.0) -> Vector2:
	_brain = KeeperPositioning.new()
	_motor = KeeperMotor.new()
	_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var post := Vector2(side * GameRules.NET_HALF_WIDTH, 0.0)
	var puck := Vector2(3.5 * side, -8.0)
	var v: Vector2 = (Vector2((GameRules.NET_HALF_WIDTH + 0.185) * side, 0.0) - puck).normalized() * speed
	var tick: int = 0
	var since: float = -1.0
	while -puck.y > stop_out and since < after:
		if since < 0.0 and -puck.y <= turn_at:
			v = (Vector2(0.0, -6.0) - puck).normalized() * speed
			since = 0.0
		puck += v * DT
		if since >= 0.0:
			since += DT
		if tick % PLANNER_EVERY == 0:
			_brain.decide(puck, v, _motor)
		_motor.step(DT)
		tick += 1
		var out: bool = puck.distance_to(post) > GameRules.DEFAULT_STICK_LENGTH_M
		if since < 0.0 and out and _motor.rest != R.FEET:
			assert_eq(_motor.rest, R.FEET, "%+.0f: on his feet with the carrier %.1f m out" % [side, -puck.y])
	return puck


# Driven at down the wing, he stays on his feet on the angle until the carrier
# is in tight; as the puck gets to the post his pad overlapping it covers the
# ice inside it against a puck jammed in, and then he goes down onto that
# post, sealed on it.
func test_a_carrier_driving_at_the_post_finds_it_covered_then_sealed() -> void:
	var pose := KeeperPose.new()
	var skel := KeeperSkeleton.new()
	for side: float in [1.0, -1.0]:
		var puck: Vector2 = _drive_at_post(side, 7.5, -INF, INF, AT_POST_M)
		var what: String = "%+.0f" % side
		_motor.pose(pose)
		skel.pose(pose)
		_assert_near_post_met(puck, side, Vector2(_motor.x, _motor.z), _motor.yaw, skel, what + " at the post",
				JAMMED_M)
		var t: float = 0.0
		while _motor.rest != R.POST and t < 1.0:
			if t * 120.0 - floorf(t * 120.0 / PLANNER_EVERY) * PLANNER_EVERY < 0.5:
				_brain.decide(puck, Vector2.ZERO, _motor)
			_motor.step(DT)
			t += DT
		assert_eq(_motor.rest, R.POST, "%s: sealed" % what)
		assert_eq(_motor.post.side, side, "%s: on that post" % what)


# Driven at down the wing and turned out to the slot from range: he has stayed
# on the carrier's angle rather than going for the post, so the cut finds him
# in front of the net, on his feet, on the angle line.
func test_a_feint_at_the_post_from_range_keeps_him_on_the_angle() -> void:
	for side: float in [1.0, -1.0]:
		var puck: Vector2 = _drive_at_post(side, 7.5, 4.5, DT)
		var what: String = "%+.0f" % side
		assert_false(_brain._racing, "%s: not gone for the post" % what)
		assert_eq(_motor.route.rest, R.FEET, what)
		assert_almost_eq(_motor.route.spot.normalized().dot(puck.normalized()), 1.0, 1e-3,
				"%s: his spot on the angle line" % what)


# The same drive turned back out to the slot as he goes down: back up on his
# feet in front, square to the carrier.
func test_a_drive_at_the_post_cut_back_out_brings_him_back_up() -> void:
	for side: float in [1.0, -1.0]:
		var puck: Vector2 = _drive_at_post(side, 7.5, 1.0, 1.5)
		var what: String = "%+.0f" % side
		assert_eq(_brain.zone, Z.FRONT, what)
		assert_eq(_motor.rest, R.FEET, "%s: back up" % what)
		_faces(Vector2(_motor.x, _motor.z), puck, what)


# His depth from his own skating: the top of the crease unless the play asks
# for less; against a puck coming at him, no further out than C-cuts from a
# standstill set him on the floor before it reaches the crease; against one
# swinging across him, no further out than his T-push keeps on its angle.
func test_his_depth_answers_how_the_puck_moves() -> void:
	var skates := KeeperFootwork.new()
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var floor_m: float = KeeperPositioning.DEPTH_FLOOR_M
	var depth := func(puck: Vector2, v: Vector2) -> float:
		return KeeperPositioning.depth_for(puck, v, skates)
	assert_almost_eq(depth.call(Vector2(0.0, -6.0), Vector2.ZERO), top, 1e-6, "still: the top")
	assert_almost_eq(depth.call(Vector2(0.0, -8.0), Vector2(0.0, 2.0)), top, 1e-6, "a slow carrier: the top")
	assert_almost_eq(depth.call(Vector2(0.0, -6.0), Vector2(0.0, -8.0)), top, 1e-6, "going away: the top")
	var was: float = top
	for r: float in [12.0, 8.0, 6.0, 4.0, 3.0, 2.0, 1.0]:
		var d: float = depth.call(Vector2(0.0, -r), Vector2(0.0, 8.0))
		assert_lte(d, was + 1e-6, "a rush backs him in as it comes (%.0f m)" % r)
		assert_gte(d, floor_m - 1e-6, "never past the floor (%.0f m)" % r)
		var arrives: float = maxf(r - top, 0.0) / 8.0
		assert_lte(d - floor_m, GoaliePushRules.set_reach(skates.c_cut_speed, skates.accel, arrives) + 1e-6,
				"on the floor in time from there (%.0f m)" % r)
		was = d
	assert_lt(was, top - 0.5, "met deep")
	assert_lt(depth.call(Vector2(0.0, -4.0), Vector2(0.0, 12.0)), depth.call(Vector2(0.0, -4.0), Vector2(0.0, 6.0)),
			"a faster rush deeper")
	for lateral: float in [2.0, 5.0, 9.0]:
		var puck := Vector2(1.0, -4.0)
		var v: Vector2 = puck.normalized().orthogonal() * lateral
		var d: float = depth.call(puck, v)
		assert_lte(d * lateral / puck.length(), skates.t_push_speed + 1e-6,
				"his spot swings no faster than he T-pushes (%.0f m/s)" % lateral)
	assert_lt(depth.call(Vector2(1.0, -4.0), Vector2(-9.0, 0.0)), depth.call(Vector2(1.0, -4.0), Vector2(-3.0, 0.0)),
			"a faster swing deeper")


# A carrier of theirs skating across in front of him off a sharp angle, out of
# the bottom of the circle: his depth is one his T-push keeps on the angle of
# every point the carrier has to skate through before he could stop, not only
# where the carrier is, so he backs in as the carrier comes rather than out to
# meet him; wound up to shoot as he comes, the same. A carrier skating straight
# at the net, or stopped, asks nothing of it.
func test_a_carrier_coming_across_backs_him_in_ahead_of_his_swing() -> void:
	var skates := KeeperFootwork.new()
	for case: Array in [[Vector2(4.0, -2.5), 7.0, false], [Vector2(3.0, -2.2), 8.0, false], [Vector2(4.5, -3.0), 6.0, false],
			[Vector2(4.0, -2.5), 7.0, true], [Vector2(3.0, -2.2), 8.0, true]]:
		var puck: Vector2 = case[0]
		var speed: float = case[1]
		var v := Vector2(-speed, 0.0)
		var d: float = KeeperPositioning.depth_for(puck, v, skates, true, case[2])
		var stops: float = speed * speed / (2.0 * GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2)
		for i: int in 11:
			var p: Vector2 = puck + v.normalized() * stops * i / 10.0
			var swing: float = absf(p.cross(v)) / p.length_squared()
			assert_lte(d * swing, skates.t_push_speed + 1e-6,
					"%s at %.0f m/s: on the angle %.1f m along his way" % [puck, speed, stops * i / 10.0])
		var now: float = absf(puck.cross(v)) / puck.length_squared()
		assert_lt(d, skates.t_push_speed / now - 0.1, "%s: deeper than the swing he has now asks" % puck)
	var wide := Vector2(3.0, -3.0)
	assert_almost_eq(KeeperPositioning.swing_ahead(wide, -wide.normalized() * 8.0), 0.0, 1e-6,
			"skating straight at the net: no swing")
	assert_eq(KeeperPositioning.swing_ahead(wide, Vector2.ZERO), 0.0, "stopped: none")


# The lines from a puck `from_m` straight out to both posts, ice to bar: whether
# every one meets his gear, set in the low ready `depth` out, square to it.
func _hides_both_posts(from_m: float, depth: float) -> bool:
	var pose := KeeperPose.new()
	KeeperPoses.low_ready(pose)
	var skel := KeeperSkeleton.new()
	skel.pose(pose)
	var out := SweptDiscOBB.Result.new()
	var scratch := SweptDiscOBB.Result.new()
	var release := Vector3(0.0, GameRules.PUCK_COLLISION_HALF_HEIGHT, depth - from_m)
	var top: float = GameRules.NET_HEIGHT - GameRules.NET_POST_RADIUS - GameRules.PUCK_COLLISION_RADIUS
	var y: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
	while y <= top:
		for side: float in [-1.0, 1.0]:
			if KeeperGear.nearest(skel, release, Vector3(side * KeeperCoverage.MOUTH_HALF_M, y, depth),
					GameRules.PUCK_COLLISION_RADIUS, out, scratch) < 0:
				return false
		y += 0.05
	return true


# A carrier of theirs he meets no further back than hides both posts from the
# puck: one stopped in tight still holds him in, on that depth, where a loose
# puck lying there asks nothing; the nearer the deeper, the top of the crease
# from the slot, and deeper from well out to a side, where the mouth is
# narrower to the puck.
func test_a_carrier_is_met_where_he_hides_both_posts() -> void:
	var skates := KeeperFootwork.new()
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var floor_m: float = KeeperPositioning.DEPTH_FLOOR_M
	var puck := Vector2(0.0, -2.5)
	assert_almost_eq(KeeperPositioning.depth_for(puck, Vector2.ZERO, skates), top, 1e-6, "loose: the top")
	var held: float = KeeperPositioning.depth_for(puck, Vector2.ZERO, skates, true)
	assert_almost_eq(held, KeeperPositioning.closing_depth(puck), 1e-6, "carried: the closing depth")
	assert_lt(held, top - 0.5, "held in")
	for r: float in [1.5, 2.0, 2.5, KeeperPositioning.TIGHT_M]:
		var d: float = KeeperPositioning.depth_for(Vector2(0.0, -r), Vector2.ZERO, skates, true)
		assert_true(_hides_both_posts(r, d), "both posts hidden from %.1f m" % r)
		assert_false(_hides_both_posts(r, d - 0.3), "and not from 0.3 m further back (%.1f m)" % r)
	var was: float = floor_m
	for r: float in [1.2, 2.5, 3.5, 4.5, 6.0]:
		var d: float = KeeperPositioning.depth_for(Vector2(0.0, -r), Vector2.ZERO, skates, true)
		assert_gte(d, was - 1e-6, "further out the further off (%.1f m)" % r)
		was = d
	assert_almost_eq(was, top, 1e-6, "from the slot: the top")
	var wide: Vector2 = Vector2(sin(deg_to_rad(55.0)), -cos(deg_to_rad(55.0))) * 3.0
	assert_lt(KeeperPositioning.depth_for(wide, Vector2.ZERO, skates, true),
			KeeperPositioning.depth_for(Vector2(0.0, -3.0), Vector2.ZERO, skates, true), "from well out to a side: deeper")
	assert_gte(KeeperPositioning.depth_for(Vector2(0.0, -0.3), Vector2.ZERO, skates, true), floor_m - 1e-6,
			"never past the floor")


# A carrier coming at him backs him in ahead of himself: off the top of the
# crease no sooner than leaves him time, no faster than his C-cuts, onto the
# closing depth of where the carrier comes in tight and never past it, so a
# shot on the way in finds him out, not on the floor; a faster carrier sooner.
func test_a_carrier_coming_backs_him_in_to_where_he_comes_in_tight() -> void:
	var skates := KeeperFootwork.new()
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var tight_m: float = KeeperPositioning.TIGHT_M
	var tight: float = KeeperPositioning.closing_depth(Vector2(0.0, -tight_m))
	var speed: float = 8.5
	var step_m: float = 0.05
	var was: float = top
	var r: float = 14.0
	assert_almost_eq(KeeperPositioning.depth_for(Vector2(0.0, -r), Vector2(0.0, speed), skates, true), top, 1e-6,
			"far off: the top")
	while r > tight_m:
		var d: float = KeeperPositioning.depth_for(Vector2(0.0, -r), Vector2(0.0, speed), skates, true)
		assert_lte(d, was + 1e-6, "backed in as he comes (%.2f m)" % r)
		assert_lte(was - d, skates.c_cut_speed * step_m / speed + 1e-6, "no faster than his C-cuts (%.2f m)" % r)
		assert_gte(d, tight - 1e-6, "never past where he goes down (%.2f m)" % r)
		was = d
		r -= step_m
	assert_almost_eq(was, tight, 0.02, "on the closing depth as the carrier comes in tight")
	assert_lt(KeeperPositioning.depth_for(Vector2(0.0, -5.0), Vector2(0.0, 9.5), skates, true),
			KeeperPositioning.depth_for(Vector2(0.0, -5.0), Vector2(0.0, 3.0), skates, true), "a faster carrier sooner")
	assert_lte(KeeperPositioning.depth_for(Vector2(0.0, -4.0), Vector2(0.0, 6.0), skates, true),
			KeeperPositioning.depth_for(Vector2(0.0, -4.0), Vector2.ZERO, skates, true) + 1e-6, "coming at him already: no further out")


# A carrier sprinting down the wall to a sharp angle has him backed in before he
# gets there: from where he stands, his C-cuts have the ground back to the post
# side in the time the carrier cannot stop in. The same carrier standing, or
# coming at the net, draws no such retreat.
func test_a_carrier_going_by_to_a_sharp_angle_backs_him_in_early() -> void:
	var skates := KeeperFootwork.new()
	var down := Vector2(0.0, GameRules.DEFAULT_SKATER_MAX_SPEED_M_S)
	for side: float in [-1.0, 1.0]:
		var wide := Vector2(side * 4.0, -6.0)
		var still: float = KeeperPositioning.depth_for(wide, Vector2.ZERO, skates, true)
		var going: float = KeeperPositioning.depth_for(wide, down, skates, true)
		assert_lt(going, still - 0.2, "%+.0f: backed in for the one going by" % side)
		assert_almost_eq(KeeperPositioning.depth_for(wide, down, skates, true, true), still, 0.35,
				"%+.0f: not for a shot wound up" % side)
		assert_eq(KeeperPositioning._beats_to_the_post(wide, Vector2.ZERO, skates), INF, "%+.0f: standing" % side)
		assert_eq(KeeperPositioning._beats_to_the_post(Vector2(side * 1.0, -6.0), down, skates), INF,
				"%+.0f: coming at the net" % side)


# How far out a carrier takes him down: in tight standing still, and as far
# outside it as the carrier skates while he drops.
func test_he_goes_down_in_time_to_land_as_the_carrier_comes_in_tight() -> void:
	var drop_s: float = 0.12
	assert_almost_eq(KeeperPositioning.down_range(0.0, drop_s), KeeperPositioning.TIGHT_M, 1e-6, "still: in tight")
	assert_almost_eq(KeeperPositioning.down_range(-4.0, drop_s), KeeperPositioning.TIGHT_M, 1e-6, "skating away: in tight")
	assert_almost_eq(KeeperPositioning.down_range(9.0, drop_s), KeeperPositioning.TIGHT_M + 9.0 * drop_s, 1e-6,
			"coming: his drop's time of the carrier's skating further out")
	for coming: float in [0.0, 9.0]:
		for off: float in [-0.3, 0.3]:
			_brain = KeeperPositioning.new()
			_brain.play = KeeperPlayRead.new()
			_brain.play.theirs = true
			_brain.play.loose = false
			_motor = KeeperMotor.new()
			var within: float = KeeperPositioning.down_range(coming,
					_motor.save_move.drop_s * _motor.low_ready.fall_share())
			var puck := Vector2(0.0, -(within + off))
			_brain.decide(puck, Vector2(0.0, coming), _motor)
			_motor.x = _motor.route.spot.x
			_motor.z = _motor.route.spot.y
			_brain.decide(puck, Vector2(0.0, coming), _motor)
			assert_eq(_brain.kept_down, off < 0.0, "coming at %.0f m/s, %+.1f m off his range" % [coming, off])


# Asked down standing a few centimetres off his spot and turned off it, as a
# carrier sweeping across in tight has him every look, he drops at once rather
# than step or turn to it first.
func test_a_step_off_his_spot_in_tight_he_drops_rather_than_steps() -> void:
	for side: float in [-1.0, 1.0]:
		before_each()
		_brain.play = KeeperPlayRead.new()
		_brain.play.theirs = true
		_brain.play.loose = false
		_motor.x = side * 0.05
		_motor.z = -0.9
		_motor.yaw = -side * 0.3
		for i: int in int(0.3 / DT):
			if i % PLANNER_EVERY == 0:
				_brain.decide(Vector2(side * (0.4 - i * DT), -2.0), Vector2(-side, 0.5), _motor)
			_motor.step(DT)
			if i == PLANNER_EVERY:
				assert_true(_motor.drops(), "%+.0f: on his way down" % side)
		assert_ne(_motor.rest, R.FEET, "%+.0f: down" % side)


# Down with the puck taken across him from beside one post, his spot is never
# further out from his goal line than he is.
func test_down_a_puck_taken_across_him_never_draws_him_out() -> void:
	for side: float in [-1.0, 1.0]:
		var at := Vector2(-side * 0.6, -0.6)
		for x: float in [-0.9, -0.5, 0.0, 0.5, 0.9]:
			for out: float in [0.7, 1.2, 2.0]:
				var spot: Vector2 = KeeperPositioning._down_spot(Vector2(side * x, -out), at, 0.0, 1.0)
				assert_lte(-spot.y, 0.6 + 1e-4, "puck %.1f across, %.1f out" % [side * x, out])


# The share of the lines a shot from `from_m` straight out can take, no
# steeper than the steepest loft lifts it, that get by him `depth` out.
func _open_to_a_shot(skel: KeeperSkeleton, from_m: float, depth: float) -> float:
	var out := SweptDiscOBB.Result.new()
	var scratch := SweptDiscOBB.Result.new()
	var r: float = GameRules.PUCK_COLLISION_RADIUS
	var top: float = GameRules.NET_HEIGHT - GameRules.NET_POST_RADIUS - r
	var release := Vector3(0.0, GameRules.PUCK_COLLISION_HALF_HEIGHT, depth - from_m)
	var open: int = 0
	var all: int = 0
	var x: float = -KeeperCoverage.MOUTH_HALF_M
	while x <= KeeperCoverage.MOUTH_HALF_M + 1e-6:
		var reach: float = release.y + PlayerAttributes.steepest_loft_tan() * Vector2(x, from_m).length()
		var y: float = GameRules.PUCK_COLLISION_HALF_HEIGHT
		while y <= minf(top, reach) + 1e-6:
			all += 1
			if KeeperGear.nearest(skel, release, Vector3(x, y, depth), r, out, scratch) < 0:
				open += 1
			y += 0.06
		x += 0.06
	return float(open) / all


# In tight is where going down is the better shape: of the net a shot from
# there can reach (it cannot be lifted over him from that near), the butterfly
# shows no more than the low ready does; well outside it, where a shot gets up
# over the pads, it shows more.
func test_in_tight_the_butterfly_shows_a_shot_no_more_than_the_low_ready() -> void:
	var skates := KeeperFootwork.new()
	var pose := KeeperPose.new()
	var low := KeeperSkeleton.new()
	KeeperPoses.low_ready(pose)
	low.pose(pose)
	var down := KeeperSkeleton.new()
	KeeperPoses.butterfly(pose)
	down.pose(pose)
	for r: float in [1.5, 2.0, KeeperPositioning.TIGHT_M]:
		var d: float = KeeperPositioning.depth_for(Vector2(0.0, -r), Vector2.ZERO, skates, true)
		assert_lte(_open_to_a_shot(down, r, d), _open_to_a_shot(low, r, d), "%.1f m out: down" % r)
	var far: float = KeeperPositioning.TIGHT_M + 2.0
	var far_d: float = KeeperPositioning.depth_for(Vector2(0.0, -far), Vector2.ZERO, skates, true)
	assert_gt(_open_to_a_shot(down, far, far_d), _open_to_a_shot(low, far, far_d), "%.1f m out: on his feet" % far)


# Down, his spot gives ground with the carrier: back to where he hides both
# posts from the puck, never further out than he is. Sliding on the speed he
# dropped with, or where that is a move across the puck's line (a slide, turned
# to the carrier), all the way; straight back he gives only what his knees
# reach.
func test_down_he_gives_ground_with_the_carrier() -> void:
	var at := Vector2(0.0, -1.4)
	var puck := Vector2(0.0, -2.0)
	var knees: float = KeeperRoute.KNEE_REACH_M
	var hides: float = KeeperPositioning.closing_depth(puck)
	assert_lt(hides, at.length() - knees, "the carrier well inside where he dropped")
	assert_almost_eq(KeeperPositioning._down_spot(puck, at, 10.0, puck.length()).length(), hides, 1e-6,
			"sliding back further than it takes: all the way back")
	assert_almost_eq(KeeperPositioning._down_spot(puck, at, knees, puck.length()).length(), at.length() - knees,
			1e-6, "at rest, straight back: what his knees reach")
	var wide: Vector2 = Vector2(sin(deg_to_rad(50.0)), -cos(deg_to_rad(50.0))) * 2.0
	var across: Vector2 = KeeperPositioning._down_spot(wide, at, knees, wide.length())
	assert_almost_eq(absf(across.normalized().cross(wide.normalized())), 0.0, 1e-6, "the carrier gone wide: on the puck's line")
	var pushed: float = absf(at.cross(wide.normalized())) * tan(KeeperSlide.MAX_OFF_LINE_RAD)
	assert_gt(pushed, knees, "further across than his knees reach: a push")
	assert_almost_eq(across.length(), maxf(maxf(KeeperPositioning.closing_depth(wide), KeeperPositioning.DEPTH_FLOOR_M),
			at.dot(wide.normalized()) - pushed), 1e-6, "the nearest of it to him, less what the push across gives back")
	var out_far := Vector2(0.0, -1.8)
	var aside: Vector2 = Vector2(sin(deg_to_rad(20.0)), -cos(deg_to_rad(20.0))) * 2.0
	assert_lt(out_far.distance_to(KeeperPositioning._down_spot(aside, out_far, knees, aside.length())),
			out_far.distance_to(aside.normalized() * KeeperPositioning.closing_depth(aside)),
			"further out, the carrier a little aside: a shorter way than all the way back")
	for back: float in [10.0, knees]:
		var out_there := Vector2(0.0, -0.6)
		assert_almost_eq(KeeperPositioning._down_spot(Vector2(0.0, -2.6), out_there, back, 2.6).length(), out_there.length(),
				1e-6, "deeper than he need be: he takes no ground back on his knees")
	assert_almost_eq(KeeperPositioning._down_spot(Vector2(0.0, -3.6), Vector2(0.0, -1.5), 10.0, 3.6).length(),
			KeeperPositioning.closing_depth(Vector2(0.0, -KeeperPositioning.TIGHT_M)), 1e-6,
			"dropped for a carrier still outside tight: back to where he hides the posts from in tight")
	var nearer: Vector2 = KeeperPositioning._down_spot(puck, at, 10.0, 1.2)
	assert_lt(nearer.length(), hides, "the carrier coming on nearer: further back than hides the posts from where he is")
	assert_almost_eq(nearer.length(), maxf(KeeperPositioning.closing_depth(Vector2(0.0, -1.2)), KeeperPositioning.DEPTH_FLOOR_M),
			1e-6, "to where he hides them from there")


# How fast the speed he drops with takes him back along the puck's line:
# nothing standing or resting on his knees; skating, and down on that speed,
# its share along that line toward his net.
func test_the_speed_he_drops_with_takes_him_back_along_the_pucks_line() -> void:
	var puck := Vector2(0.0, -2.0)
	_motor.z = -1.4
	assert_eq(KeeperPositioning._carried_back(puck, _motor), 0.0, "standing: none")
	for back: Vector2 in [Vector2(0.0, 2.2), Vector2(2.2, 0.0), Vector2(0.0, -2.2)]:
		_motor = KeeperMotor.new()
		_motor.z = -1.4
		_motor.go_to(Vector2(_motor.x, _motor.z) + back, 0.0, R.FEET, back, true)
		for i: int in 30:
			_motor.step(DT)
		assert_almost_eq(KeeperPositioning._carried_back(puck, _motor), maxf(_motor.moving().y, 0.0), 1e-6,
				"%s, skating: its share back along the puck's line" % back)
		_motor.go_to(Vector2(_motor.x, _motor.z) + back.normalized() * 2.0, 0.0, R.DOWN)
		_motor.step(DT)
		assert_true(_motor.carries(), "%s: dropped as he skated" % back)
		assert_almost_eq(KeeperPositioning._carried_back(puck, _motor), maxf(_motor.moving().y, 0.0), 1e-6,
				"%s, down on it: what is left of it" % back)
	_motor = KeeperMotor.new()
	_motor.rest = R.DOWN
	assert_eq(KeeperPositioning._carried_back(puck, _motor), 0.0, "resting on his knees: none")


# How far he reads a carrier on: his stopping distance at a skater's hardest
# stop; all of it where his way goes by him, and where it runs into him, to
# half a stick short of him.
func test_a_carrier_is_read_on_no_further_than_he_has_to_go() -> void:
	var stop: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
	var was: float = 0.0
	for speed: float in [1.0, 3.0, 5.0, 8.0]:
		var far: float = KeeperPositioning._committed(speed)
		assert_almost_eq(far, speed * speed / (2.0 * stop), 1e-6, "%.0f m/s: his stopping distance" % speed)
		assert_gt(far, was, "%.0f m/s: further the faster he comes" % speed)
		was = far
	assert_eq(KeeperPositioning._committed(0.0), 0.0, "standing: nowhere")
	var at := Vector2(0.0, -1.2)
	var reach: float = GameRules.DEFAULT_STICK_LENGTH_M * 0.5
	var puck := Vector2(0.0, -3.5)
	var at_him := Vector2(0.0, 1.0)
	assert_eq(KeeperPositioning._short_of_him(puck, at_him, 1.0, at), 1.0, "coming at him but stopping well short: all of it")
	assert_almost_eq(KeeperPositioning._short_of_him(puck, at_him, 5.0, at), puck.distance_to(at) - reach, 1e-6,
			"on into him: to half a stick short of him")
	assert_eq(KeeperPositioning._short_of_him(Vector2(0.0, -1.5), at_him, 5.0, at), 0.0, "already on him: no further")
	var by_him: Vector2 = (Vector2(1.5, -0.7) - puck).normalized()
	assert_eq(KeeperPositioning._short_of_him(puck, by_him, 3.0, at), 3.0, "going wide by him: all of it")


# Where a carrier has to get to, across the mouth and toward the goal line,
# each as far as stopping that much of his motion carries him: one driving
# straight in has nowhere across to go, one with a sway in his stride only as
# far as stopping the sway takes, one skating across all of his stopping
# distance, and none further than stopping outright along his heading; and the
# puck led round by the angle his body sweeps, past a sharp angle no further
# round than the wider of the puck and where the body gets to.
func test_a_carrier_is_read_on_only_as_far_as_each_way_he_cannot_stop() -> void:
	var stop: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
	var straight: Vector2 = KeeperPositioning._committed_way(Vector2(0.0, 7.0))
	assert_almost_eq(straight.x, 0.0, 1e-6, "driving straight in: nowhere across")
	assert_almost_eq(straight.y, 49.0 / (2.0 * stop), 1e-6, "in: his stopping distance")
	var sway := Vector2(1.5, 6.0)
	assert_almost_eq(KeeperPositioning._committed_way(sway).x, 2.25 / (2.0 * stop), 1e-6, "a sway: as far as stopping it")
	assert_almost_eq(KeeperPositioning._committed_way(Vector2(-8.0, 0.0)).x, -64.0 / (2.0 * stop), 1e-6,
			"skating across: all of it across")
	for v: Vector2 in [sway, Vector2(0.0, 7.0), Vector2(-8.0, 0.0), Vector2(-3.0, 4.0), Vector2(5.0, -2.0)]:
		assert_lte(KeeperPositioning._committed_way(v).length(), KeeperPositioning._committed(v.length()) + 1e-6,
				"%s: no further than stopping outright along his heading carries him" % v)
	var body := Vector2(0.3, -3.1)
	var puck := Vector2(0.8, -2.9)
	assert_almost_eq(KeeperPositioning._led(puck, body, body * 0.5).distance_to(puck), 0.0, 1e-5,
			"a body coming straight at the net leads the puck nowhere")
	var beside := Vector2(1.6, -0.5)
	var led: Vector2 = KeeperPositioning._led(puck, Vector2(0.0, -3.0), beside)
	assert_lte(absf(KeeperPositioning._off_out(led)),
			maxf(absf(KeeperPositioning._off_out(puck)), absf(KeeperPositioning._off_out(beside))) + 1e-6,
			"past a sharp angle, led no further round than the wider of the puck and where he gets to")
	assert_lt(led.y, 0.0, "in front of his goal line")


# The live brain, down for a carrier of theirs who then carries wide round him
# toward the post: he stays on his knees, reads the carrier on along his way
# rather than pushing for where the puck was, and ends back by that post
# turned toward him, not left out in front with the carrier below him.
func test_a_carrier_going_round_him_is_pushed_back_to_the_post_with() -> void:
	for side: float in [1.0, -1.0]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_motor = KeeperMotor.new()
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		var what: String = "%+.0f" % side
		var body := Vector2(0.0, -9.0)
		var tick: int = 0
		var velocity := Vector2(0.0, 5.0)
		var round_to := Vector2(side * 1.5, -0.7)
		var was_down: bool = false
		var dropped_at: float = 0.0
		var t_round: float = 0.0
		while body.distance_to(round_to) > 0.05:
			if _brain.kept_down or was_down:
				if not was_down:
					dropped_at = Vector2(_motor.x, _motor.z).length()
				was_down = true
				velocity = (round_to - body).normalized() * 4.0
				t_round += DT
			body += velocity * DT
			_brain.play.step(DT, body, velocity, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
			if was_down and _motor.rest == R.FEET and _motor.is_idle():
				assert_ne(_motor.rest, R.FEET, "%s: back on his feet %.2f s into it" % [what, t_round])
				break
		assert_true(was_down, "%s: down for him as he came" % what)
		var at := Vector2(_motor.x, _motor.z)
		assert_gt(side * at.x, 0.0, "%s: across to his side" % what)
		assert_lt(at.length(), dropped_at - KeeperRoute.KNEE_REACH_M,
				"%s: back toward his net, not out where he dropped" % what)
		assert_lt(at.y, body.y + 0.3, "%s: the carrier not left below him" % what)
		assert_gt(-side * _motor.yaw, 0.0, "%s: turned toward the carrier" % what)


# Once he is down, he is not stood up while a puck from where the carrier has
# it cannot be lifted over his hands: the live brain, down for a carrier in
# tight who then backs out, stays on his knees until the carrier is far enough
# off for that, well outside tight, and gets up once he is.
func test_down_he_stays_down_until_the_puck_can_be_lifted_over_his_hands() -> void:
	_brain.play = KeeperPlayRead.new()
	_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var body := Vector2(0.0, -8.0)
	var tick: int = 0
	var was_down: bool = false
	var up_at: float = NAN
	var lift: float = PlayerAttributes.steepest_loft_tan()
	for phase: int in 2:
		var velocity := Vector2(0.0, 5.0) if phase == 0 else Vector2(0.0, -2.0)
		while (phase == 0 and body.y < -2.4) or (phase == 1 and body.y > -16.0 and is_nan(up_at)):
			body += velocity * DT
			_brain.play.step(DT, body, velocity, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
			was_down = was_down or _motor.rest == R.DOWN
			var reach: float = GameRules.PUCK_COLLISION_HALF_HEIGHT + lift * body.distance_to(Vector2(_motor.x, _motor.z))
			if was_down and phase == 1 and reach < 0.9 * KeeperHandsLow.highest():
				assert_ne(_motor.route.rest, R.FEET, "the carrier %.1f m out, no lifting it over his hands: not asked up" % -body.y)
			if was_down and _motor.rest == R.FEET and not _motor.drops() and is_nan(up_at):
				up_at = -body.y
	assert_true(was_down, "down for him in tight")
	assert_false(is_nan(up_at), "up once he has backed right off")
	assert_gt(up_at, KeeperPositioning.TIGHT_M + KeeperPositioning.MARGIN_M + 1.0, "not as soon as he is out of tight")
	assert_true(KeeperPositioning._clears_his_hands(Vector2(0.0, -9.0), Vector2(0.0, -1.2)), "from the top of the circles: over his hands")
	assert_false(KeeperPositioning._clears_his_hands(Vector2(0.0, -3.5), Vector2(0.0, -1.2)), "from just outside tight: not")


# The live brain against a carrier of theirs sprinting across the front of
# the crease from one wing to wide of the far post: he does not drop where he
# is and get left there, but is across to the carrier's side of his net and on
# the puck's line by the time the carrier is beside that post, and goes
# down for him once he pulls up there.
func test_a_carrier_sprinting_across_to_the_far_post_is_gone_with() -> void:
	for side: float in [1.0, -1.0]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_motor = KeeperMotor.new()
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		var from := Vector2(-side * 7.0, -9.0)
		var to := Vector2(side * 1.6, -1.5)
		var velocity: Vector2 = (to - from).normalized() * 9.0
		var body: Vector2 = from
		var tick: int = 0
		while body.distance_to(to) > 0.1:
			body += velocity * DT
			_brain.play.step(DT, body, velocity, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
		var what: String = "%+.0f" % side
		assert_gt(side * _motor.x, 0.0, "%s: across to the carrier's side of his net" % what)
		var off_line: float = absf(Vector2(_motor.x, _motor.z).dot(body.normalized().orthogonal()))
		assert_lt(off_line, 0.2, "%s: on the puck's line" % what)
		# The carrier pulls up dead there, as no skater does, and he skates on past
		# by a read before he settles.
		for i: int in int(0.5 / DT):
			_brain.play.step(DT, body, Vector2.ZERO, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
		assert_true(_brain.kept_down or _brain.planted or _motor.rest != R.FEET, "%s: playing him down" % what)


# A carrier of theirs in tight, him on the puck's line at the top of his crease: gone down for where
# the carrier drives at him, stayed up for while the carrier goes across him
# faster than his knees could follow, and gone down for once that is over.
func test_he_stays_up_for_a_carrier_his_knees_cannot_go_with() -> void:
	var puck := Vector2(0.0, -2.6)
	for case: Array in [[Vector2(0.0, 5.0), true], [Vector2(5.0, 0.0), false], [Vector2(-5.0, 0.0), false],
			[Vector2(0.5, 3.0), true]]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_motor = KeeperMotor.new()
		for i: int in 30:
			_brain.play.step(DT, puck, case[0], false, puck, true)
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		_brain.decide(puck, case[0], _motor)
		assert_eq(_brain.kept_down, case[1], "moving at %s" % case[0])
		_brain.decide(puck, Vector2.ZERO, _motor)
		assert_true(_brain.kept_down, "moving at %s, then stopped: down" % case[0])


# A carrier skating straight up the ice at him from off the middle: near the
# net the puck's angle opens faster than his knees shuffle, and still he is
# dropped for, where one as far out going across is stayed up for.
func test_a_carrier_coming_at_him_off_the_middle_he_drops_for() -> void:
	for side: float in [1.0, -1.0]:
		var puck := Vector2(1.2 * side, -2.8)
		var me: Vector2 = puck.normalized() * 1.1
		var up_the_ice := Vector2(0.0, 9.0)
		assert_gt(absf(puck.cross(up_the_ice)) * me.length(),
				KeeperSlide.KNEE_SHUFFLE_M_S * puck.length_squared(), "%+.0f: its angle opens too fast for his knees" % side)
		assert_false(KeeperPositioning._goes_by(puck, up_the_ice, me), "%+.0f: coming at him" % side)
		assert_true(KeeperPositioning._goes_by(puck, Vector2(-9.0 * side, 0.0), me), "%+.0f: going across him" % side)
		assert_true(KeeperPositioning._goes_by(Vector2(3.0 * side, -1.6), up_the_ice, me), "%+.0f: going by wide of him" % side)


# The live brain, going down for a carrier of theirs driving in, who passes
# across to a stick of theirs at the back door as he does: he is never asked
# up for it, and his knees take him across toward that stick's side.
func test_a_pass_across_from_in_tight_is_gone_for_on_his_knees() -> void:
	for side: float in [1.0, -1.0]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_motor = KeeperMotor.new()
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		var what: String = "%+.0f" % side
		var body := Vector2(0.0, -9.0)
		var velocity := Vector2(0.0, 6.0)
		var tick: int = 0
		while not _brain.kept_down and body.y < -2.0:
			body += velocity * DT
			_brain.play.step(DT, body, velocity, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
		assert_true(_brain.kept_down and (_motor.rest == R.DOWN or _motor.drops()), "%s: going down for him as he drives in" % what)
		var stick := Vector2(side * 1.8, -1.0)
		var puck: Vector2 = body
		var passed: Vector2 = (stick - puck).normalized() * KeeperPositioning.PASS_M_S
		var from_x: float = _motor.x
		var sticks := PackedVector2Array([stick])
		while puck.distance_to(stick) > 0.1:
			puck += passed * DT
			_brain.play.step(DT, puck, passed)
			_brain.play.read_pass(sticks)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
			assert_ne(_motor.route.rest, R.FEET, "%s: never asked up for the pass" % what)
		assert_true(_brain.play.meets or _brain.play.seeks, "%s: the pass read to a stick" % what)
		assert_gt(side * _motor.route.spot.x, 0.0, "%s: his spot across on the stick's side" % what)
		for i: int in int(0.6 / DT):
			_brain.play.step(DT, stick, Vector2.ZERO, false, stick, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
			assert_ne(_motor.route.rest, R.FEET, "%s: never asked up with it on the stick" % what)
		assert_gt(side * (_motor.x - from_x), 0.0, "%s: across toward it on his knees" % what)


# The live brain against a carrier of theirs who sells one side and stops
# there, braking as hard as a skater stops: skating across on a diagonal, and
# driving in with the puck pulled wide of the post. Down for him, he is never
# back on his feet, and with the carrier stopped he is on the puck's line, not
# pushed on round past it.
func test_a_carrier_who_sells_one_side_and_stops_is_not_slid_past() -> void:
	var stop: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2
	for wide: bool in [false, true]:
		for side: float in [1.0, -1.0]:
			_brain = KeeperPositioning.new()
			_brain.play = KeeperPlayRead.new()
			_motor = KeeperMotor.new()
			_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
			var what: String = "%s %+.0f" % ["driven wide" if wide else "diagonal", side]
			var from := Vector2(0.0, -7.0) if wide else Vector2(-side, -6.0)
			var way: Vector2 = Vector2(0.0, 1.0) if wide else (Vector2(side * 1.3, -2.2) - from).normalized()
			var cruise: float = (4.8 - 5.0 * 5.0 / (2.0 * stop)) / 5.0 if wide else 0.6
			var was_down: bool = false
			var body: Vector2 = from
			var puck: Vector2 = from
			for tick: int in int(2.4 / DT):
				var t: float = (tick + 1) * DT
				var braked: float = clampf(t - cruise, 0.0, 5.0 / stop)
				var speed: float = 5.0 - stop * braked if t > cruise else 5.0
				body = from + way * (5.0 * minf(t, cruise) + 5.0 * braked - 0.5 * stop * braked * braked)
				var sell: float = smoothstep(0.45, 0.85, t) if wide else 1.0
				puck = body + Vector2(side * (0.3 + sell) if wide else side * 0.45, 0.3)
				_brain.play.step(DT, puck, way * speed, false, body, true)
				if tick % PLANNER_EVERY == 0:
					_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
				_motor.step(DT)
				was_down = was_down or _motor.rest == R.DOWN
				if was_down and _motor.rest == R.FEET and not _motor.drops():
					assert_ne(_motor.rest, R.FEET, "%s: back on his feet at %.2f s" % [what, t])
					break
			assert_true(was_down, "%s: down for him" % what)
			var at := Vector2(_motor.x, _motor.z)
			assert_gt(atan2(side * puck.x, -puck.y), deg_to_rad(15.0), "%s: the carrier stopped well to one side" % what)
			var past: float = side * puck.normalized().cross(at)
			assert_lt(past, KeeperPositioning.SEAL_NEAR_M, "%s: not round past the puck's line" % what)
			assert_gt(past, -KeeperRoute.KNEE_REACH_M, "%s: within his knees' reach of it" % what)


# The live brain against a carrier of theirs skating straight in at a
# breakaway's pace: backed in as he comes but still out when the carrier is in
# shooting range, in the butterfly by the time he is in tight though the
# carrier outruns his C-cuts, giving ground on the speed he dropped with, and
# never carried past the floor.
func test_a_breakaway_is_met_out_and_played_down_in_tight() -> void:
	var speed: float = 8.5
	_brain.play = KeeperPlayRead.new()
	_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var body := Vector2(0.0, -16.0)
	var tick: int = 0
	var deepest: float = INF
	var at_range: float = NAN
	var dropped_at: float = NAN
	# Whether he was in the butterfly when the carrier came in tight: 0 not yet there.
	var at_tight: int = 0
	while body.y < -1.5:
		body.y += speed * DT
		_brain.play.step(DT, body, Vector2(0.0, speed), false, body, true)
		if tick % PLANNER_EVERY == 0:
			_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
		_motor.step(DT)
		tick += 1
		deepest = minf(deepest, -_motor.z)
		if is_nan(at_range) and body.y >= -3.5:
			at_range = -_motor.z
		if is_nan(dropped_at) and _brain.kept_down:
			dropped_at = -_motor.z
		if at_tight == 0 and body.y >= -KeeperPositioning.TIGHT_M:
			at_tight = 1 if _motor.save_move.is_set() or _motor.rest == R.DOWN else -1
	assert_gte(at_range, KeeperPositioning.closing_depth(Vector2(0.0, -3.5)) - 0.1,
			"3.5 m out: no further back than hides both posts")
	assert_true(_brain.kept_down, "played down once the carrier is in tight")
	assert_gt(at_tight, 0, "in the butterfly as the carrier came in tight, not starting his drop there")
	assert_lt(-_motor.z, dropped_at - 0.05, "the speed he dropped with still giving ground")
	# The carrier pulls up on top of him: the drop lands, and what speed he
	# carried onto his pads is spent.
	for i: int in int(1.0 / DT):
		_brain.play.step(DT, body, Vector2.ZERO, false, body, true)
		if tick % PLANNER_EVERY == 0:
			_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
		_motor.step(DT)
		tick += 1
		deepest = minf(deepest, -_motor.z)
	assert_eq(_motor.rest, R.DOWN, "down")
	assert_gte(deepest, KeeperPositioning.DEPTH_FLOOR_M - 0.02, "no deeper than the floor")


# A rush straight in on him: skated back as it comes, deep and set on the
# floor's side of the crease by the time it is on him, never deeper.
func test_a_rush_straight_in_backs_him_in() -> void:
	var speed: float = 8.0
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	_motor.z = -top
	var puck := Vector2(0.0, -16.0)
	var tick: int = 0
	var deepest: float = INF
	while puck.y < -2.5:
		puck.y += speed * DT
		if tick % PLANNER_EVERY == 0:
			_brain.decide(puck, Vector2(0.0, speed), _motor)
		_motor.step(DT)
		tick += 1
		deepest = minf(deepest, -_motor.z)
	assert_lt(-_motor.z, top - 0.6, "backed in as it came")
	assert_gte(deepest, KeeperPositioning.DEPTH_FLOOR_M - 0.02, "no deeper than the floor")


# Against a pass across to an open receiver he stands no further out than the
# push he has time for, once read, sets him on the receiver's angle: deeper
# for a near feed across the slot, nothing for one on his own line or one long
# enough to cross the crease for.
func test_a_receiver_across_the_slot_holds_him_deeper() -> void:
	var skates := KeeperFootwork.new()
	var read_s: float = GoalieSkillProfile.hard().reaction_delay_s
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var puck := Vector2(2.0, -6.0)
	assert_eq(KeeperPositioning.pass_depth(puck, puck * 0.5, skates, read_s), INF, "on his line: nothing")
	var far: float = KeeperPositioning.pass_depth(puck, Vector2(-9.0, -14.0), skates, read_s)
	assert_gt(far, top, "a long pass: nothing")
	var near := Vector2(-4.0, -9.0)
	var cap: float = KeeperPositioning.pass_depth(puck, near, skates, read_s)
	assert_lt(cap, top, "a feed across the slot: deeper")
	var wider: float = KeeperPositioning.pass_depth(puck, Vector2(-2.5, -3.0), skates, read_s)
	assert_lt(wider, cap + 1e-6, "a wider angle no further out")
	# From that depth the receiver's angle is a push he has time for.
	var time: float = puck.distance_to(near) / KeeperPositioning.PASS_M_S - read_s
	var spot: Vector2 = puck.normalized() * cap
	var along: float = maxf(spot.dot(near.normalized()), KeeperPositioning.DEPTH_FLOOR_M)
	assert_almost_eq(spot.distance_to(near.normalized() * along),
			GoaliePushRules.set_reach(skates.t_push_speed, skates.accel, time), 1e-4, "set on it in time")

	_brain.decide(puck, Vector2.ZERO, _motor)
	var alone: float = _motor.route.spot.length()
	_brain.play = KeeperPlayRead.new()
	_brain.play.receivers.append(near)
	_brain.decide(puck, Vector2.ZERO, _motor)
	assert_almost_eq(alone, KeeperPositioning.crease_edge(puck.normalized()), 1e-4, "alone: the top")
	assert_almost_eq(_motor.route.spot.length(), maxf(cap, KeeperPositioning.DEPTH_FLOOR_M), 1e-4,
			"with him open: the pass's depth")


# A shooter coming at him who winds up is a shot to be set for: he holds the
# top of the crease rather than backing in for the approach.
func test_a_shot_wound_up_on_the_rush_is_met_set_at_depth() -> void:
	var puck := Vector2(0.0, -4.0)
	var coming := Vector2(0.0, 8.0)
	_brain.play = KeeperPlayRead.new()
	_brain.decide(puck, coming, _motor)
	var backing: float = _motor.route.spot.length()
	_brain.play.winding_up = true
	_brain.decide(puck, coming, _motor)
	var top: float = KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	assert_lt(backing, top - 0.1, "the rush alone backs him in")
	assert_almost_eq(_motor.route.spot.length(), top, 1e-4, "wound up, set at the top")


# A pass read to a stick: his goal is set on that stick's angle, turned to it,
# not on the puck crossing; out from behind the net, in front of it, not on a
# post.
func test_a_pass_he_reads_he_plays_from_where_it_is_met() -> void:
	_brain.play = KeeperPlayRead.new()
	var puck := Vector2(3.0, -6.0)
	var meet := Vector2(-2.6, -6.0)
	_brain.play.meets = true
	_brain.play.meet = meet
	_brain.play.meet_s = 2.0
	_brain.decide(puck, Vector2(-15.0, 0.0), _motor)
	var line: Vector2 = meet.normalized()
	assert_almost_eq(_motor.route.spot, line * KeeperPositioning.crease_edge(line), Vector2.ONE * 1e-4,
			"on its angle at the top of the crease")
	_faces(_motor.route.spot, meet, "the pass")
	assert_eq(_motor.route.rest, R.FEET)
	_brain.decide(Vector2(0.5, 1.5), Vector2(0.0, -10.0), _motor)
	assert_eq(_brain.zone, Z.FRONT, "a pass out from behind the net: in front")
	assert_eq(_motor.route.rest, R.FEET)


# The distance from him inside which a shot of theirs reaches him before his
# legs and his drop from the ready stance could answer it.
func _sink_reach(play: KeeperPlayRead) -> float:
	return (play.legs_s() + _motor.save_move.drop_s) * KeeperPositioning.SHOT_M_S


func _asks_to_sink(puck: Vector2) -> bool:
	_brain.decide(puck, Vector2.ZERO, _motor)
	return _motor.low_ready.asked


func test_he_sinks_once_a_shot_could_beat_his_reaction() -> void:
	_brain.play = KeeperPlayRead.new()
	_brain.play.theirs = true
	_motor.z = -1.3
	var me := Vector2(_motor.x, _motor.z)
	var reach: float = _sink_reach(_brain.play)
	assert_true(_asks_to_sink(me + Vector2(0.0, -(reach - 0.3))), "inside it: sunk")
	var margin_m: float = KeeperPositioning.SINK_MARGIN_S * KeeperPositioning.SHOT_M_S
	assert_true(_asks_to_sink(me + Vector2(0.0, -(reach + margin_m * 0.5))), "just past it, sunk: held")
	assert_false(_asks_to_sink(me + Vector2(0.0, -(reach + margin_m + 0.3))), "past the margin: up")
	assert_false(_asks_to_sink(me + Vector2(0.0, -(reach + 0.3))), "up, just past it: stays up")
	_brain.play.theirs = false
	assert_false(_asks_to_sink(me + Vector2(0.0, -2.0)), "ours: no shot coming")
	_brain.play.theirs = true
	# On the post at a sharp angle too: standing tall there his body rides over
	# the band behind his near pad that a shot along the goal line comes in by.
	assert_true(_asks_to_sink(Vector2(4.0, -0.5)), "at a sharp angle, in reach: sunk on the post")
	assert_eq(_brain.zone, Z.SHARP)
	# Watched wound up, his read is quicker and he holds the ready stance closer in.
	_brain.play.watched_s = KeeperPlayRead.PRIME_S
	assert_lt(_sink_reach(_brain.play), reach, "primed: a shorter reach")
	assert_false(_asks_to_sink(me + Vector2(0.0, -(_sink_reach(_brain.play) + KeeperPositioning.SINK_MARGIN_S
			* KeeperPositioning.SHOT_M_S + 0.3))), "primed, past it: up")


# A pass he reads is shot from its meeting stick once it gets there.
func test_a_pass_he_reads_sinks_him_by_when_it_can_be_shot() -> void:
	_brain.play = KeeperPlayRead.new()
	_motor.z = -1.3
	var me := Vector2(_motor.x, _motor.z)
	var reach: float = _sink_reach(_brain.play)
	_brain.play.meets = true
	_brain.play.meet = me + Vector2(0.0, -(reach * 0.5))
	_brain.play.meet_s = 0.05
	assert_true(_asks_to_sink(Vector2(3.0, -6.0)), "met close, soon: sunk")
	_brain.play.meet_s = 1.0
	assert_false(_asks_to_sink(Vector2(3.0, -6.0)), "met close, later: up, to move")


# A carrier of theirs skated from the wing to just outside the post on `side`
# and held there; the read his, the puck carried. Where the carrier stopped.
func _carry_to_post(side: float) -> Vector2:
	_brain = KeeperPositioning.new()
	_brain.play = KeeperPlayRead.new()
	_brain.play.loose = false
	_brain.play.theirs = true
	_motor = KeeperMotor.new()
	_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var stop := Vector2(1.2 * side, -0.5)
	var puck := Vector2(3.5 * side, -5.0)
	var tick: int = 0
	var held: float = 0.0
	while held < 1.5:
		var v: Vector2 = (stop - puck).normalized() * 5.0 if puck != stop else Vector2.ZERO
		puck = puck.move_toward(stop, 5.0 * DT)
		if puck == stop:
			held += DT
		if tick % PLANNER_EVERY == 0:
			_brain.decide(puck, v, _motor)
		_motor.step(DT)
		tick += 1
	return puck


# In tight beside the post he is down in the butterfly on it: his pad seals the
# ice inside the post against a puck jammed in, and he is asked to turn toward
# the carrier no further than a slide back across to the far post still goes.
func test_a_carrier_in_tight_beside_the_post_is_met_planted_on_it() -> void:
	var pose := KeeperPose.new()
	var skel := KeeperSkeleton.new()
	for side: float in [1.0, -1.0]:
		var puck: Vector2 = _carry_to_post(side)
		var what: String = "%+.0f" % side
		assert_true(_brain.planted, what)
		assert_eq(_motor.rest, R.DOWN, "%s: down" % what)
		_motor.pose(pose)
		skel.pose(pose)
		_assert_near_post_met(puck, side, Vector2(_motor.x, _motor.z), _motor.yaw, skel, what, JAMMED_M)
		assert_lte(absf(_motor.route.facing), KeeperSlide.MAX_OFF_LINE_RAD + 1e-4, "%s: asked to turn no further than a slide" % what)
		assert_lte(absf(_motor.yaw), KeeperSlide.MAX_OFF_LINE_RAD + KeeperRoute.DOWN_FACED_RAD + 1e-4,
				"%s: turned no further than that and what his trunk makes up" % what)
		assert_gt(-side * _motor.yaw, 0.0, "%s: turned toward the carrier" % what)


# Down for a carrier in front of him who then walks the puck out wide of the
# post at a sharp angle, never driving at it: the post is his there too, planted
# on it with the ice inside it sealed, not laid along the puck's line with the
# post open behind his pad.
func test_down_for_a_carrier_who_walks_wide_of_the_post_he_plants_on_it() -> void:
	var pose := KeeperPose.new()
	var skel := KeeperSkeleton.new()
	for side: float in [1.0, -1.0]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_brain.play.loose = false
		_brain.play.theirs = true
		_motor = KeeperMotor.new()
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		var what: String = "%+.0f" % side
		var puck := Vector2(0.0, -7.0)
		var was_down: bool = false
		var tick: int = 0
		for leg: Array in [[Vector2(0.0, -2.2), 5.0], [Vector2(1.3 * side, -0.4), 3.0]]:
			var to: Vector2 = leg[0]
			var held: float = 0.0
			while held < 1.5:
				var v: Vector2 = (to - puck).normalized() * float(leg[1]) if puck != to else Vector2.ZERO
				puck = puck.move_toward(to, float(leg[1]) * DT)
				if puck == to:
					held += DT
				if tick % PLANNER_EVERY == 0:
					_brain.decide(puck, v, _motor)
				_motor.step(DT)
				tick += 1
			was_down = was_down or _brain.kept_down
		assert_true(was_down, "%s: down for him in front first" % what)
		assert_eq(_brain.zone, Z.SHARP, "%s: the puck at a sharp angle" % what)
		assert_true(_brain.planted, "%s: planted on the post" % what)
		assert_eq(_motor.rest, R.DOWN, "%s: down throughout" % what)
		_motor.pose(pose)
		skel.pose(pose)
		_assert_near_post_met(puck, side, Vector2(_motor.x, _motor.z), _motor.yaw, skel, what, JAMMED_M)
		assert_lte(absf(_motor.route.facing), KeeperSlide.MAX_OFF_LINE_RAD + 1e-4, "%s: asked to turn no further than a slide" % what)
		assert_lte(absf(_motor.yaw), KeeperSlide.MAX_OFF_LINE_RAD + KeeperRoute.DOWN_FACED_RAD + 1e-4,
				"%s: turned no further than that and what his trunk makes up" % what)


# From the plant, the carrier cuts across the top of the crease to the far
# side: he goes with him on his knees, never back up on his feet, and ends
# across, square to him.
func test_a_cut_across_from_the_post_is_slid_with_on_his_knees() -> void:
	for side: float in [1.0, -1.0]:
		var puck: Vector2 = _carry_to_post(side)
		var what: String = "%+.0f" % side
		var to := Vector2(-0.9 * side, -0.9)
		var tick: int = 0
		var t: float = 0.0
		while t < 3.0:
			var v: Vector2 = (to - puck).normalized() * 3.0 if puck != to else Vector2.ZERO
			puck = puck.move_toward(to, 3.0 * DT)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(puck, v, _motor)
			_motor.step(DT)
			tick += 1
			t += DT
			if _motor.rest == R.FEET:
				assert_ne(_motor.rest, R.FEET, "%s: up at %.2f s" % [what, t])
				break
		assert_eq(_motor.rest, R.DOWN, "%s: down" % what)
		assert_gt(-side * _motor.x, 0.0, "%s: across" % what)
		assert_almost_eq(_forward(_motor.yaw).dot((puck - Vector2(_motor.x, _motor.z)).normalized()), 1.0,
				1.0 - cos(KeeperRoute.DOWN_FACED_RAD), "%s: square to the carrier" % what)


# Out of tight, a carrier of theirs holding the puck out to one side: he
# faces the puck where it is, and stands off its angle line toward the
# carrier's body by a share of what a pull across would leave him short,
# nearer the puck's line than the body's, either side alike. A puck held in
# front of the body, one wound up to shoot, or one with no carrier he reads,
# he stands square on.
func test_out_of_tight_he_squares_to_the_puck_and_keeps_a_little_for_the_pull() -> void:
	var body := Vector2(0.0, -6.3)
	for held: float in [0.9, -0.9, 0.0]:
		for winding: bool in [false, true]:
			for carried: bool in [true, false]:
				_brain = KeeperPositioning.new()
				_brain.play = KeeperPlayRead.new()
				_brain.play.theirs = true
				_brain.play.loose = false
				_brain.play.winding_up = winding
				if carried:
					_brain.play.carrier = body
				_motor = KeeperMotor.new()
				_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
				var puck := Vector2(held, -6.0)
				var what: String = "%+.1f held%s%s" % [held, ", wound up" if winding else "", "" if carried else ", no body read"]
				_brain.decide(puck, Vector2.ZERO, _motor)
				var spot: Vector2 = _motor.route.spot
				assert_eq(_motor.route.rest, R.FEET, "%s: on his feet" % what)
				assert_gt(spot.dot(puck), 0.0, "%s: out toward it" % what)
				assert_almost_eq(_forward(_motor.route.facing).dot((puck - spot).normalized()), 1.0, 1e-4,
						"%s: facing the puck" % what)
				var off_puck: float = absf(spot.normalized().cross(puck.normalized()))
				if held == 0.0 or winding or not carried:
					assert_almost_eq(off_puck, 0.0, 1e-4, "%s: on the puck's angle line" % what)
					continue
				var off_body: float = absf(spot.normalized().cross(body.normalized()))
				assert_gt(off_puck, 1e-3, "%s: off the puck's line" % what)
				assert_lt(off_puck, off_body, "%s: nearer it than the body's" % what)
				assert_eq(signf(spot.x), signf(held), "%s: on the puck's side of his body" % what)
				assert_lt(absf(spot.x), absf(_stood_on(puck).x), "%s: toward the body from where the puck alone puts him" % what)


# Where the brain stands him for a carrier of theirs' puck at `puck` with no
# body read.
func _stood_on(puck: Vector2) -> Vector2:
	var brain := KeeperPositioning.new()
	brain.play = KeeperPlayRead.new()
	brain.play.theirs = true
	brain.play.loose = false
	var motor := KeeperMotor.new()
	motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	brain.decide(puck, Vector2.ZERO, motor)
	return motor.route.spot


# The hedge is a share of an even split: with time after his read to make up
# the whole of a pull, none; with none, HEDGE_SHARE of the way to the body's
# line; never past the body.
func test_the_hedge_is_what_he_could_not_make_up_of_a_pull() -> void:
	_brain.play = KeeperPlayRead.new()
	_brain.play.theirs = true
	_brain.play.loose = false
	_brain.play.carrier = Vector2(0.0, -6.3)
	_motor.z = -1.8
	var puck := Vector2(0.9, -6.0)
	_brain.play.delay_s = 10.0
	var slow: Vector2 = _brain._hedged(puck, _motor)
	assert_almost_eq(slow.x, puck.x * (1.0 - KeeperPositioning.HEDGE_SHARE), 1e-4, "no time to make any of it up: the whole share")
	assert_almost_eq(slow.y, puck.y, 1e-4, "across his body only")
	_brain.play.delay_s = 0.0
	_motor.footwork.shuffle_speed = 100.0
	_motor.footwork.accel = 10000.0
	assert_almost_eq(_brain._hedged(puck, _motor).x, puck.x, 1e-4, "quick enough to make all of it up: none")
	_motor = KeeperMotor.new()
	_motor.z = -1.8
	_brain.play.delay_s = GoalieSkillProfile.hard().reaction_delay_s
	var hard: float = _brain._hedged(puck, _motor).x
	_brain.play.delay_s = GoalieSkillProfile.easy().reaction_delay_s
	assert_lte(_brain._hedged(puck, _motor).x, hard, "a slower read keeps no less for the pull")
	assert_gt(hard, 0.0, "never past the body")


# A carrier of theirs in tight in front of him, the puck held anywhere across
# him: he goes down on the puck's line, square to it.
func test_in_tight_he_goes_down_on_the_pucks_line() -> void:
	for held: float in [0.0, 0.8, -0.8]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_motor = KeeperMotor.new()
		_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
		var body := Vector2(0.0, -2.4)
		var puck: Vector2 = body + Vector2(held, 0.3)
		var tick: int = 0
		for i: int in int(2.5 / DT):
			_brain.play.step(DT, puck, Vector2.ZERO, false, body, true)
			if tick % PLANNER_EVERY == 0:
				_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
			_motor.step(DT)
			tick += 1
		var what: String = "%+.1f held" % held
		var at := Vector2(_motor.x, _motor.z)
		assert_eq(_motor.rest, R.DOWN, "%s: down" % what)
		assert_lte(absf(at.normalized().cross(puck.normalized())) * at.length(), KeeperPositioning.SEAL_NEAR_M,
				"%s: on the puck's line" % what)
		assert_almost_eq(_forward(_motor.yaw).dot((puck - at).normalized()), 1.0,
				1.0 - cos(KeeperRoute.DOWN_FACED_RAD), "%s: square to it" % what)


# Down with the carrier at a sharp angle further off the post than he plants
# for: the plan is the same every time it is asked, never the plant one time
# and his feet the next.
func test_down_with_a_carrier_wide_beyond_the_plant_his_plan_holds() -> void:
	for side: float in [1.0, -1.0]:
		_brain = KeeperPositioning.new()
		_brain.play = KeeperPlayRead.new()
		_brain.play.loose = false
		_brain.play.theirs = true
		_motor = KeeperMotor.new()
		_motor.rest = R.DOWN
		var off: float = KeeperPositioning.TIGHT_M + 2.0 * KeeperPositioning.MARGIN_M
		var puck := Vector2(side * (GameRules.NET_HALF_WIDTH + off), -0.6)
		_brain.decide(puck, Vector2.ZERO, _motor)
		assert_eq(_brain.zone, Z.SHARP, "%+.0f: the puck at a sharp angle" % side)
		var first: bool = _brain.planted
		for i: int in 6:
			_brain.decide(puck, Vector2.ZERO, _motor)
			assert_eq(_brain.planted, first, "%+.0f: asked again (%d), the same plan" % [side, i])


# The live brain, set on a passer at the left point, who passes at `pace` to the
# far dot: where he is off that stick's angle and how fast he goes as it is struck.
func _pass_to_the_far_dot(pace: float, loaded: bool) -> Vector2:
	_brain = KeeperPositioning.new()
	_brain.play = KeeperPlayRead.new()
	_motor = KeeperMotor.new()
	var puck := Vector2(-6.0, -16.5)
	var stick := Vector2(GameRules.END_ZONE_FACEOFF_DOT_X, -KeeperPositioning.DOT_LINE_M)
	var sticks := PackedVector2Array([stick])
	var wound_up := PackedByteArray([1 if loaded else 0])
	var at: Vector2 = puck.normalized() * KeeperPositioning.crease_edge(puck.normalized())
	_motor.x = at.x
	_motor.z = at.y
	_motor.yaw = KeeperPositioning.facing(at, puck)
	_brain.play.eyes = at
	var tick: int = 0
	var passed := Vector2.ZERO
	for i: int in 90:
		_brain.play.step(DT, puck, passed, false, puck, true)
		if tick % PLANNER_EVERY == 0:
			_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
		_motor.step(DT)
		tick += 1
	passed = (stick - puck).normalized() * pace
	for i: int in int(puck.distance_to(stick) / pace / DT):
		puck += passed * DT
		_brain.play.step(DT, puck, passed)
		if tick % PLANNER_EVERY == 0:
			_brain.play.read_pass(sticks, wound_up)
			_brain.decide(_brain.play.puck, _brain.play.motion, _motor)
		_motor.step(DT)
		tick += 1
	return Vector2(absf(stick.normalized().cross(Vector2(_motor.x, _motor.z))), _motor.moving().length())


func test_a_one_timer_he_gets_across_for_is_met_set() -> void:
	var soft: Vector2 = _pass_to_the_far_dot(12.0, true)
	assert_lt(soft.x, 0.35, "across for it")
	assert_lt(soft.y, 0.2, "and set")
	assert_false(_brain.crossing, "on his feet")


func test_a_one_timer_that_beats_him_across_he_slides_for() -> void:
	var hard: Vector2 = _pass_to_the_far_dot(16.0, true)
	assert_gt(hard.x, KeeperSave.SQUARE_M, "short of its angle as it is struck")
	assert_gt(hard.y, 1.0, "still coming")
	assert_true(_brain.crossing and _motor.drops(), "on his way down across")
	var x: float = _motor.x
	for i: int in int(0.3 / DT):
		if i % PLANNER_EVERY == 0:
			_brain.decide(Vector2(0.0, -30.0), Vector2.ZERO, _motor)
		_motor.step(DT)
	assert_gt(_motor.x, x + 0.2, "carried on across, whatever the puck does now")
	assert_true(_motor.rest != R.FEET or _motor.down_in_a_save(), "down")
	_pass_to_the_far_dot(16.0, false)
	assert_false(_brain.crossing, "no shot loaded: still going across on his feet")


# Down in a save he has just let go, his rebound lying loose out front and an
# opponent `away` metres from it: whether he is asked onto his feet.
func _gets_up_to_a_rebound(away: float) -> bool:
	_brain = KeeperPositioning.new()
	_brain.play = KeeperPlayRead.new()
	_motor = KeeperMotor.new()
	_motor.z = -KeeperPositioning.crease_edge(Vector2(0.0, -1.0))
	var puck := Vector2(0.0, -3.4)
	_brain.opponents = PackedVector2Array([puck + Vector2(0.0, -away)])
	for i: int in 60:
		_brain.play.step(DT, puck, Vector2.ZERO)
	_motor.save(KeeperSaveMove.Low.BUTTERFLY, 1.0)
	while not _motor.save_move.is_set():
		_motor.step(DT)
	_motor.end_save()
	for tick: int in int(0.6 / DT):
		if tick % PLANNER_EVERY == 0:
			_brain.decide(puck, Vector2.ZERO, _motor)
		_motor.step(DT)
	return _motor.rest == R.FEET or _motor.route.rest == R.FEET


func test_a_rebound_an_opponent_is_on_is_waited_on_down() -> void:
	assert_false(_gets_up_to_a_rebound(3.0), "a man on it before he could be up")
	assert_true(_gets_up_to_a_rebound(15.0), "nobody near: up")
