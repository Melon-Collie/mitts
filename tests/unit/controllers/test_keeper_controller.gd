extends GutTest

# The rebuilt keeper in a match (KeeperController on the Goalie node): the old
# body hidden and its colliders off, his gear's save boxes live where his gear
# is; on either net he goes where the brain puts him, square to the puck; a shot
# at his pad meets a pad box through the puck's own contact test; a shot is
# saved, the puck meeting what he puts in its way; a catch is held in his
# glove and covered, then set down and swept out; and a puck at his feet is
# covered once it is down on the ice, unless it is poked away before his glove
# is on it.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# How far a save box on a client may lie from the host's: the root's centimetre
# on the wire, and the pose's millimetres carried out along a limb.
const WIRE_TOLERANCE_M: float = 0.015
const GOALIE_SCENE: PackedScene = preload("res://Scenes/Goalie.tscn")

var _goalie: Goalie = null
var _puck: Puck = null
var _keeper: KeeperController = null


# A brain that asks nothing of the motor, so a move given to it by hand plays out.
class QuietBrain extends KeeperPositioning:
	func decide(_puck_at: Vector2, _motion: Vector2, _motor: KeeperMotor) -> void:
		pass


func _quiet() -> void:
	_keeper.brain = QuietBrain.new()
	_keeper.brain.play = _keeper.play


func _spawn(goal_line_z: float) -> void:
	_goalie = GOALIE_SCENE.instantiate() as Goalie
	_puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	_keeper = KeeperController.new()
	add_child_autofree(_goalie)
	add_child_autofree(_puck)
	add_child_autofree(_keeper)
	_puck.global_position = Vector3(0.0, _puck.ice_height, goal_line_z * 0.7)
	_keeper.setup(_goalie, _puck, goal_line_z, true)


func _run(seconds: float) -> void:
	for i: int in int(seconds / DT):
		_keeper._physics_process(DT)


func _live_boxes() -> Array[CollisionShape3D]:
	var out: Array[CollisionShape3D] = []
	for cs: CollisionShape3D in _goalie.get_collision_parts():
		if not cs.disabled:
			out.append(cs)
	return out


func test_his_gear_is_the_save_geometry() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_run(0.5)
	var live: Array[CollisionShape3D] = _live_boxes()
	assert_eq(live.size(), KeeperGear.PART_COUNT, "one live box per piece of his gear")
	var skel: KeeperSkeleton = _keeper._keeper.skeleton
	for part: int in KeeperGear.PART_COUNT:
		var want: Transform3D = _goalie.global_transform * KeeperGear.box(skel, part)
		var found: bool = false
		for box: CollisionShape3D in live:
			if box.global_transform.origin.distance_to(want.origin) < 1e-4 \
					and (box.shape as BoxShape3D).size.is_equal_approx(KeeperGear.half_extents(part) * 2.0):
				found = true
		assert_true(found, "%s's box where his gear is" % KeeperGear.Part.keys()[part])


func test_on_either_net_he_stands_on_the_angle_line_square_to_the_puck() -> void:
	for goal_line_z: float in [GameRules.GOAL_LINE_Z, -GameRules.GOAL_LINE_Z]:
		_spawn(goal_line_z)
		var out: float = -signf(goal_line_z)
		_puck.global_position = Vector3(3.0, _puck.ice_height, goal_line_z + out * 8.0)
		_run(2.0)
		var net := Vector3(0.0, 0.0, goal_line_z)
		var at: Vector3 = _goalie.global_position
		var to_puck: Vector3 = (_puck.global_position - net) * Vector3(1.0, 0.0, 1.0)
		var off_line: float = absf((at - net).cross(to_puck.normalized()).y)
		assert_lt(off_line, KeeperRoute.THERE_M + 0.01, "%.2f: on the angle line" % goal_line_z)
		assert_almost_eq((at - net).length(), KeeperPositioning.crease_edge(Vector2(3.0, 8.0).normalized()),
				KeeperRoute.THERE_M + 0.01, "%.2f: at the top of the crease" % goal_line_z)
		var forward: Vector3 = -_goalie.global_transform.basis.z
		var look: Vector3 = ((_puck.global_position - at) * Vector3(1.0, 0.0, 1.0)).normalized()
		assert_gt(forward.dot(look), cos(deg_to_rad(3.0)), "%.2f: square to the puck" % goal_line_z)


