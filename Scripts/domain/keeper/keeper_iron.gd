class_name KeeperIron
extends RefCounted

# The posts against his body: the iron is solid to all of him. What his trunk
# and legs wear stops him on it, as a skater's body stops on his
# (GoalieGearCollision), and he is moved off it (`out`); a hand or his stick
# stops there by itself, the rest of him where he was (`limbs_off`).
# Pure and allocation-free. Places are in the net's frame (KeeperPositioning's:
# x across, z back into the net from the goal line's centre).

# What moves him off a post.
const PARTS: Array[int] = [
	KeeperGear.Part.PAD_G, KeeperGear.Part.PAD_B, KeeperGear.Part.RISE_G, KeeperGear.Part.RISE_B,
	KeeperGear.Part.BOOT_G, KeeperGear.Part.BOOT_B, KeeperGear.Part.SKATE_G, KeeperGear.Part.SKATE_B,
	KeeperGear.Part.THIGH_G, KeeperGear.Part.THIGH_B, KeeperGear.Part.PANTS,
	KeeperGear.Part.CHEST, KeeperGear.Part.UPPER_ARM_G, KeeperGear.Part.UPPER_ARM_B, KeeperGear.Part.MASK,
]
# What a post moves by itself: his catching arm, and his blocker arm with the
# stick it holds.
const GLOVE_ARM: Array[int] = [KeeperGear.Part.FOREARM_G, KeeperGear.Part.GLOVE]
const _GLOVE: Array[int] = [KeeperGear.Part.GLOVE]
const _GLOVE_FOREARM: Array[int] = [KeeperGear.Part.FOREARM_G, KeeperGear.Part.UPPER_ARM_G]
const _STICK: Array[int] = [
	KeeperGear.Part.BLOCKER, KeeperGear.Part.BLADE, KeeperGear.Part.PADDLE, KeeperGear.Part.SHAFT,
]
const _STICK_FOREARM: Array[int] = [KeeperGear.Part.FOREARM_B, KeeperGear.Part.UPPER_ARM_B]
# An arm turns on its joints: its middle goes at most half as far as its hand,
# so a hand moved for its arm is moved again once he is solved (the caller's
# rounds).
const FOREARM_GAIN: float = 2.0
const STICK_ARM: Array[int] = [
	KeeperGear.Part.FOREARM_B, KeeperGear.Part.BLOCKER,
	KeeperGear.Part.BLADE, KeeperGear.Part.PADDLE, KeeperGear.Part.SHAFT,
]
# Gear pressed this far into a post rests on it: the pad's foam gives, as it
# does on the ice, so a stance laid against the iron (the RVH's toe, the
# overlap's pad) is sealed on it, not stood off it.
const GIVE_M: float = KeeperGear.PAD_SETTLE_GIVE_M
# A skate's box is as wide as its boot. Beside a post under the pad's toe (the
# RVH, the plant) what is there is its blade, this much narrower each side.
const SKATE_GIVE_M: float = 0.055
# A face the way he is pushed takes the post toward no faster than this, of
# the push, is not one it leaves by: one the push runs along, or a box's top
# or underside.
const SIDE_MIN: float = 0.3
# How far back toward his net a push off a post may point, of its length.
const BACK_MAX: float = 0.2
# The ways across the ice a push is tried: the least that clears him is his.
const WAYS: Array[Vector2] = [
	Vector2(1.0, 0.0), Vector2(0.9239, -0.3827), Vector2(0.7071, -0.7071), Vector2(0.3827, -0.9239),
	Vector2(0.0, -1.0), Vector2(-0.3827, -0.9239), Vector2(-0.7071, -0.7071), Vector2(-0.9239, -0.3827),
	Vector2(-1.0, 0.0), Vector2(-0.9239, 0.3827), Vector2(-0.7071, 0.7071), Vector2(-0.3827, 0.9239),
	Vector2(0.0, 1.0), Vector2(0.3827, 0.9239), Vector2(0.7071, 0.7071), Vector2(0.9239, 0.3827),
]
# No place to choose a way off by.
const NOWHERE := Vector2(INF, INF)
# A way off no more than this many times as far as the nearest is as good.
const EITHER_SIDE: float = 2.5
# Past the iron by this once moved off it, so the float does not leave him in it.
const CLEAR_M: float = 1e-4
const _MIRROR := Basis(Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 1.0, 0.0), Vector3(0.0, 0.0, 1.0))
# Rounds of resolution along one way: his gear overlaps itself, so out of the
# post with one piece is often into it with the next.
const ROUNDS: int = 8
# The stances a spot is cleared for.
enum Stance { READY, LOW_READY, BUTTERFLY }

