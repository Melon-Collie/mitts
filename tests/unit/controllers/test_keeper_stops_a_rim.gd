extends GutTest

# A rim of theirs he stops behind his net (KeeperController, KeeperRim): the
# live keeper and the real puck's tick stepped as the game steps them, a puck
# sent down the side boards to rim round behind him. With nobody chasing he
# goes out round his cage, stops it dead behind the net, leaves it there
# uncovered and comes home to his post; with a forechecker on it, or when the
# puck was last ours, he stays.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const SECONDS: float = 7.0
# Where it is sent from and how, net frame: down the side boards from well out.
const FROM := Vector2(GameRules.INNER_HALF_WIDTH - 0.2, -20.0)
const SENT := Vector2(0.0, 14.0)
const FAR_OFF := Vector2(0.0, -50.0)

var _goalie: Goalie = null
var _puck: Puck = null
var _keeper: KeeperController = null
var _opponent: Skater = null
var _covered: bool = false
var _touched: bool = false
# Whether he ever went out for it, and how far behind his goal line he got.
var _went: bool = false
var _deepest: float = 0.0


func before_each() -> void:
	_goalie = (load("res://Scenes/Goalie.tscn") as PackedScene).instantiate() as Goalie
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	_opponent = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	_keeper = KeeperController.new()
	add_child_autofree(_goalie)
	add_child_autofree(_puck)
	add_child_autofree(_opponent)
	add_child_autofree(_keeper)
	_puck.set_server_mode(true)
	_puck.set_goalie_provider(func() -> Array: return [_goalie])
	_keeper.setup(_goalie, _puck, GameRules.GOAL_LINE_Z, true)
	_keeper.set_skater_getter(func() -> Array: return [_opponent])
	_keeper.puck_covered.connect(func(_team: int) -> void: _covered = true)
	_puck.puck_touched_goalie.connect(func(_who: Goalie) -> void: _touched = true)
	_puck._physics_process(DT)
	_covered = false
	_touched = false
	_went = false
	_deepest = 0.0


func test_a_rim_with_nobody_chasing_is_stopped_left_and_he_comes_home() -> void:
	_rim(FAR_OFF, true)
	var lies: Vector3 = _keeper._net.affine_inverse() * _puck.global_position
	assert_true(_went, "he went out for it")
	assert_gt(_deepest, GameRules.NET_DEPTH, "round behind his cage")
	assert_lt(_puck.get_puck_velocity().length(), 0.05, "the puck dead")
	assert_gt(lies.z, GameRules.NET_DEPTH, "behind his net")
	assert_lt(absf(lies.x), RinkMarkings.TRAPEZOID_GOAL_LINE_HALF_M, "inside the trapezoid")
	assert_false(_covered, "left, not covered")
	assert_true(_touched, "his touch told (an icing is off)")
	assert_eq(_keeper._rim, KeeperController.Rim.HOME, "and he is home")
	assert_lt(_keeper.motor.z, 0.3, "on his goal line again")
	assert_lt(absf(_keeper.motor.x), GameRules.NET_HALF_WIDTH + 0.6, "at his post")


func test_with_a_forechecker_on_it_he_stays() -> void:
	_rim(Vector2(8.0, -3.0), true)
	assert_false(_went, "he stayed")
	assert_lt(_deepest, 0.5, "in front of his goal line")


func test_a_puck_last_ours_is_not_his_to_stop() -> void:
	_rim(FAR_OFF, false)
	assert_false(_went, "he stayed")


# A rim played out with the opponent standing at `man` (net frame), the puck
# last carried by one of theirs or (`theirs` false) one of ours.
func _rim(man: Vector2, theirs: bool) -> void:
	_keeper.reset_to_crease()
	_opponent.global_position = _keeper._net * Vector3(man.x, 0.0, man.y)
	var lying: Vector3 = _keeper._net * Vector3(FROM.x, GameRules.PUCK_COLLISION_HALF_HEIGHT, FROM.y)
	for _i: int in 60:
		_puck.global_position = lying
		_puck.set_puck_velocity(Vector3.ZERO)
		_step()
	_keeper._their_puck = theirs
	_touched = false
	_puck.global_position = lying
	_puck.set_puck_velocity(_keeper._net.basis * Vector3(SENT.x, 0.0, SENT.y))
	var t: float = 0.0
	while t < SECONDS and not _covered:
		_step()
		_went = _went or _keeper._rim == KeeperController.Rim.OUT
		_deepest = maxf(_deepest, _keeper.motor.z)
		t += DT


func _step() -> void:
	_keeper._view.invalidate()
	_keeper._physics_process(DT)
	_goalie._part_velocity_frame = Engine.get_physics_frames() - 1
	_goalie.get_collision_part_velocities()
	_puck._physics_process(DT)
	_puck.drain_contact_events()