func test_a_shot_at_his_pad_meets_a_pad_box() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 8.0)
	_run(1.5)
	# The glove-side pad's outer half, over the blade laid along the ice in
	# front of it and wide of the paddle rising to his blocker hand.
	var pad: Transform3D = _goalie.global_transform * KeeperGear.box(_keeper._keeper.skeleton, KeeperGear.Part.PAD_G)
	var aim: Vector3 = pad.origin + pad.basis.x.normalized() * -signf(pad.basis.x.x) * 0.08
	aim.y = 0.35
	var from: Vector3 = aim + Vector3(0.0, 0.0, -2.0)
	var to: Vector3 = aim + Vector3(0.0, 0.0, 0.5)
	var contact := GoalieContactDetector.Contact.new()
	var hit: bool = GoalieContactDetector.nearest([_goalie], from, to, GameRules.PUCK_COLLISION_RADIUS,
			SweptDiscOBB.Result.new(), contact)
	assert_true(hit, "the shot meets him")
	assert_eq(_puck._classify_save_part(contact.part as Node3D), GoalieSaveRules.SavePart.PAD, "on a pad")


func test_a_catch_is_held_in_his_glove_and_covered_then_played_out() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_run(0.5)
	watch_signals(_keeper)
	_catch()
	_keeper._physics_process(DT)
	assert_signal_emitted(_keeper, "puck_covered")
	assert_true(_puck.motion_pinned and _puck.pickup_locked, "held")
	_run(0.1)
	assert_almost_eq(_puck.global_position, _pocket(), Vector3.ONE * 1e-4, "in his glove's pocket")
	assert_eq(_keeper.stance(), GoalieStateMachine.State.CATCHING as int, "on his feet, the wire told he has it")
	assert_true(_keeper._keeper.holds_in_glove, "his trapper shut on it")
	_run(KeeperController.CATCH_HOLD_S + 0.1)
	assert_false(_puck.motion_pinned or _puck.pickup_locked, "set down")
	assert_almost_eq(_puck.global_position.y, _puck.ice_height, 1e-4, "on the ice")
	assert_almost_eq(_puck.get_puck_velocity().length(), KeeperCover.PLAY_OUT_M_S, 1e-3,
			"swept out of his reach")
	_run(DT)
	assert_false(_keeper._keeper.holds_in_glove, "his trapper open again")


# The puck met by the face of his glove, `off` its middle, and caught.
func _catch(off: Vector2 = Vector2.ZERO) -> void:
	var face: float = -KeeperGear.half_extents(KeeperGear.Part.GLOVE).z - GameRules.PUCK_COLLISION_RADIUS
	_puck.global_position = _goalie.global_transform * (KeeperGear.box(_keeper._keeper.skeleton,
			KeeperGear.Part.GLOVE) * Vector3(off.x, off.y, face))
	_puck.puck_caught_by_goalie.emit(_goalie)


# The middle of a puck in his glove's pocket, in the rink.
func _pocket() -> Vector3:
	return _goalie.global_transform * (KeeperGear.box(_keeper._keeper.skeleton, KeeperGear.Part.GLOVE)
			* KeeperGear.GLOVE_POCKET)


# One met off the middle of the glove goes into the pocket along the leather
# rather than appearing in it, there while the glove is still shutting.
func test_a_puck_off_the_middle_of_his_glove_slides_into_the_pocket() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_run(0.5)
	var h: Vector3 = KeeperGear.half_extents(KeeperGear.Part.GLOVE)
	_catch(Vector2(h.x, h.y))
	for i: int in ceili(Keeper.SHUT_S / DT):
		var was: Vector3 = _puck.global_position
		_keeper._physics_process(DT)
		assert_lte(_puck.global_position.distance_to(was), KeeperController.INTO_POCKET_M_S * DT + 1e-4, "tick %d" % i)
	assert_almost_eq(_puck.global_position, _pocket(), Vector3.ONE * 1e-3, "in the pocket")


