extends GutTest

# The keeper given where to be (KeeperMotor.go_to / seal, KeeperRoute): from
# every rest to every kind of goal he gets there, every tick unbroken (nothing
# jumping, his gear out of the ice, his arms on the stick), every move he
# makes one he can make, and in the time the route planned, which is what the
# brain will read; the shuffle taken where it is no slower than the T-push, a
# turn before the feet; in the RVH a post or a spot across pushed off the post
# for; and a spot or facing moved under a move taken on by it.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PAD_GIVE_M: float = 0.025
const HARD_GIVE_M: float = 0.005
const MAX_BONE_STEP_M: float = 12.0 * DT  # nothing on him moves 12 m/s
const GOAL_LINE_Z: float = 0.35
# The planned time against the time taken. The route prices each move in the
# whole ticks the motor makes it in; a footwork phase change that falls inside a
# tick, and a slide's turn as it loads, still land a tick either side, and a
# way strings several moves together.
const PLAN_TOLERANCE_S: float = 2.5 * DT
const B := KeeperSkeleton.Bone
const R := KeeperRoute.Rest
const DO := KeeperRoute.Do

var _motor: KeeperMotor = null
var _pose := KeeperPose.new()
var _skel := KeeperSkeleton.new()


func before_each() -> void:
	_motor = KeeperMotor.new()


func _iron(post_side: float) -> Vector2:
	return Vector2(post_side * GameRules.NET_HALF_WIDTH, GOAL_LINE_Z)


func _place(rest: int, at: Vector2, turn: float) -> void:
	_motor = KeeperMotor.new()
	if rest == R.POST:
		_motor.x = 0.0
		_motor.z = -0.5
		_motor.seal(_iron(signf(at.x)), signf(at.x))
		_run_checked("onto the post")
		return
	_motor.rest = rest
	_motor.x = at.x
	_motor.z = at.y
	_motor.yaw = turn


func _world(v: Vector3) -> Vector3:
	return Basis(Vector3.UP, _motor.yaw) * v + Vector3(_motor.x, 0.0, _motor.z)


func _bones() -> Array[Vector3]:
	_motor.pose(_pose)
	_skel.pose(_pose)
	var out: Array[Vector3] = []
	for b: int in KeeperSkeleton.BONE_COUNT:
		out.append(_world(_skel.xf[b].origin))
	return out


func _lowest(part: int) -> float:
	var t: Transform3D = KeeperGear.box(_skel, part)
	var h: Vector3 = KeeperGear.half_extents(part)
	return t.origin.y - absf(t.basis.x.y) * h.x - absf(t.basis.y.y) * h.y - absf(t.basis.z.y) * h.z


# Steps until he is where he was asked to be, checking every tick; the time it
# took.
func _run_checked(what: String, limit: float = 6.0) -> float:
	var was: Array[Vector3] = _bones()
	var t: float = 0.0
	while not _motor.is_idle() and t < limit:
		_motor.step(DT)
		t += DT
		# Only a breach is asserted: every tick of every way would flood the log.
		var at: Array[Vector3] = _bones()
		var when: String = "%s t %.3f" % [what, t]
		for b: int in KeeperSkeleton.BONE_COUNT:
			if at[b].distance_to(was[b]) >= MAX_BONE_STEP_M:
				assert_lt(at[b].distance_to(was[b]), MAX_BONE_STEP_M, "%s bone %d" % [when, b])
		was = at
		for part: int in KeeperGear.PART_COUNT:
			var soft: bool = KeeperGear.save_part(part) == GoalieSaveRules.SavePart.PAD
			if _lowest(part) < -(PAD_GIVE_M if soft else HARD_GIVE_M):
				assert_gte(_lowest(part), -(PAD_GIVE_M if soft else HARD_GIVE_M),
						"%s %s" % [when, KeeperGear.Part.keys()[part]])
		var glove_wrist: Vector3 = _skel.xf[B.FOREARM_G] * Vector3(0.0, -KeeperAnatomy.FOREARM_M, 0.0)
		var blocker_wrist: Vector3 = _skel.xf[B.FOREARM_B] * Vector3(0.0, -KeeperAnatomy.FOREARM_M, 0.0)
		var glove_gap: float = glove_wrist.distance_to(_skel.xf[B.HAND_G].origin)
		var blocker_gap: float = blocker_wrist.distance_to(_skel.xf[B.HAND_B] * KeeperAnatomy.BLOCKER_WRIST)
		if glove_gap > 0.002:
			assert_almost_eq(glove_gap, 0.0, 0.002, "%s: the glove arm reaches its hand" % when)
		if blocker_gap > 0.002:
			assert_almost_eq(blocker_gap, 0.0, 0.002, "%s: the blocker arm reaches the stick" % when)
	assert_true(_motor.is_idle(), "%s: there inside %.0f s" % [what, limit])
	return t


