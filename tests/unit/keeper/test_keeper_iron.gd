extends GutTest

# The posts against his gear (KeeperIron): the stances laid on a post on
# purpose rest on it; gear run onto one is moved off it across the ice, never
# round behind it into his net; and a spot he is sent to is the nearest place
# his stance clears both. Then the motor: a slide that would carry a pad
# through a post stops on it, and nothing he is sent to leaves his gear in one.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
# How deep his gear may sit in a post, past the foam's give: the float.
const SLACK_M: float = 1e-4

var _skel := KeeperSkeleton.new()
var _boxes: Array[Transform3D] = []
var _pose := KeeperPose.new()


func before_each() -> void:
	_boxes.resize(KeeperGear.PART_COUNT)


func _iron(side: float) -> Vector2:
	return Vector2(side * GameRules.NET_HALF_WIDTH, 0.0)


func _stand(stance: int) -> void:
	match stance:
		KeeperIron.Stance.READY:
			KeeperPoses.ready(_pose)
		KeeperIron.Stance.LOW_READY:
			KeeperPoses.low_ready(_pose)
		_:
			KeeperPoses.butterfly(_pose)
	_skel.pose(_pose)
	KeeperGear.boxes(_skel, _boxes)


func test_the_stances_laid_on_a_post_rest_on_it() -> void:
	var post := KeeperPost.new()
	var slide := KeeperSlide.new()
	for side: float in [-1.0, 1.0]:
		var what: String = "%+.0f" % side
		KeeperPost.rvh_pose(_pose, side, _skel)
		KeeperGear.boxes(_skel, _boxes)
		assert_eq(KeeperIron.out(_boxes, post.seal_spot(_iron(side), side), 0.0), Vector2.ZERO, what + ": the RVH")
		_stand(KeeperIron.Stance.BUTTERFLY)
		for turn: float in [0.0, 0.4, KeeperSlide.MAX_OFF_LINE_RAD]:
			assert_eq(KeeperIron.out(_boxes, slide.post_seal_spot(_iron(side), side, -side * turn), -side * turn),
					Vector2.ZERO, "%s: planted in the butterfly, turned %.2f" % [what, turn])
		_stand(KeeperIron.Stance.READY)
		assert_eq(KeeperIron.out(_boxes, post.overlap_spot(_iron(side), side), 0.0), Vector2.ZERO,
				what + ": standing square on the overlap")


func test_gear_in_a_post_is_moved_off_it_and_never_back_into_his_net() -> void:
	for stance: int in [KeeperIron.Stance.READY, KeeperIron.Stance.LOW_READY, KeeperIron.Stance.BUTTERFLY]:
		_stand(stance)
		for side: float in [-1.0, 1.0]:
			for yaw: float in [0.0, 0.5, -0.5, 1.4, -1.4]:
				# From out in front of the post, in toward it and across it.
				for across: float in [0.3, 0.5, 0.7, 0.9]:
					for depth: float in [-0.5, -0.3, -0.15, -0.05]:
						var at := Vector2(side * across, depth)
						var push: Vector2 = KeeperIron.out(_boxes, at, yaw)
						var what: String = "stance %d at %s turned %.1f" % [stance, at, yaw]
						if push == Vector2.ZERO:
							continue
						assert_lt(KeeperIron.out(_boxes, at + push, yaw).length(), 0.005, what + ": clear of the posts")
						assert_lte(push.y, KeeperIron.BACK_MAX * push.length() * KeeperIron.ROUNDS + 1e-6,
								what + ": not back into his net")


func test_a_spot_he_is_sent_to_is_one_his_stance_clears() -> void:
	var iron := KeeperIron.new()
	for stance: int in [KeeperIron.Stance.READY, KeeperIron.Stance.LOW_READY, KeeperIron.Stance.BUTTERFLY]:
		_stand(stance)
		for side: float in [-1.0, 1.0]:
			for yaw: float in [0.0, -side * 0.6, -side * 1.3]:
				var spot := Vector2(side * 0.75, -0.2)
				var to: Vector2 = iron.clear(spot, yaw, stance)
				var what: String = "stance %d, %+.0f turned %.1f" % [stance, side, yaw]
				assert_lt(KeeperIron.out(_boxes, to, yaw).length(), 0.005, what + ": clear")
		# Out in the crease it is the spot itself.
		var free := Vector2(0.1, -1.2)
		assert_eq(iron.clear(free, 0.3, stance), free, "stance %d: a spot clear of the posts is kept" % stance)