# A client and a replay shut his trapper from the stance the host sends.
func test_a_client_shuts_his_trapper_on_a_catch() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_run(0.5)
	var client_goalie := GOALIE_SCENE.instantiate() as Goalie
	var client := KeeperController.new()
	add_child_autofree(client_goalie)
	add_child_autofree(client)
	client.setup(client_goalie, _puck, GameRules.GOAL_LINE_Z, false)
	var s := GoalieNetworkState.new()
	for caught: bool in [false, true]:
		if caught:
			_catch()
		_run(DT)
		_keeper.fill_state(s)
		client.apply_replay_state(WorldStateCodec._decode_goalie_quantized(
				WorldStateCodec._encode_goalie_quantized(s)), DT)
		assert_eq(client._keeper.holds_in_glove, caught, "caught: %s" % caught)


# On a client, and in a replay, he is the host's: his state through the wire
# and posed from it puts every save box where the host's is, tick by tick as
# he moves.
func test_a_client_poses_him_as_the_host_has_him() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	var client_goalie := GOALIE_SCENE.instantiate() as Goalie
	var client := KeeperController.new()
	add_child_autofree(client_goalie)
	add_child_autofree(client)
	client.setup(client_goalie, _puck, GameRules.GOAL_LINE_Z, false)
	var s := GoalieNetworkState.new()
	var worst: float = 0.0
	var spots: Array[Vector3] = [Vector3(3.0, 0.0, -7.0), Vector3(-2.5, 0.0, -4.0), Vector3(4.5, 0.0, -1.2)]
	for spot: Vector3 in spots:
		_puck.global_position = Vector3(spot.x, _puck.ice_height, GameRules.GOAL_LINE_Z + spot.z)
		for i: int in 60:
			_keeper._physics_process(DT)
			_keeper.fill_state(s)
			var sent: GoalieNetworkState = WorldStateCodec._decode_goalie_quantized(
					WorldStateCodec._encode_goalie_quantized(s))
			client.apply_replay_state(sent, DT)
			var host_boxes: Array[CollisionShape3D] = _live_boxes()
			var client_boxes: Array[CollisionShape3D] = []
			for cs: CollisionShape3D in client_goalie.get_collision_parts():
				if not cs.disabled:
					client_boxes.append(cs)
			assert_eq(client_boxes.size(), host_boxes.size())
			for b: int in host_boxes.size():
				var off: float = host_boxes[b].global_position.distance_to(client_boxes[b].global_position)
				if off >= WIRE_TOLERANCE_M:
					assert_lt(off, WIRE_TOLERANCE_M, "tick %d box %d" % [i, b])
				worst = maxf(worst, off)
	gut.p("worst save box off on the client: %.4f m" % worst)


# Settled facing a puck out front, then the puck at his feet, `ahead` in front
# of him and `across` toward his blocker side.
func _puck_at_his_feet(ahead: float, across: float) -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 8.0)
	_run(1.0)
	var basis: Basis = _goalie.global_transform.basis
	var at: Vector3 = _goalie.global_position - basis.z * ahead + basis.x * across
	_puck.global_position = Vector3(at.x, _puck.ice_height, at.z)


func test_a_puck_at_his_feet_is_covered() -> void:
	_puck_at_his_feet(0.6, -0.2)
	var lay: Vector3 = _puck.global_position
	watch_signals(_keeper)
	_run(0.6)
	assert_signal_emitted(_keeper, "puck_covered")
	assert_true(_puck.motion_pinned and _puck.pickup_locked, "dead under him")
	assert_almost_eq(_puck.global_position, lay, Vector3.ONE * 1e-4, "on the ice where it lay")
	assert_true(_keeper._glove_on_puck(), "under his glove")
	assert_false(_keeper._keeper.holds_in_glove, "his hand flat on it, not shut")
	assert_true(_keeper.is_butterfly(), "down on it")


func test_a_puck_poked_away_before_his_glove_is_on_it_escapes() -> void:
	_puck_at_his_feet(0.6, -0.2)
	watch_signals(_keeper)
	_run(0.05)
	assert_true(_keeper._covering, "going for it")
	_puck.global_position += -_goalie.global_transform.basis.z * 2.0
	_run(0.6)
	assert_signal_not_emitted(_keeper, "puck_covered")
	assert_false(_puck.pickup_locked, "still live")
	assert_false(_keeper._covering, "the cover given up")


