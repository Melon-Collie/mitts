extends GutTest

# Skating to a spot that moves (KeeperGlide through KeeperMotor.go_to): a spot
# moving across him is caught and then skated with, never stopped for, his
# legs gliding once matched rather than stroking; a still one he strokes for,
# glides on and stops on, no further, in the glide's own time; and one that
# turns back on him is followed every tick unbroken, his gear out of the ice.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# Where a move in any direction starts: out in the crease, clear of the posts.
const OUT_Z: float = -1.5
const PAD_GIVE_M: float = 0.025
const HARD_GIVE_M: float = 0.005
const MAX_BONE_STEP_M: float = 12.0 * DT  # nothing on him moves 12 m/s

var _motor: KeeperMotor = null
var _pose := KeeperPose.new()
var _skel := KeeperSkeleton.new()
var _was: Array[Vector3] = []
var _worst_step: float = 0.0
var _worst_sink: float = 0.0


func before_each() -> void:
	_motor = KeeperMotor.new()
	_motor.z = -1.0
	_was = []
	_worst_step = 0.0
	_worst_sink = 0.0


func _lowest(part: int) -> float:
	var t: Transform3D = KeeperGear.box(_skel, part)
	var h: Vector3 = KeeperGear.half_extents(part)
	return t.origin.y - absf(t.basis.x.y) * h.x - absf(t.basis.y.y) * h.y - absf(t.basis.z.y) * h.z


# One tick toward `spot` moving at `v`, given where it is as the tick starts,
# the body checked.
func _tick(spot: Vector2, v: Vector2) -> void:
	_motor.go_to(spot, 0.0, KeeperRoute.Rest.FEET, v)
	_motor.step(DT)
	_motor.pose(_pose)
	_skel.pose(_pose)
	var at := Basis(Vector3.UP, _motor.yaw)
	for b: int in KeeperSkeleton.BONE_COUNT:
		var p: Vector3 = at * _skel.xf[b].origin + Vector3(_motor.x, 0.0, _motor.z)
		if _was.size() > b:
			_worst_step = maxf(_worst_step, p.distance_to(_was[b]))
			_was[b] = p
		else:
			_was.append(p)
	for part: int in KeeperGear.PART_COUNT:
		var soft: bool = KeeperGear.save_part(part) == GoalieSaveRules.SavePart.PAD
		_worst_sink = maxf(_worst_sink, -_lowest(part) - (PAD_GIVE_M if soft else HARD_GIVE_M))


func _checked(what: String) -> void:
	assert_lt(_worst_step, MAX_BONE_STEP_M, "%s: unbroken" % what)
	assert_lte(_worst_sink, 0.0, "%s: out of the ice" % what)


func test_a_moving_spot_is_caught_and_skated_with() -> void:
	var v := Vector2(1.8, 0.0)
	var spot := Vector2(-0.6, -1.0)
	var off: float = 0.0
	var stopped: int = 0
	var stroking_matched: int = 0
	for i: int in int(0.9 / DT):
		_tick(spot, v)
		spot += v * DT
		if i * DT > 0.4:
			off = maxf(off, Vector2(_motor.x, _motor.z).distance_to(spot))
			if _motor.glide.velocity.length() < 0.5:
				stopped += 1
			if _motor.glide._drive > 0.5:
				stroking_matched += 1
	# Within a tick of its travel, and 5 mm.
	assert_lt(off, v.length() * DT + 0.005, "caught and held on it")
	assert_eq(stopped, 0, "never stopped for it")
	assert_eq(stroking_matched, 0, "gliding, matched, not stroking")
	_checked("a moving spot")


func test_a_still_spot_is_glided_to_and_stopped_on_in_time() -> void:
	var spot := Vector2(0.7, -1.0)
	var past: float = 0.0
	var t: float = 0.0
	var gliding: float = 0.0
	while not _motor.is_idle() or t == 0.0:
		var was: Vector2 = _motor.glide.velocity
		_tick(spot, Vector2.ZERO)
		t += DT
		past = maxf(past, _motor.x - spot.x)
		if was.length() > 0.5 and _motor.glide.velocity.is_equal_approx(was):
			gliding += DT
		if t > 2.0:
			break
	assert_gt(gliding, 0.1, "the stroke glided on before the stop")
	assert_almost_eq(Vector2(_motor.x, _motor.z), spot, Vector2.ONE * 1e-4, "on it")
	assert_lt(past, 1e-4, "no further")
	var skated: float = KeeperFootwork.push_time(0.7, _motor.footwork.t_push_speed, _motor.footwork.accel)
	assert_almost_eq(t, skated, 3.0 * DT, "in the glide's time")
	_checked("a still spot")


