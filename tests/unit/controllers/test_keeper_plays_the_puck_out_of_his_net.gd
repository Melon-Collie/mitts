extends GutTest

# The live keeper out of his net (KeeperController), the real puck's tick with
# his: a rim stopped dead behind it and left with nobody near, or sent on round
# the boards with an opponent after it, from either side, and home again; and a
# puck lying in the slot covered before an opponent racing for it.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const _SKATER: PackedScene = preload("res://Scenes/Skater.tscn")
const FAR := Vector2(0.0, -45.0)
const OURS: int = 0

var _goalie: Goalie = null
var _puck: Puck = null
var _keeper: KeeperController = null
var _opponent: Skater = null
var _pace: float = 0.0
var _covered: bool = false


func before_each() -> void:
	_goalie = (load("res://Scenes/Goalie.tscn") as PackedScene).instantiate() as Goalie
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	_opponent = _SKATER.instantiate() as Skater
	_keeper = KeeperController.new()
	for n: Node in [_goalie, _puck, _opponent, _keeper]:
		add_child_autofree(n)
	_opponent.set_physics_process(false)
	_puck.set_server_mode(true)
	_puck.set_goalie_provider(func() -> Array: return [_goalie])
	_keeper.setup(_goalie, _puck, GameRules.GOAL_LINE_Z, true)
	_keeper.team_id = OURS
	_keeper.set_skater_getter(func() -> Array: return [_opponent])
	_covered = false
	_keeper.puck_covered.connect(func(_team: int) -> void: _covered = true)
	_puck._physics_process(DT)


func _in_net(at: Vector3) -> Vector3:
	return _keeper._net.affine_inverse() * at


# Set on a puck held out by the blue line, then that puck at `at` going
# `going`, an opponent at `from` going for it at `pace`.
func _stage(at: Vector2, going: Vector2, from: Vector2, pace: float) -> void:
	_keeper.reset_to_crease()
	_opponent.global_position = _keeper._net * Vector3(from.x, 0.0, from.y)
	_opponent.velocity = Vector3.ZERO
	_pace = 0.0
	for _i: int in 90:
		_puck.global_position = _keeper._net * Vector3(12.0 * signf(at.x), GameRules.PUCK_COLLISION_HALF_HEIGHT, -24.0)
		_puck.set_puck_velocity(Vector3.ZERO)
		_tick(false)
	_puck.global_position = _keeper._net * Vector3(at.x, GameRules.PUCK_COLLISION_HALF_HEIGHT, at.y)
	_puck.set_puck_velocity(_keeper._net.basis * Vector3(going.x, 0.0, going.y))
	_pace = pace


func _tick(puck_too: bool = true) -> void:
	var to: Vector3 = _puck.global_position - _opponent.global_position
	to.y = 0.0
	_opponent.velocity = to.normalized() * _pace if to.length() > 1.5 else Vector3.ZERO
	_opponent.global_position += _opponent.velocity * DT
	_keeper._view.invalidate()
	_keeper._physics_process(DT)
	if puck_too:
		_goalie._part_velocity_frame = Engine.get_physics_frames() - 1
		_goalie.get_collision_part_velocities()
		_puck._physics_process(DT)
		_puck.drain_contact_events()


# Ticks until his trip is in `phase`, at most `seconds`; whether it was.
func _until(phase: int, seconds: float) -> bool:
	var t: float = 0.0
	while t < seconds:
		_tick()
		if _keeper.trip.phase == phase:
			return true
		t += DT
	return false


func test_a_rim_is_stopped_behind_his_net_and_left_there() -> void:
	for side: float in [1.0, -1.0]:
		_stage(Vector2(12.5 * side, -19.0), Vector2(side, 20.0), FAR, 0.0)
		assert_true(_until(KeeperTrip.Phase.STOPPED, 3.0), "side %d: stopped" % side)
		assert_eq(_puck.get_puck_velocity(), Vector3.ZERO, "dead on his blade")
		assert_gt(_in_net(_puck.global_position).z, GameRules.NET_DEPTH, "behind the net")
		assert_true(_until(KeeperTrip.Phase.NONE, 3.0), "home again")
		assert_lt(_keeper.motor.z, 0.0, "in front of his goal line")
		assert_almost_eq(_puck.get_puck_velocity().length(), 0.0, 0.2, "the puck left where he stopped it")
		for _i: int in 90:
			_tick()
		assert_eq(_keeper.trip.phase, KeeperTrip.Phase.NONE, "and not gone back for")


func test_with_an_opponent_after_it_he_sends_it_on() -> void:
	_stage(Vector2(12.5, -19.0), Vector2(1.0, 20.0), Vector2(11.0, -21.0), 9.0)
	assert_true(_until(KeeperTrip.Phase.STOPPED, 3.0), "stopped")
	assert_true(_until(KeeperTrip.Phase.BACK, 1.0), "played")
	assert_lt((_keeper._net.basis.inverse() * _puck.get_puck_velocity()).x, -10.0, "away from the opponent")


func test_a_teammates_rim_and_an_icing_are_not_his() -> void:
	_stage(Vector2(12.5, -19.0), Vector2(1.0, 20.0), FAR, 0.0)
	_keeper._ours_last = true
	assert_false(_until(KeeperTrip.Phase.OUT, 1.0), "a teammate's")
	_stage(Vector2(12.5, -19.0), Vector2(1.0, 20.0), FAR, 0.0)
	_keeper.icing_getter = func() -> bool: return true
	_keeper._played_from_m = GameRules.GOAL_LINE_Z + 3.0
	assert_false(_until(KeeperTrip.Phase.OUT, 1.0), "an icing")


func test_a_puck_in_the_slot_is_covered_before_the_opponent_racing_for_it() -> void:
	_stage(Vector2(-1.5, -5.0), Vector2.ZERO, Vector2(1.0, -22.0), 8.0)
	var t: float = 0.0
	while t < 3.0 and not _covered:
		_tick()
		t += DT
	assert_true(_covered, "his")
	assert_lt(_keeper.motor.z, -3.0, "out where it lay")


func test_sliding_across_for_a_one_timer_he_goes_after_nothing() -> void:
	_stage(Vector2(-1.5, -5.0), Vector2.ZERO, Vector2(1.0, -22.0), 8.0)
	for crossing: bool in [true, false]:
		_keeper.brain.crossing = crossing
		_keeper._read_receivers()
		_keeper._read_skating()
		_keeper._fetch_the_puck(_in_net(_puck.global_position))
		assert_eq(_keeper._fetching, not crossing, "in the slot, committed %s" % crossing)
	_stage(Vector2(12.5, -19.0), Vector2(1.0, 20.0), FAR, 0.0)
	_keeper.brain.crossing = true
	_keeper._read_skating()
	for _i: int in 45:
		_keeper._go_behind_the_net(_in_net(_puck.global_position))
	assert_false(_keeper.trip.active(), "behind the net")