# Flies the puck from `from` to arrive on the goal line at `to` (x across from
# the net's centre, height), released on its way; the save part it first meets.
func _shot(from: Vector3, to: Vector2, speed: float) -> int:
	var line_z: float = GameRules.GOAL_LINE_Z
	var at_line := Vector3(to.x, to.y, line_z)
	var t: float = from.distance_to(at_line) / speed
	var v: Vector3 = (at_line - from) / t
	var lifted: bool = from.y > _puck.ice_height or to.y > _puck.ice_height
	if lifted:
		v.y += 0.5 * GameRules.GRAVITY_M_S2 * t
	_puck.global_position = from
	_puck.set_puck_velocity(v)
	_puck.puck_released.emit()
	return _fly(v, lifted)


# The puck flown on from where it is at `v`, him ticking each step: the part
# of his gear it meets first, or -1 once it crosses the goal line.
func _fly(v: Vector3, lifted: bool) -> int:
	var line_z: float = GameRules.GOAL_LINE_Z
	var contact := GoalieContactDetector.Contact.new()
	for i: int in int(3.0 / DT):
		var was: Vector3 = _puck.global_position
		var next: Vector3 = was + v * DT
		if lifted:
			v.y -= GameRules.GRAVITY_M_S2 * DT
		_puck.global_position = next
		_puck.set_puck_velocity(v)
		_keeper._physics_process(DT)
		if GoalieContactDetector.nearest([_goalie], was, next, GameRules.PUCK_COLLISION_RADIUS,
				SweptDiscOBB.Result.new(), contact):
			return _puck._classify_save_part(contact.part as Node3D)
		if next.z >= line_z:
			return -1
	return -1


func test_a_shot_is_met_by_what_he_puts_in_its_way() -> void:
	var cases: Array = [
		[Vector2(-0.84, 0.4), KeeperSave.Hand.GLOVE, [GoalieSaveRules.SavePart.GLOVE],
				"to his glove side over the pad"],
		[Vector2(0.75, KeeperShotRead.ON_ICE_Y), KeeperSave.Hand.STICK,
				[GoalieSaveRules.SavePart.STICK, GoalieSaveRules.SavePart.PAD],
				"along the ice to his blocker side, the blade leading the pad"],
	]
	for case: Array in cases:
		_spawn(GameRules.GOAL_LINE_Z)
		_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 9.0)
		_run(1.5)
		var to: Vector2 = case[0]
		var from := Vector3(0.0, 0.3 if to.y > 0.1 else _puck.ice_height, GameRules.GOAL_LINE_Z - 9.0)
		var met: int = _shot(from, to, 22.0)
		assert_eq(_keeper.save.hand, case[1], "%s: the hand he puts there" % case[3])
		assert_has(case[2], met, "%s: met by it" % case[3])


# A shot lobbed from the far end to drop into his low corner, over the half
# butterfly and under the glove where he stands: he skates onto its line
# first, and his gear meets it.
func test_a_long_shot_to_a_corner_is_met_on_its_line() -> void:
	for side: float in [1.0, -1.0]:
		_spawn(GameRules.GOAL_LINE_Z)
		_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 48.0)
		_run(1.5)
		var to := Vector2(side * (GameRules.NET_HALF_WIDTH - 0.12), 0.2)
		var met: int = _shot(Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 48.0), to, 36.0)
		assert_gte(met, 0, "%+.0f: met by his gear" % side)