func test_from_every_rest_to_every_goal_he_gets_there_in_the_time_planned() -> void:
	var starts: Array = [
		[R.FEET, Vector2(0.0, -0.6), 0.0], [R.FEET, Vector2(0.5, -0.3), 0.4],
		[R.DOWN, Vector2(-0.3, -0.5), 0.0], [R.DOWN, Vector2(0.6, -0.9), 0.0],
		[R.POST, Vector2(1.0, 0.0), 0.0], [R.POST, Vector2(-1.0, 0.0), 0.0],
	]
	# On his feet across, forward, steeper than a diagonal, a short step, a
	# shorter one off his line and a far one with a turn his trunk leads; down
	# across, near, turned, a step off his line and far and turned; sealed on
	# either post.
	var goals: Array = [
		[R.FEET, Vector2(-0.8, -0.5), -0.3], [R.FEET, Vector2(0.0, -1.2), 0.0],
		[R.FEET, Vector2(0.4, -1.3), 0.0], [R.FEET, Vector2(0.15, -0.6), 0.0],
		[R.FEET, Vector2(-0.05, -0.62), 0.0], [R.FEET, Vector2(1.6, -0.9), 0.5],
		[R.DOWN, Vector2(0.9, -0.4), 0.0], [R.DOWN, Vector2(-0.2, -0.6), 0.0], [R.DOWN, Vector2(0.3, -0.7), -0.5],
		[R.DOWN, Vector2(0.05, -0.55), 0.0], [R.DOWN, Vector2(-0.9, -1.0), 0.6],
		[R.POST, Vector2(1.0, 0.0), 0.0], [R.POST, Vector2(-1.0, 0.0), 0.0],
	]
	for start: Array in starts:
		for goal: Array in goals:
			_place(start[0], start[1], start[2])
			var spot: Vector2 = goal[1]
			var post_side: float = signf(spot.x)
			if goal[0] == R.POST:
				_motor.seal(_iron(post_side), post_side)
			else:
				_motor.go_to(spot, goal[2], goal[0])
			var what: String = "%s %s to %s %s" % [R.keys()[start[0]], start[1], R.keys()[goal[0]], spot]
			var planned: float = _motor.time_to_goal()
			var took: float = _run_checked(what)
			assert_almost_eq(took, planned, PLAN_TOLERANCE_S, "%s: in the time planned" % what)
			assert_eq(_motor.rest, goal[0], "%s: resting as asked" % what)
			assert_eq(_motor.refused, 0, "%s: every move one he could make" % what)
			var at := Vector2(_motor.x, _motor.z)
			if goal[0] == R.POST:
				assert_eq(_motor.post.side, post_side, "%s: on that post" % what)
				assert_almost_eq(at, _motor.post.seal_spot(_iron(post_side), post_side),
						Vector2.ONE * KeeperRoute.THERE_M, "%s: sealed" % what)
			else:
				assert_almost_eq(at, spot, Vector2.ONE * KeeperRoute.THERE_M, "%s: on the spot" % what)
			if goal[0] == R.FEET:
				assert_almost_eq(_motor.yaw, float(goal[2]), KeeperRoute.FACED_RAD, "%s: facing" % what)
			elif goal[0] == R.DOWN:
				assert_almost_eq(_motor.yaw, float(goal[2]), KeeperRoute.DOWN_FACED_RAD, "%s: facing" % what)