func test_on_the_post_in_the_low_ready_his_wider_stance_stands_off_the_iron() -> void:
	var post := KeeperPost.new()
	_stand(KeeperIron.Stance.LOW_READY)
	for side: float in [-1.0, 1.0]:
		for turn: float in [0.0, 0.8, 1.4]:
			var at: Vector2 = post.overlap_spot(_iron(side), side, -side * turn, true)
			assert_lt(KeeperIron.out(_boxes, at, -side * turn).length(), 0.005, "%+.0f turned %.1f" % [side, turn])


# A hand or the stick in a post comes off it by itself: the catching hand, or
# the stick with the hand on it, is moved and the rest of him is where he was.
func test_a_hand_or_the_stick_in_a_post_is_moved_off_it_alone() -> void:
	for mirrored: bool in [false, true]:
		for arm: Array[int] in [KeeperIron.GLOVE_ARM, KeeperIron.STICK_ARM]:
			for part: int in arm:
				var what: String = "%s%s" % [KeeperGear.Part.keys()[part], " mirrored" if mirrored else ""]
				_skel.mirrored = mirrored
				_stand(KeeperIron.Stance.READY)
				# Stood where this piece's centre is on the post.
				var centre: Vector3 = _boxes[part].origin
				var at := Vector2(GameRules.NET_HALF_WIDTH - centre.x, -centre.z)
				var pad: Vector3 = _boxes[KeeperGear.Part.PAD_G].origin
				assert_gt(KeeperIron.out(_boxes, at, 0.0, false, arm, true).length(), 0.0, what + ": in the post")
				for _again: int in KeeperController.LIMB_ROUNDS:
					if KeeperIron.limbs_off(_pose, _skel, _boxes, at, 0.0):
						_skel.pose(_pose)
						KeeperGear.boxes(_skel, _boxes)
				assert_lt(KeeperIron.out(_boxes, at, 0.0, false, arm, true).length(), 0.002, what + ": off it")
				assert_eq(_boxes[KeeperGear.Part.PAD_G].origin, pad, what + ": his legs where they were")
	_skel.mirrored = false


# How far `motor`'s body sits in either post, with him posed as it has him.
func _in_iron(motor: KeeperMotor) -> float:
	motor.pose(_pose)
	_skel.pose(_pose)
	KeeperGear.boxes(_skel, _boxes)
	return KeeperIron.out(_boxes, Vector2(motor.x, motor.z), motor.yaw).length()


# One tick of the motor as his controller steps it: the move, then the iron.
func _step(motor: KeeperMotor) -> void:
	var came_from := Vector2(motor.x, motor.z)
	motor.step(DT)
	motor.pose(_pose)
	_skel.pose(_pose)
	KeeperGear.boxes(_skel, _boxes)
	if motor.meets_the_posts():
		motor.shove(KeeperIron.out(_boxes, Vector2(motor.x, motor.z), motor.yaw, false, KeeperIron.PARTS, false,
				motor.off_a_post_toward(came_from)))


func test_a_slide_that_would_carry_a_pad_through_a_post_stops_on_it() -> void:
	for side: float in [-1.0, 1.0]:
		var what: String = "%+.0f" % side
		var motor := KeeperMotor.new()
		motor.rest = KeeperRoute.Rest.DOWN
		motor.x = -side * 0.3
		motor.z = -0.12
		motor.slide.x = motor.x
		motor.slide.z = motor.z
		# Asked a metre past where his lead pad meets the post, along the line.
		motor.slide_to(Vector2(side * 1.2, -0.12))
		var deepest: float = 0.0
		var t: float = 0.0
		while t < 2.0:
			_step(motor)
			deepest = maxf(deepest, _in_iron(motor))
			t += DT
		assert_lt(deepest, SLACK_M + 0.035, what + ": never more than a tick's travel into the post")
		assert_lt(_in_iron(motor), 0.005, what + ": at rest off it")
		assert_lt(motor.x * side, 0.6, what + ": stopped by the post, short of where he was sent")
		assert_gt(motor.x * side, 0.0, what + ": after sliding to it")
		assert_eq(motor.rest, KeeperRoute.Rest.DOWN, what + ": down at rest")
		assert_true(motor.is_idle(), what + ": the slide over")
		assert_lt(motor.z, 0.0, what + ": in front of his goal line")