# A shot fired as a match fires it: Puck.release queues the launch, and the
# skater controllers that release it tick before him and he before the puck, so
# on the release tick the puck's velocity is still the carried puck's, as it was
# picked up. Picked up at rest, that goes nowhere near his net; he reads the
# shot's own flight all the same and his gear meets it.
func test_a_released_shot_is_read_from_its_launch() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	var from := Vector3(-1.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 12.0)
	_puck.global_position = from
	_run(1.5)
	_puck.set_puck_velocity(Vector3.ZERO)
	var aim: Vector3 = (Vector3(GameRules.NET_HALF_WIDTH - 0.12, _puck.ice_height, GameRules.GOAL_LINE_Z) - from).normalized()
	_puck.release(aim, 22.0)
	assert_eq(_puck.get_puck_velocity(), Vector3.ZERO, "launch still queued on the release tick")
	_keeper._physics_process(DT)
	# The puck's drive then launches it, as it does after him in a match.
	_puck._pending_elevation_vel = Vector3.ZERO
	var met: int = _fly(aim * 22.0, false)
	assert_true(_keeper.read.reading(), "still reading the shot once it is over")
	assert_gte(met, 0, "met by his gear")


# A shot in on him before his legs have read it (set for a puck wide of him,
# fired from in tight across him) still gets his save once he has, late, and he
# goes all the way into it rather than standing still.
func test_a_shot_that_beats_his_read_is_still_answered() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(1.6, _puck.ice_height, GameRules.GOAL_LINE_Z - 4.5)
	_run(1.5)
	var to := Vector2(-0.7, 0.9)
	var from := Vector3(0.2, _puck.ice_height, GameRules.GOAL_LINE_Z - 2.8)
	assert_lt(from.distance_to(Vector3(to.x, to.y, GameRules.GOAL_LINE_Z)) / 26.0, _keeper.read.leg_delay_s,
			"in before his read")
	assert_eq(_shot(from, to, 26.0), -1, "it beats him")
	assert_false(_keeper._chosen, "nothing chosen before it was in")
	var made: bool = false
	var into: bool = false
	for i: int in int(0.5 / DT):
		_keeper._physics_process(DT)
		var low: bool = _keeper.save.low != KeeperSaveMove.Low.NONE
		made = made or low or _keeper.save.hand != KeeperSave.Hand.NONE
		into = into or (low and _keeper.motor.save_move.state == KeeperSaveMove.State.HELD) \
				or _keeper.save.hand_there()
	assert_true(made, "a save made once he has read it")
	assert_true(into, "and carried all the way into")


# A low shot while he is getting back up off the ice (a rebound) still takes
# him down: the save cuts into the rise.
func test_a_low_shot_mid_rise_takes_him_back_down() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 9.0)
	_run(1.5)
	_quiet()
	_keeper.motor.drop_down()
	_run(0.5)
	_keeper.motor.rise()
	_run(0.1)
	assert_eq(_keeper.motor._mover, KeeperMotor.Mover.DROP, "on his way up")
	_shot(Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 9.0), Vector2(0.6, KeeperShotRead.ON_ICE_Y), 22.0)
	assert_true(_keeper._chosen, "the shot read")
	assert_ne(_keeper.save.low, KeeperSaveMove.Low.NONE, "a low save for it")


# A low shot read while he slides, when no save can cut in, gets its low save
# once the slide lands, while the puck is still coming.
func test_a_shot_read_mid_slide_is_saved_once_he_lands() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 18.0)
	_run(1.5)
	_quiet()
	_keeper.motor.drop_down()
	_run(0.5)
	_keeper.motor.slide_to(Vector2(_keeper.motor.x + 0.3, _keeper.motor.z))
	_run(DT)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 18.0)
	var v: Vector3 = (Vector3(-0.7, _puck.ice_height, GameRules.GOAL_LINE_Z) - _puck.global_position).normalized() * 15.0
	_puck.set_puck_velocity(v)
	_puck.puck_released.emit()
	var blocked: bool = false
	var reopened: bool = false
	for i: int in int(1.2 / DT):
		_puck.global_position += v * DT
		_puck.set_puck_velocity(v)
		_keeper._physics_process(DT)
		if _keeper._chosen and not _keeper.save.lows_open:
			blocked = true
		elif blocked and _keeper._chosen and _keeper.save.low != KeeperSaveMove.Low.NONE:
			reopened = true
			break
	assert_true(blocked, "read while he could not go down")
	assert_true(reopened, "its low save made once he could")