# A spot near him he skates to, turning as he goes; one past the glide's reach
# a T-push takes him to, straight or on a diagonal.
func test_a_near_spot_is_skated_to_and_a_far_one_pushed_for() -> void:
	_motor.go_to(Vector2(0.3, 0.0), 0.0)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.GLIDE, "0.3 m across")
	_motor.go_to(Vector2(-0.5, -0.4), 0.3)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.GLIDE, "near, on a diagonal and turned")
	_motor.go_to(Vector2(-1.5, 0.0), 0.0)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.T_PUSH, "1.5 m across")
	_motor.go_to(Vector2(-1.2, -0.9), 0.0)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.T_PUSH, "a far diagonal")


# Past the glide's reach, a turn his trunk can lead is made on the way; a
# bigger one before his feet move.
func test_he_turns_on_the_way_or_before_his_feet_move() -> void:
	var within: float = KeeperMotor.LEAD_MAX_RAD * 0.8
	_motor.go_to(Vector2(1.5, 0.0), within)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.T_PUSH, "a turn within the lead")
	var beyond: float = KeeperMotor.LEAD_MAX_RAD * 1.5
	_motor.go_to(Vector2(1.5, 0.0), beyond)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.FACE, "a turn beyond it")
	assert_eq(_motor.route.first_side, beyond)


# A spot down one move away, turned within his trunk's lead: his trunk turns
# on the way and his skates catch up as he sets, with no pivot of its own and
# no rotation on his knees. Turned further, his trunk stays square on the way.
func test_his_trunk_leads_toward_a_spot_down() -> void:
	var spot := Vector2(0.9, -1.1)
	var within: float = KeeperMotor.LEAD_MAX_RAD * 0.8
	for turn: float in [within, -within, KeeperMotor.LEAD_MAX_RAD * 1.5]:
		_place(R.FEET, Vector2(0.0, -1.0), 0.0)
		_motor.go_to(spot, turn, R.DOWN)
		var led: bool = absf(turn) <= KeeperMotor.LEAD_MAX_RAD
		var what: String = "turned %.2f" % turn
		var planned: float = _motor.time_to_goal()
		var most: float = 0.0
		var pivots: int = 0
		var rotates: int = 0
		var t: float = 0.0
		while not _motor.is_idle() and t < 6.0:
			var pushing: bool = _motor._mover == KeeperMotor.Mover.FOOTWORK \
					and _motor.footwork.phase != KeeperFootwork.Phase.SET
			_motor.step(DT)
			t += DT
			if pushing:
				most = maxf(most, absf(_motor.lead))
			pivots += int(_motor._mover == KeeperMotor.Mover.PIVOT)
			rotates += int(_motor.slide.turns())
		assert_eq(_motor.rest, R.DOWN, "%s: down" % what)
		assert_almost_eq(Vector2(_motor.x, _motor.z), spot, Vector2.ONE * KeeperRoute.THERE_M, "%s: there" % what)
		assert_almost_eq(_motor.yaw, turn, KeeperRoute.DOWN_FACED_RAD, "%s: facing" % what)
		assert_almost_eq(t, planned, PLAN_TOLERANCE_S, "%s: in the time planned" % what)
		if led:
			assert_almost_eq(most, absf(turn), 1e-4, "%s: his trunk turned to it on the way" % what)
			assert_eq(pivots + rotates, 0, "%s: no turn of its own" % what)
		else:
			assert_eq(most, 0.0, "%s: square on the way" % what)
			assert_gt(pivots + rotates, 0, "%s: turned by a move of its own" % what)