# A right-catcher: the stances below are the left-catcher's reflected.
var mirrored: bool = false

var _stances: Array[Array] = [[], [], []]
var _skel := KeeperSkeleton.new()
var _posed: Array[Transform3D] = _scratch()

static var _placed: Array[Transform3D] = _scratch()
static var _gone: PackedFloat64Array = _ways_scratch()


func _init() -> void:
	var skel := KeeperSkeleton.new()
	var p := KeeperPose.new()
	for stance: int in 3:
		match stance:
			Stance.READY:
				KeeperPoses.ready(p)
			Stance.LOW_READY:
				KeeperPoses.low_ready(p)
			_:
				KeeperPoses.butterfly(p)
		skel.pose(p)
		var all: Array[Transform3D] = []
		all.resize(KeeperGear.PART_COUNT)
		KeeperGear.boxes(skel, all)
		_stances[stance] = all


static func _scratch() -> Array[Transform3D]:
	var boxes: Array[Transform3D] = []
	boxes.resize(KeeperGear.PART_COUNT)
	return boxes


static func _ways_scratch() -> PackedFloat64Array:
	var gone := PackedFloat64Array()
	gone.resize(WAYS.size())
	return gone


# `spot` moved out of the posts for `stance` (Stance) set there turned
# `facing`: the nearest place to it he can be, or with `from`, where he is,
# the one on his side of a post the spot would lay him through.
func clear(spot: Vector2, facing: float, stance: int, from: Vector2 = NOWHERE) -> Vector2:
	var boxes: Array[Transform3D] = _stances[stance]
	return spot + out(boxes, spot, facing, mirrored, PARTS, false, from)


# `spot` moved the least way out of the posts for him posed as `p` there.
func clear_posed(p: KeeperPose, spot: Vector2, facing: float) -> Vector2:
	_skel.pose(p)
	KeeperGear.boxes(_skel, _posed)
	return spot + out(_posed, spot, facing, mirrored)


# The push across the ice that takes `parts` of his gear, `boxes`
# (KeeperGear.boxes, his own frame; reflected first when `reflect`), out of
# both posts with him at `at` turned `yaw`. ZERO when they are clear of them.
# Off a post's nearest side that does not take him back into his net, or, when
# `any_way` (a hand, which goes where it likes), its nearest side. With `from`,
# of the ways off that are not much further than the nearest, the one that
# leaves him nearest `from`: a spot that lays a pad through a post has a way
# off either side of it nearly as near, and which is nearer turns on a
# centimetre.
static func out(boxes: Array[Transform3D], at: Vector2, yaw: float, reflect: bool = false,
		parts: Array[int] = PARTS, any_way: bool = false, from: Vector2 = NOWHERE) -> Vector2:
	var placed := Transform3D(Basis(Vector3.UP, yaw), Vector3(at.x, 0.0, at.y))
	for part: int in parts:
		_placed[part] = placed * (_reflected(boxes[part]) if reflect else boxes[part])
	var least: float = INF
	for i: int in WAYS.size():
		var way: Vector2 = WAYS[i]
		_gone[i] = INF
		if not any_way and way.y > BACK_MAX:
			continue
		var gone: float = 0.0
		for _round: int in ROUNDS:
			var more: float = 0.0
			for part: int in parts:
				var skate: bool = part == KeeperGear.Part.SKATE_G or part == KeeperGear.Part.SKATE_B
				more = maxf(more, _along(_placed[part], way * gone, KeeperGear.half_extents(part),
						SKATE_GIVE_M if skate else GIVE_M, way))
			if more <= 0.0:
				break
			gone += more + CLEAR_M
		if gone <= 0.0:
			return Vector2.ZERO
		_gone[i] = gone
		least = minf(least, gone)
	var off := Vector2.ZERO
	var nearest: float = INF
	for i: int in WAYS.size():
		if _gone[i] > least * (1.0 if from == NOWHERE else EITHER_SIDE):
			continue
		var push: Vector2 = WAYS[i] * _gone[i]
		var far: float = _gone[i] if from == NOWHERE else (at + push).distance_to(from)
		if far < nearest:
			nearest = far
			off = push
	return off