# A save that pops the puck up soft at his feet: he lets the save go as he
# feels it, and covers the puck once it is down, not while it is in the air.
func test_a_puck_popped_up_off_a_save_is_covered_once_it_lands() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 12.0)
	_run(1.5)
	var part: int = _shot(Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 12.0), Vector2(0.3, 0.0), 20.0)
	assert_gte(part, 0, "he meets it")
	_puck.puck_touched_goalie.emit(_goalie)
	var basis: Basis = _goalie.global_transform.basis
	var feet: Vector3 = _goalie.global_position - basis.z * 0.6
	var v := Vector3(0.0, 2.0, 0.0)
	var at := Vector3(feet.x, 0.25, feet.z)
	watch_signals(_keeper)
	while at.y > _puck.ice_height:
		_puck.global_position = at
		_puck.set_puck_velocity(v)
		_keeper._physics_process(DT)
		assert_false(_keeper._covering, "y %.2f: not in the air" % at.y)
		at += v * DT
		v.y -= GameRules.GRAVITY_M_S2 * DT
	_puck.global_position = Vector3(at.x, _puck.ice_height, at.z)
	_puck.set_puck_velocity(Vector3.ZERO)
	_run(0.8)
	assert_signal_emitted(_keeper, "puck_covered", "covered once down")


# A puck that hits him he feels: once his save is there, the shot off him, he
# starts back at once rather than a read later.
func test_hit_he_starts_his_recovery_at_once() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 12.0)
	_run(1.5)
	var from := Vector3(0.0, 0.3, GameRules.GOAL_LINE_Z - 12.0)
	var part: int = _shot(from, Vector2(-0.84, 1.0), 20.0)
	assert_eq(part, GoalieSaveRules.SavePart.GLOVE, "met by the glove")
	assert_true(_keeper.read.reading(), "still on it as it hits him")
	assert_lte(_keeper._chosen_at + _keeper.save.ready_s, _keeper.read.age, "his glove there first")
	_puck.puck_touched_goalie.emit(_goalie)
	var ticks: int = 0
	while _keeper.read.reading() and ticks < 60:
		_keeper._physics_process(DT)
		ticks += 1
	assert_lte(ticks, 1, "let go the tick he feels it")


# A shot into the logo of his chest: a soft one he closes his arms on, held to
# his chest where it hit with the glove come over it, and covered; a hard one
# comes off the foam as the chest's rebound.
func test_a_soft_shot_at_his_logo_is_caught_on_his_chest() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(0.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 9.0)
	_run(1.5)
	var chest: Transform3D = _goalie.global_transform * KeeperGear.box(_keeper._keeper.skeleton, KeeperGear.Part.CHEST)
	var front: Vector3 = -chest.basis.z.normalized()
	var at: Vector3 = chest.origin + front * KeeperGear.half_extents(KeeperGear.Part.CHEST).z
	var from: Vector3 = at + front * 1.0
	var contact := GoalieContactDetector.Contact.new()
	assert_true(GoalieContactDetector.nearest([_goalie], from, at - front * 0.1, GameRules.PUCK_COLLISION_RADIUS,
			SweptDiscOBB.Result.new(), contact), "it meets him")
	assert_eq(_puck._classify_save_part(contact.part as Node3D), GoalieSaveRules.SavePart.CHEST, "on his chest")
	var forward: Vector3 = -_goalie.global_transform.basis.z
	for case: Array in [[4.0, true], [30.0, false]]:
		var v: Vector3 = -front * float(case[0])
		var result := GoalieSaveRules.ContactResult.new()
		GoalieSaveRules.resolve_contact(v, GoalieSaveRules.SavePart.CHEST, contact.normal, result, forward)
		_keeper._chest_contact(v, contact.point, contact.normal, Vector3.ZERO, result)
		var what: String = "%.0f m/s" % float(case[0])
		assert_eq(result.caught, case[1], what)
		assert_false(result.trapped, "%s: never dead on him whatever its pace" % what)
		if not result.caught:
			assert_almost_eq(result.velocity, GoalieSaveRules.rebound_velocity(v, GoalieSaveRules.SavePart.CHEST,
					contact.normal), Vector3.ONE * 1e-5, "%s: the chest's rebound" % what)
			_keeper._chest_held = Vector3.INF
	# Caught soft: held where it hit, the glove over it, covered.
	var soft := GoalieSaveRules.ContactResult.new()
	GoalieSaveRules.resolve_contact(-front * 4.0, GoalieSaveRules.SavePart.CHEST, contact.normal, soft, forward)
	_keeper._chest_contact(-front * 4.0, contact.point, contact.normal, Vector3.ZERO, soft)
	watch_signals(_keeper)
	_puck.puck_caught_by_goalie.emit(_goalie)
	_run(0.3)
	assert_signal_emitted(_keeper, "puck_covered")
	assert_almost_eq(_puck.global_position, contact.point, Vector3.ONE * 0.02, "held to his chest where it hit")
	assert_lt(_goalie.get_glove_world_position().distance_to(contact.point), KeeperAnatomy.GLOVE_HEIGHT_M,
			"the glove come over it")