# On his feet the posts do not stop him: a stance set against a post laps it.
func test_sent_onto_a_post_on_his_feet_he_stands_where_he_was_sent() -> void:
	for side: float in [-1.0, 1.0]:
		var what: String = "%+.0f" % side
		var motor := KeeperMotor.new()
		motor.x = side * 0.2
		motor.z = -0.6
		var spot := Vector2(side * 0.9, -0.02)
		motor.go_to(spot, 0.0, KeeperRoute.Rest.FEET, Vector2.ZERO, true)
		assert_eq(motor.route.spot, spot, what + ": his goal where it was asked")
		var t: float = 0.0
		while t < 2.0:
			_step(motor)
			assert_false(motor.meets_the_posts(), what + ": skating or standing, the posts let him by")
			t += DT
		assert_almost_eq(Vector2(motor.x, motor.z), spot, Vector2.ONE * 0.03, what + ": there")
		assert_true(motor.is_idle(), what + ": at rest")
		assert_gt(_in_iron(motor), 0.0, what + ": his stance lapping the post")
		motor.drop_down()
		motor.step(DT)
		assert_true(motor.meets_the_posts(), what + ": going down, the post stops him")


# The deepest his body gets into a post over `seconds` of `motor` stepped.
func _deepest(motor: KeeperMotor, seconds: float) -> float:
	var deepest: float = 0.0
	var t: float = 0.0
	while t < seconds:
		_step(motor)
		deepest = maxf(deepest, _in_iron(motor))
		t += DT
	return deepest


func test_his_way_into_and_out_of_the_rvh_stays_out_of_the_post_and_ends_on_its_seal() -> void:
	for side: float in [-1.0, 1.0]:
		var what: String = "%+.0f" % side
		var motor := KeeperMotor.new()
		var stood: Vector2 = motor.post.overlap_spot(_iron(side), side)
		motor.x = stood.x
		motor.z = stood.y
		motor.rvh_drop_in(_iron(side), side)
		assert_lt(_deepest(motor, 1.0), 0.01, what + ": never in the post on the way in")
		assert_eq(motor.rest, KeeperRoute.Rest.POST, what + ": sealed")
		assert_almost_eq(Vector2(motor.x, motor.z), motor.post.seal_spot(_iron(side), side), Vector2.ONE * 0.005,
				what + ": on the seal")
		motor.rvh_rise_out()
		assert_lt(_deepest(motor, 1.0), 0.01, what + ": never in the post on the way out")
		assert_eq(motor.rest, KeeperRoute.Rest.FEET, what + ": back on his feet")
		assert_lt(_in_iron(motor), SLACK_M, what + ": clear of it standing")


func test_a_low_save_beside_a_post_stops_on_it_where_its_landing_said() -> void:
	var landing := KeeperSaveLanding.new()
	var moved: int = 0
	for side: float in [-1.0, 1.0]:
		for low: int in [KeeperSaveMove.Low.BUTTERFLY, KeeperSaveMove.Low.HALF, KeeperSaveMove.Low.EXTENSION]:
			var what: String = "%+.0f, low %d" % [side, low]
			var motor := KeeperMotor.new()
			# Set on the post for a puck at a sharp angle.
			var from := Vector2(side * 0.667, -0.51)
			motor.x = from.x
			motor.z = from.y
			motor.yaw = -side * 1.21
			motor.pose(_pose)
			var said: Vector2 = landing.off(_pose, low, side, from, motor.yaw, false,
					motor.save_move.drop_s * motor.fall)
			motor.save(low, side)
			assert_lt(_deepest(motor, 1.0), 0.02, what + ": his gear never in the post")
			var went := Vector2(motor.x, motor.z) - from
			assert_almost_eq(went, said, Vector2.ONE * 0.03, what + ": moved as its landing said")
			if said.length() > 0.03:
				moved += 1
	assert_gt(moved, 0, "a save there lands gear on the post")