# His hands and stick taken off the posts: `p`, solved as `skel` with its gear
# at `boxes` and him at `at` turned `yaw`, with the catching hand, or the stick
# and the hand on it, moved off a post its arm's gear is in. Whether it moved
# either, for the caller to solve him again.
static func limbs_off(p: KeeperPose, skel: KeeperSkeleton, boxes: Array[Transform3D], at: Vector2, yaw: float) -> bool:
	var glove: Vector3 = _in_his_pose(_arm_out(boxes, at, yaw, _GLOVE, _GLOVE_FOREARM), yaw, skel.mirrored)
	if glove != Vector3.ZERO:
		if p.glove_from_chest:
			var chest: Basis = skel.xf[KeeperSkeleton.Bone.CHEST].basis
			if skel.mirrored:
				chest = _MIRROR * chest * _MIRROR
			glove = chest.inverse() * glove
		p.glove_hand += glove
	var stick: Vector3 = _in_his_pose(_arm_out(boxes, at, yaw, _STICK, _STICK_FOREARM), yaw, skel.mirrored)
	p.blade_center += stick
	p.blocker_grip += stick
	return glove != Vector3.ZERO or stick != Vector3.ZERO


# How far a hand has to go to take what it holds (`held`) and its forearm off
# the posts: the further of the two.
static func _arm_out(boxes: Array[Transform3D], at: Vector2, yaw: float, held: Array[int], forearm: Array[int]) -> Vector2:
	var hand: Vector2 = out(boxes, at, yaw, false, held, true)
	var arm: Vector2 = out(boxes, at, yaw, false, forearm, true) * FOREARM_GAIN
	return hand if hand.length_squared() >= arm.length_squared() else arm


# A push across the ice in the net's frame as a move in his authored pose's
# space: turned his way, and reflected for a right-catcher.
static func _in_his_pose(push: Vector2, yaw: float, mirrored_body: bool) -> Vector3:
	var mine: Vector3 = Basis(Vector3.UP, -yaw) * Vector3(push.x, 0.0, push.y)
	if mirrored_body:
		mine.x = -mine.x
	return mine


# `box` reflected across his centre line: its axes and centre, which is all an
# overlap reads of it.
static func _reflected(box: Transform3D) -> Transform3D:
	var b: Basis = box.basis
	return Transform3D(Basis(Vector3(-b.x.x, b.x.y, b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z)),
			Vector3(-box.origin.x, box.origin.y, box.origin.z))


# How far `way` across the ice `box` (the net's frame, moved `moved`, half
# extents `half`, pressed into the iron no further than `give`) has to go to
# be out of the post it is deepest into. 0 when it is in neither.
static func _along(box: Transform3D, moved: Vector2, half: Vector3, give: float, way: Vector2) -> float:
	var r: float = GameRules.NET_POST_RADIUS
	var o: Vector3 = box.origin + Vector3(moved.x, 0.0, moved.y)
	var b: Basis = box.basis
	var e: Vector3 = half + Vector3.ONE * (r - give)
	var most: float = 0.0
	for post: int in 2:
		var px: float = (-1.0 if post == 0 else 1.0) * GameRules.NET_HALF_WIDTH
		if Vector2(px - o.x, -o.z).length() > half.length() + r:
			continue
		# The stretch of the post's height inside the box: up the post, each of
		# the box's axes reads `foot[i] + y * rise[i]`.
		var d := Vector3(px - o.x, -o.y, -o.z)
		var foot := Vector3(d.dot(b.x), d.dot(b.y), d.dot(b.z))
		var rise := Vector3(b.x.y, b.y.y, b.z.y)
		var low: float = 0.0
		var high: float = GameRules.NET_HEIGHT
		for i: int in 3:
			if absf(rise[i]) < 1e-6:
				if absf(foot[i]) >= e[i]:
					low = INF
				continue
			var y0: float = (-e[i] - foot[i]) / rise[i]
			var y1: float = (e[i] - foot[i]) / rise[i]
			low = maxf(low, minf(y0, y1))
			high = minf(high, maxf(y0, y1))
		if low >= high:
			continue
		var at_low: Vector3 = foot + rise * low
		var at_high: Vector3 = foot + rise * high
		# Out through whichever face that whole stretch leaves by soonest.
		var least: float = INF
		for i: int in 3:
			# How fast going `way` takes the post toward the face on this axis's
			# far side.
			var rate: float = -(b[i].x * way.x + b[i].z * way.y)
			if absf(rate) < SIDE_MIN:
				continue
			var side: float = signf(rate)
			least = minf(least, (e[i] - minf(side * at_low[i], side * at_high[i])) / absf(rate))
		if least < INF:
			most = maxf(most, least)
	return most