func test_down_he_recovers_toward_a_spot_on_his_feet_and_rises_under_one_on_him() -> void:
	for side: float in [1.0, -1.0]:
		_place(R.DOWN, Vector2.ZERO, 0.0)
		_motor.go_to(Vector2(side * 0.8, 0.0), 0.0)
		_motor.time_to_goal()
		assert_eq(_motor.route.first, DO.RECOVER)
		assert_eq(_motor.route.first_side, side, "toward it")
	_motor.go_to(Vector2(0.0, -0.3), 0.0)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.RISE)


# Down on his spot and asked to face elsewhere, he rotates on his knees rather
# than rising; a turn the trunk makes, he leaves the pads where they are.
func test_down_on_his_spot_he_rotates_to_a_new_facing() -> void:
	_place(R.DOWN, Vector2(0.0, -0.6), 0.0)
	_motor.go_to(Vector2(0.0, -0.6), 0.7, R.DOWN)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.ROTATE)
	assert_eq(_motor.route.first_side, 0.7, "to the facing")
	_motor.go_to(Vector2(0.0, -0.6), KeeperRoute.DOWN_FACED_RAD * 0.5, R.DOWN)
	assert_eq(_motor.time_to_goal(), 0.0, "there already")


# Down and asked down within one push's reach, he stays on his knees, turned
# off the slide's line or not; past its reach he gets up.
func test_down_within_a_push_he_stays_down() -> void:
	_place(R.DOWN, Vector2(-0.4, -0.5), 0.7)
	_motor.go_to(Vector2(0.4, -0.6), 0.0, R.DOWN)
	_motor.time_to_goal()
	assert_true(_motor.route.first == DO.SLIDE or _motor.route.first == DO.ROTATE,
			"slid or rotated, not %s" % DO.keys()[_motor.route.first])
	var far: float = _motor.slide.glide_reach(_motor.slide.push_speed) + 0.5
	_motor.go_to(Vector2(-0.4 + far, -0.5), 0.0, R.DOWN)
	_motor.time_to_goal()
	assert_true(_motor.route.first == DO.SLIDE or _motor.route.first == DO.ROTATE,
			"pushed toward one past a push, not %s" % DO.keys()[_motor.route.first])


# Down, a spot straight behind him further than his knees reach, where no slide
# goes without turning him off the shot: scooted toward all the way, on his
# knees throughout.
func test_down_he_never_stands_up_for_a_spot_down() -> void:
	_place(R.DOWN, Vector2(0.0, -1.3), 0.0)
	var behind := Vector2(0.0, -1.3 + KeeperRoute.KNEE_REACH_M * 2.0)
	_motor.go_to(behind, 0.0, R.DOWN)
	_motor.time_to_goal()
	assert_eq(_motor.route.first, DO.KNEE_SHUFFLE, "scooted toward, not %s" % DO.keys()[_motor.route.first])
	var ticks: int = 0
	while Vector2(_motor.x, _motor.z).distance_to(behind) > KeeperRoute.THERE_M and ticks < 400:
		_motor.step(DT)
		assert_eq(_motor.rest, R.DOWN, "on his knees at tick %d" % ticks)
		ticks += 1
	assert_almost_eq(_motor.z, behind.y, KeeperRoute.THERE_M, "there")


# Sealed in the RVH, a post or a spot down across the crease he pushes off the
# post for; one on the post's side of him he folds out of it for.
func test_in_the_rvh_he_pushes_off_the_post_across_the_crease() -> void:
	for side: float in [1.0, -1.0]:
		_place(R.POST, Vector2(side, 0.0), 0.0)
		_motor.seal(_iron(-side), -side)
		_motor.time_to_goal()
		assert_eq(_motor.route.first, DO.RVH_PUSH_OFF, "%+.0f: to the other post" % side)
		_motor.go_to(Vector2(-side * 0.4, -0.1), 0.0, R.DOWN)
		_motor.time_to_goal()
		assert_eq(_motor.route.first, DO.RVH_PUSH_OFF, "%+.0f: down across" % side)
		_motor.go_to(Vector2(side * 0.35, -0.8), 0.0, R.DOWN)
		_motor.time_to_goal()
		assert_eq(_motor.route.first, DO.RVH_FOLD_OUT, "%+.0f: down out in front" % side)