# Caught on the move, he stops where he is and holds it there, turned as he
# was, until he plays it.
func test_holding_the_puck_freezes_him_where_he_caught_it() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	_puck.global_position = Vector3(-3.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 6.0)
	_run(1.0)
	for i: int in 30:
		_puck.global_position.x += 6.0 * DT
		_keeper._physics_process(DT)
	assert_gt(_keeper.motor.glide.velocity.length(), 0.3, "skating with it")
	_catch()
	_run(Keeper.SHUT_S)
	var at: Vector3 = _goalie.global_position
	var turned: float = _goalie.get_goalie_rotation_y()
	var held: Vector3 = _puck.global_position
	_run(KeeperController.CATCH_HOLD_S * 0.9)
	assert_almost_eq(_goalie.global_position, at, Vector3.ONE * 1e-4, "where he caught it")
	assert_almost_eq(_goalie.get_goalie_rotation_y(), turned, 1e-4, "turned as he was")
	assert_almost_eq(_puck.global_position, held, Vector3.ONE * 0.01, "the puck frozen with him")
	_run(KeeperController.CATCH_HOLD_S * 0.2)
	assert_false(_keeper.motor._frozen, "free once he has played it")


# A tier changed in the session (free play's picker, the tutorial) reaches his
# reads and his hands.
func test_a_tier_set_later_reaches_his_saves() -> void:
	_spawn(GameRules.GOAL_LINE_Z)
	var easy: GoalieSkillProfile = GoalieSkillProfile.easy()
	_keeper.apply_skill_profile(easy)
	assert_eq(_keeper.read.leg_delay_s, easy.reaction_delay_s)
	assert_eq(_keeper.save.glove_speed_m_s, easy.glove_react_max_speed_mps)
	assert_eq(_keeper.motor.save_move.drop_s, easy.butterfly_drop_s)
	_keeper.reset_to_crease()
	assert_eq(_keeper.read.leg_delay_s, easy.reaction_delay_s, "and keeps it through a reset")


# A puck lying beside the post, behind the goal line, a push from him with
# nobody near it: he goes and covers it. With an opponent who would get his
# stick on it first, he stays where he is.
func test_a_loose_puck_beside_the_post_he_goes_and_covers() -> void:
	for near: bool in [false, true]:
		_spawn(GameRules.GOAL_LINE_Z)
		_puck.global_position = Vector3(-3.0, _puck.ice_height, GameRules.GOAL_LINE_Z - 2.0)
		_run(1.5)
		var lying := Vector3(-1.6, _puck.ice_height, GameRules.GOAL_LINE_Z + 0.3)
		var them: Array = [lying + Vector3(-1.8, 0.0, 0.5)] if near else [Vector3(-8.0, 0.0, GameRules.GOAL_LINE_Z - 10.0)]
		var opponent: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
		add_child_autofree(opponent)
		opponent.global_position = them[0]
		_keeper.set_skater_getter(func() -> Array: return [opponent])
		_puck.global_position = lying
		watch_signals(_keeper)
		for i: int in int(2.5 / DT):
			_keeper._view.invalidate()
			_keeper._physics_process(DT)
		if near:
			assert_signal_not_emitted(_keeper, "puck_covered", "a stick nearer it than he is: left")
		else:
			assert_signal_emitted(_keeper, "puck_covered", "nobody near it: covered")
