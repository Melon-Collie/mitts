extends GutTest

# Going out behind his net to play the puck (KeeperTrip): only inside the
# trapezoid, only with time to be set and to be home again, never for a puck a
# teammate is on first or that is not his to touch, round the cage and never
# through it, and what he does with a puck he has stopped.

const DT: float = 3.0 * preload("res://Scripts/game/constants.gd").TICK_DURATION
const READ_S: float = 0.13
const FAR := Vector2(0.0, -40.0)
# A rim off the wing: past the corner, along the boards at him.
const RIM_AT := Vector3(12.5, 0.0127, -16.0)
const RIM_GOING := Vector3(0.5, 0.0, 20.0)

var _motor: KeeperMotor = null
var _trip: KeeperTrip = null
var _theirs := KeeperTrip.Bodies.new()
var _ours := KeeperTrip.Bodies.new()


func before_each() -> void:
	_motor = KeeperMotor.new()
	_motor.z = -0.9
	_trip = KeeperTrip.new()
	_theirs.clear()
	_ours.clear()
	_put(_theirs, FAR)


static func _put(who: KeeperTrip.Bodies, at: Vector2, going := Vector2.ZERO) -> void:
	who.at.append(at)
	who.going.append(going)


func _look(puck: Vector3, velocity: Vector3, loose: bool = true, his: bool = true) -> int:
	_trip.decide(DT, puck, velocity, loose, his, _motor, _theirs, _ours, READ_S)
	return _trip.phase


func test_a_rim_with_time_is_his_and_he_meets_it_in_the_trapezoid() -> void:
	assert_eq(_look(RIM_AT, RIM_GOING), KeeperTrip.Phase.OUT)
	assert_true(KeeperTrip._playable(_trip.meet), "where he may play it: %s" % _trip.meet)
	assert_gt(_trip.meet.y, GameRules.NET_DEPTH, "behind the cage")


func test_one_that_is_not_his_he_leaves() -> void:
	assert_eq(_look(RIM_AT, RIM_GOING, true, false), KeeperTrip.Phase.NONE, "a teammate's, or an icing")
	assert_eq(_look(RIM_AT, RIM_GOING, false), KeeperTrip.Phase.NONE, "carried")


func test_one_too_quick_for_him_he_leaves() -> void:
	assert_eq(_look(Vector3(12.0, 0.0127, -3.0), Vector3(0.5, 0.0, 28.0)), KeeperTrip.Phase.NONE)


func test_a_forechecker_or_a_teammate_on_it_first_keeps_him_home() -> void:
	_put(_theirs, Vector2(4.0, 1.5))
	assert_eq(_look(RIM_AT, RIM_GOING), KeeperTrip.Phase.NONE, "theirs")
	before_each()
	_put(_ours, Vector2(4.0, 1.5))
	assert_eq(_look(RIM_AT, RIM_GOING), KeeperTrip.Phase.NONE, "his own")


func test_a_puck_lying_in_the_corner_is_never_his() -> void:
	_put(_theirs, Vector2(9.0, -14.0))
	assert_eq(_look(Vector3(9.0, 0.0127, 1.5), Vector3.ZERO), KeeperTrip.Phase.NONE)


func test_a_puck_lying_behind_the_net_is_his_only_with_one_of_theirs_coming() -> void:
	var puck := Vector3(1.0, 0.0127, 2.6)
	assert_eq(_look(puck, Vector3.ZERO), KeeperTrip.Phase.NONE, "nobody near")
	before_each()
	_put(_theirs, Vector2(4.0, -17.0))
	assert_eq(_look(puck, Vector3.ZERO), KeeperTrip.Phase.OUT, "one coming")


func test_somebody_picking_it_up_sends_him_home() -> void:
	_look(RIM_AT, RIM_GOING)
	_motor.x = 1.6
	_motor.z = 1.5
	assert_eq(_look(RIM_AT, RIM_GOING, false), KeeperTrip.Phase.BACK)
	_motor.x = 0.5
	_motor.z = -0.4
	assert_eq(_look(RIM_AT, RIM_GOING, false), KeeperTrip.Phase.NONE, "in front of his net again")


# What he does with a puck stopped at `at`, once he has handled it.
func _played(at: Vector2) -> Vector2:
	_trip.phase = KeeperTrip.Phase.OUT
	_motor.x = 1.7
	_motor.z = 2.4
	_trip.stopped()
	for _i: int in 60:
		_look(Vector3(at.x, 0.0127, at.y), Vector3.ZERO)
		if _trip.phase != KeeperTrip.Phase.STOPPED:
			break
	assert_eq(_trip.phase, KeeperTrip.Phase.BACK, "then home")
	return _trip.send


func test_a_stopped_puck_is_left_for_a_teammate_and_sent_away_from_an_opponent() -> void:
	var at := Vector2(2.3, 3.1)
	assert_eq(_played(at), Vector2.ZERO, "nobody near: left")
	before_each()
	_put(_theirs, Vector2(9.0, -3.0))
	assert_eq(_played(at), Vector2(-1.0, 0.0), "away from him")
	before_each()
	_put(_theirs, Vector2(9.0, -3.0))
	_put(_ours, Vector2(-2.0, 0.0))
	assert_eq(_played(at), Vector2.ZERO, "a teammate there first: left")


func test_every_way_round_keeps_clear_of_the_cage() -> void:
	var pts := PackedVector2Array()
	var cage := Rect2(-GameRules.NET_BACK_HALF_WIDTH, 0.0, 2.0 * GameRules.NET_BACK_HALF_WIDTH, GameRules.NET_DEPTH)
	for from: Vector2 in [Vector2(0.0, -0.8), Vector2(-0.9, -0.3), Vector2(0.9, -0.3), Vector2(0.4, -1.6)]:
		for x: float in [-3.0, -1.6, -0.5, 0.0, 0.5, 1.6, 3.0]:
			for to: Vector2 in [Vector2(x, 2.45), Vector2(x, 1.7)]:
				for way: Array in [[from, to], [to, from]]:
					var length: float = KeeperTrip._length(way[0], way[1], pts)
					assert_gte(length, from.distance_to(to) - 1e-4)
					for i: int in range(1, pts.size()):
						for s: int in 21:
							var at: Vector2 = pts[i - 1].lerp(pts[i], s / 20.0)
							if cage.grow(0.3).has_point(at) and not (at.y < 0.0):
								fail_test("%s to %s goes by %s" % [way[0], way[1], at])
								return