func test_square_on_the_overlap_he_drops_into_the_rvh() -> void:
	for side: float in [1.0, -1.0]:
		var overlap: Vector2 = _motor.post.overlap_spot(_iron(side), side)
		_place(R.FEET, overlap, 0.0)
		_motor.seal(_iron(side), side)
		_motor.time_to_goal()
		assert_eq(_motor.route.first, DO.RVH_DROP_IN)


# Turned on the overlap to a puck at a sharp angle, he drops into the RVH from
# there, the drop swinging him square onto the seal at his pivot's rate as the
# knee falls; not turned square and pushed back across first.
func test_turned_on_the_overlap_he_drops_straight_in() -> void:
	for side: float in [1.0, -1.0]:
		var turn: float = -side * 1.2
		_place(R.FEET, _motor.post.overlap_spot(_iron(side), side, turn), turn)
		_motor.seal(_iron(side), side)
		var planned: float = _motor.time_to_goal()
		var what: String = "%+.0f" % side
		assert_eq(_motor.route.first, DO.RVH_DROP_IN, "%s: dropped in from there" % what)
		assert_almost_eq(planned, _motor.post.drop_s + 1.2 / KeeperMotor.PIVOT_RATE_RAD_S, 1e-6,
				"%s: the drop and the swing" % what)
		var took: float = _run_checked("%s turned drop-in" % what)
		assert_almost_eq(took, planned, PLAN_TOLERANCE_S, "%s: as planned" % what)
		assert_eq(_motor.rest, R.POST, "%s: sealed" % what)


# Turned to a puck out wide, short of the overlap: he skates onto it still
# turned and drops in from there, rather than turning square to the goal line
# first, unbroken and as planned.
func test_turned_short_of_the_overlap_he_skates_onto_it_still_turned() -> void:
	for side: float in [1.0, -1.0]:
		var turn: float = -side * 0.6
		var overlap: Vector2 = _motor.post.overlap_spot(_iron(side), side, turn)
		var out: Vector2 = Vector2(-sin(turn), -cos(turn)) * 0.6
		_place(R.FEET, overlap + out, turn)
		_motor.seal(_iron(side), side)
		var planned: float = _motor.time_to_goal()
		var what: String = "%+.0f" % side
		assert_ne(_motor.route.first, DO.FACE, "%s: not turned square first" % what)
		var took: float = _run_checked("%s skated onto the overlap" % what)
		assert_almost_eq(took, planned, PLAN_TOLERANCE_S, "%s: as planned" % what)
		assert_eq(_motor.rest, R.POST, "%s: sealed" % what)


# The spot moved further along his line mid-push: he carries on to it, in the
# time one push there takes, not stopping first.
func test_a_spot_moved_along_his_push_is_taken_on_without_stopping() -> void:
	_motor.go_to(Vector2(1.5, 0.0), 0.0)
	var t: float = 0.0
	for i: int in 15:
		_motor.step(DT)
		t += DT
	_motor.go_to(Vector2(2.1, 0.0), 0.0)
	t += _run_checked("on along")
	var push: float = KeeperFootwork.push_time(2.1, _motor.footwork.t_push_speed, _motor.footwork.accel)
	assert_almost_eq(t, push + KeeperFootwork.SETTLE_S, 3.0 * DT, "one push's time")
	assert_almost_eq(_motor.x, 2.1, 1e-4)