# Whichever way the spot lies and however far, the stroke takes him up to the
# speed it is for and he glides on at it: one that followed the closing gap
# back down would bring him in late.
func test_a_stroke_glides_on_at_the_speed_it_reached() -> void:
	for degrees: float in [0.0, 25.0, 45.0, 70.0, 90.0, -45.0, 135.0, 180.0]:
		for d: float in [0.15, 0.3, 0.5, 0.65, 0.8, 0.95]:
			_motor = KeeperMotor.new()
			_motor.z = OUT_Z
			var spot: Vector2 = Vector2(0.0, OUT_Z) + Vector2.RIGHT.rotated(deg_to_rad(degrees)) * d
			_motor.go_to(spot, 0.0)
			var planned: float = _motor.time_to_goal()
			var what: String = "%.2f m at %.0f deg" % [d, degrees]
			var t: float = 0.0
			var top: float = 0.0
			var slowed_at: float = -1.0
			while not _motor.is_idle() and t < 3.0:
				_motor.step(DT)
				t += DT
				var speed: float = _motor.glide.velocity.length()
				# The stroke's last tick may carry him a tick's push past what the
				# gap, a tick shorter by then, is for.
				if slowed_at < 0.0 and speed < top - _motor.glide.accel * DT:
					slowed_at = Vector2(_motor.x, _motor.z).distance_to(spot)
				top = maxf(top, speed)
			# From `top`, the edge stop starts a tick's travel before the spot it
			# stops on.
			var stop_m: float = top * top / (2.0 * _motor.glide.accel * GameRules.GOALIE_EDGE_STOP_DECEL_RATIO)
			assert_lt(slowed_at, stop_m + 2.0 * top * DT, "%s: no slower until the stop" % what)
			assert_almost_eq(t, planned, 1.5 * DT, "%s: in the time planned" % what)


func test_a_spot_that_turns_back_on_him_is_followed_unbroken() -> void:
	var spot := Vector2(0.0, -1.0)
	var v := Vector2(2.4, 0.4)
	for i: int in int(1.6 / DT):
		if i == int(0.45 / DT):
			v = Vector2(-2.6, -0.3)
		if i == int(0.9 / DT):
			v = Vector2(0.5, 1.2)
		_tick(spot, v)
		spot += v * DT
	assert_lt(Vector2(_motor.x, _motor.z).distance_to(spot), 0.3, "with it")
	_checked("turning back")


# In depth his strokes are C-cuts: skating in or out he goes no faster than
# they take him, even after a spot that goes faster, and a still spot in depth
# is reached in the glide's time at that speed.
func test_in_depth_he_skates_no_faster_than_his_c_cuts() -> void:
	var cap: float = _motor.footwork.c_cut_speed
	var spot := Vector2(0.0, -1.8)
	var v := Vector2(0.0, 4.0)
	var fastest: float = 0.0
	for i: int in int(0.3 / DT):
		_tick(spot, v)
		spot += v * DT
		fastest = maxf(fastest, absf(_motor.glide.velocity.y))
	assert_lte(fastest, cap + 1e-4, "backing in after a spot at 4 m/s")
	before_each()
	spot = Vector2(0.0, -1.9)
	var t: float = 0.0
	fastest = 0.0
	while not _motor.is_idle() or t == 0.0:
		_tick(spot, Vector2.ZERO)
		t += DT
		fastest = maxf(fastest, absf(_motor.glide.velocity.y))
		if t > 2.0:
			break
	assert_lte(fastest, cap + 1e-4, "out to a still spot")
	assert_almost_eq(Vector2(_motor.x, _motor.z), spot, Vector2.ONE * 1e-4, "on it")
	assert_almost_eq(t, KeeperFootwork.push_time(0.9, cap, _motor.footwork.accel), 3.0 * DT,
			"in the glide's time at the C-cuts' speed")
	_checked("in depth")


# Out of his net to play the puck he strides forward at his stride's speed, no
# faster than the T-push across, and stops on his spot.
func test_striding_he_skates_the_way_he_faces_and_stops_there() -> void:
	var to := Vector2(0.0, -8.0)
	var top: float = 0.0
	var t: float = 0.0
	while t < 3.0:
		_motor.go_to(to, 0.0, KeeperRoute.Rest.FEET, Vector2.ZERO, true, true)
		_motor.step(DT)
		top = maxf(top, _motor.moving().length())
		assert_gt(_motor.z, to.y - 0.05, "never by it")
		t += DT
		if _motor.moving().length() < 0.05 and Vector2(_motor.x, _motor.z).distance_to(to) < 0.05:
			break
	assert_almost_eq(top, KeeperGlide.STRIDE_M_S, 0.1, "his stride's top speed")
	assert_almost_eq(t, KeeperTrip.stride_s(7.0, _motor), 0.25, "in the time his trip is priced at")
