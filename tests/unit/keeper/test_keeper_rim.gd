extends GutTest

# Stopping a rim behind his net (KeeperRim): a puck on the ice that runs round
# behind the cage and on out the other side, gone for when he is set on its
# line first, no stick of theirs cuts it off upstream and he is home before
# it can be a shot; left to a teammate who has it first.

const READ_S: float = 0.13
const REST: float = AITrajectory.PUCK_REST_HEIGHT_M
const TOP: float = GameRules.DEFAULT_SKATER_MAX_SPEED_M_S
const STICK: float = GameRules.DEFAULT_STICK_LENGTH_M

var _motor := KeeperMotor.new()
var _rim := KeeperRim.new()
var _stick_m_s: float = GoalieSkillProfile.hard().blocker_react_max_speed_mps
# A rim down the side boards from well out, slow enough to be set for.
var _puck := Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -20.0)
var _slow := Vector2(0.0, 14.0)


func before_each() -> void:
	_motor = KeeperMotor.new()
	_motor.z = -CreaseRules.ARC_RADIUS
	_rim = KeeperRim.new()
	_puck = Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -20.0)
	_slow = Vector2(0.0, 14.0)


func _plan(opponents: PackedVector2Array = PackedVector2Array(), mates: PackedVector2Array = PackedVector2Array(),
		read_s: float = READ_S, going: bool = false) -> bool:
	return _rim.plan(_puck, REST, _slow, 0.0, _motor, opponents, mates, read_s, _stick_m_s, going)


# A man of theirs who gets a stick on `at` in `s` seconds, out toward centre ice.
func _man(at: Vector2, s: float) -> Vector2:
	return at + Vector2(0.0, -1.0) * (STICK + s * TOP)


func test_a_rim_with_nobody_near_is_his() -> void:
	assert_true(_plan(), "alone: he goes")
	assert_eq(_rim.why, KeeperRim.Why.GOES)
	assert_almost_eq(absf(_rim.blade.x), KeeperRim.MEET_X_M, 0.6, "his blade clear of the cage's corner")
	assert_gt(_rim.blade.y, GameRules.NET_DEPTH, "behind the cage's back")
	assert_gt(_rim.spot.y, GameRules.NET_DEPTH, "and so is he")
	assert_lt(_rim.spot.y, GameRules.INNER_HALF_LENGTH - GameRules.GOAL_LINE_Z - KeeperRim.BODY_M + 1e-4,
			"off the boards by his body")
	assert_almost_eq(_rim.spot.distance_to(_rim.blade), KeeperRim.BLADE_AHEAD_M, 0.6, "the blade held out ahead")
	assert_almost_eq(KeeperPositioning.facing(_rim.spot, _rim.blade), _rim.facing, 1e-5, "turned to it")
	assert_gt(_rim.puck_s, 0.0)


func test_the_mirrored_rim_is_the_mirrored_plan() -> void:
	assert_true(_plan())
	var side: float = _rim.side
	var spot: Vector2 = _rim.spot
	var puck_s: float = _rim.puck_s
	_puck.x = -_puck.x
	assert_true(_plan(), "from the other side")
	assert_eq(_rim.side, -side)
	assert_almost_eq(_rim.spot.x, -spot.x, 1e-4)
	assert_almost_eq(_rim.spot.y, spot.y, 1e-4)
	assert_almost_eq(_rim.puck_s, puck_s, 1e-5)


func test_a_puck_that_does_not_rim_through_is_not_his() -> void:
	_slow = Vector2(0.0, 1.5)
	assert_false(_plan(), "too slow to walk")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)
	_slow = Vector2(0.0, 9.0)
	assert_false(_plan(), "dies before it is through")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)
	_puck = Vector2(0.0, -15.0)
	_slow = Vector2(0.0, 14.0)
	assert_false(_plan(), "at his net, not round it")
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM)


func test_a_puck_in_the_air_behind_the_net_is_not_his() -> void:
	var from := Vector2(5.0, 3.0)
	var along := Vector2(-15.0, 0.0)
	_rim.plan(from, REST, along, 0.0, _motor, PackedVector2Array(), PackedVector2Array(), READ_S, _stick_m_s, false)
	assert_ne(_rim.why, KeeperRim.Why.NO_RIM, "on the ice it is a rim")
	_rim.plan(from, 1.0, along, 3.0, _motor, PackedVector2Array(), PackedVector2Array(), READ_S, _stick_m_s, false)
	assert_eq(_rim.why, KeeperRim.Why.NO_RIM, "in the air it is not")


func test_he_has_to_be_set_first_with_his_read_to_spare() -> void:
	assert_true(_plan())
	var spare: float = _rim.set_margin_s
	assert_gt(spare, READ_S)
	assert_false(_plan(PackedVector2Array(), PackedVector2Array(), spare + 0.02), "not by his read: he stays")
	assert_eq(_rim.why, KeeperRim.Why.NOT_SET)
	assert_true(_plan(PackedVector2Array(), PackedVector2Array(), spare + 0.02, true), "once going, on")


func test_a_stick_of_theirs_upstream_cuts_it_off() -> void:
	assert_true(_plan())
	var corner := Vector2(GameRules.INNER_HALF_WIDTH - 0.5, -4.0)
	assert_false(_plan(PackedVector2Array([corner])), "a man standing on its way")
	assert_eq(_rim.why, KeeperRim.Why.CUT_OFF)
	assert_lt(_rim.cut_margin_s, 0.0)


func test_he_has_to_be_home_before_it_can_be_a_shot() -> void:
	assert_true(_plan())
	var blade: Vector2 = _rim.blade
	var late := PackedVector2Array([_man(blade, _rim.puck_s + 0.2)])
	assert_false(_plan(late), "a man on it just after him: he stays")
	assert_eq(_rim.why, KeeperRim.Why.NOT_HOME)
	assert_gt(_rim.cut_margin_s, 0.0, "who could not have cut it off")
	var far := PackedVector2Array([_man(blade, _rim.puck_s + 5.0)])
	assert_true(_plan(far), "a man seconds off: he goes")


func test_a_teammate_first_to_it_has_it() -> void:
	assert_true(_plan())
	var mate := PackedVector2Array([_rim.blade + Vector2(0.0, -1.0)])
	assert_false(_plan(PackedVector2Array(), mate))
	assert_eq(_rim.why, KeeperRim.Why.OURS)