func test_a_facing_moved_mid_pivot_is_turned_on_to() -> void:
	_motor.go_to(Vector2.ZERO, 0.8)
	for i: int in 10:
		_motor.step(DT)
	_motor.go_to(Vector2.ZERO, 0.3)
	_run_checked("turned on to")
	assert_eq(_motor.yaw, 0.3)
	assert_eq(_motor.refused, 0)


# The last order wins: a move asked for drops the goal; a goal drops the moves
# still waiting.
func test_the_last_order_wins() -> void:
	_place(R.FEET, Vector2(0.0, -1.0), 0.0)
	_motor.go_to(Vector2(1.0, -1.0), 0.0)
	_motor.push_to(Vector2(-0.5, -1.0))
	_run_checked("asked after the goal")
	assert_almost_eq(_motor.x, -0.5, 1e-4)
	_motor.push_to(Vector2(0.5, -1.0))
	_motor.c_cut_to(Vector2(0.5, -1.5))
	_motor.go_to(Vector2(-0.8, -1.0), 0.0)
	_run_checked("a goal after the asks")
	assert_almost_eq(Vector2(_motor.x, _motor.z), Vector2(-0.8, -1.0), Vector2.ONE * 1e-4)


# Down, a spot within his knees' reach he scoots to, whichever way it lies,
# where a push would take longer; one behind him he slides to in one move,
# turned as he loads, when that leaves him no further off the facing than a
# slide goes, and is not stood up or spun round first for it.
func test_down_he_scoots_to_a_near_spot_and_slides_turned_to_one_behind() -> void:
	for near: Vector2 in [Vector2(0.2, -1.0), Vector2(0.0, -0.75), Vector2(-0.15, -1.15)]:
		_place(R.DOWN, Vector2(0.0, -1.0), 0.0)
		_motor.go_to(near, 0.0, R.DOWN)
		var what: String = "to %s" % near
		var planned: float = _motor.time_to_goal()
		assert_eq(_motor.route.first, DO.KNEE_SHUFFLE, "%s: on his knees" % what)
		var scooted: float = near.distance_to(Vector2(0.0, -1.0)) - KeeperRoute.THERE_M
		assert_almost_eq(planned, scooted / KeeperSlide.KNEE_SHUFFLE_M_S, 2.0 * DT, "%s: at his knees' pace" % what)
		var took: float = _run_checked(what)
		assert_almost_eq(took, planned, PLAN_TOLERANCE_S, "%s: in the time planned" % what)
		assert_eq(_motor.rest, R.DOWN, "%s: down throughout" % what)
		assert_almost_eq(Vector2(_motor.x, _motor.z), near, Vector2.ONE * KeeperRoute.THERE_M, "%s: there" % what)
	var from := Vector2(-0.5, -1.1)
	var behind := Vector2(0.0, -0.4)
	var turned: float = KeeperSlide.facing((behind - from).normalized(), 1.0)
	assert_gt(absf(turned), KeeperSlide.MAX_OFF_LINE_RAD, "the spot further off his line than a load turns him")
	_place(R.DOWN, from, 0.0)
	_motor.go_to(behind, turned, R.DOWN)
	var planned_slide: float = _motor.time_to_goal()
	assert_eq(_motor.route.first, DO.SLIDE, "behind him, facing as the slide leaves him: one slide")
	var took_slide: float = _run_checked("behind him")
	assert_almost_eq(took_slide, planned_slide, PLAN_TOLERANCE_S, "behind him: in the time planned")
	assert_eq(_motor.refused, 0)
	assert_almost_eq(Vector2(_motor.x, _motor.z), behind, Vector2.ONE * KeeperRoute.THERE_M, "behind him: there")
	assert_almost_eq(_motor.yaw, turned, KeeperRoute.DOWN_FACED_RAD, "behind him: turned by the slide")
	_place(R.DOWN, from, 0.0)
	_motor.go_to(behind, 0.0, R.DOWN)
	_motor.time_to_goal()
	assert_ne(_motor.route.first, DO.SLIDE, "square to a shot in front, he does not slide away turned off it")
