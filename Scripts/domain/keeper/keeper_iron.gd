class_name KeeperIron
extends RefCounted

# The posts against his body: the iron is solid to his legs' gear and his
# pants, which stop on it as a skater's body stops on his (GoalieGearCollision).
# His arms, hands and stick go past it, as they do over and round a real post,
# and his skates, whose blades sit beside it under the pad's toe.
# Pure and allocation-free. Places are in the net's frame (KeeperPositioning's:
# x across, z back into the net from the goal line's centre).

const PARTS: Array[int] = [
	KeeperGear.Part.PAD_G, KeeperGear.Part.PAD_B, KeeperGear.Part.RISE_G, KeeperGear.Part.RISE_B,
	KeeperGear.Part.BOOT_G, KeeperGear.Part.BOOT_B,
	KeeperGear.Part.THIGH_G, KeeperGear.Part.THIGH_B, KeeperGear.Part.PANTS,
]
# Gear pressed this far into a post rests on it: the pad's foam gives, as it
# does on the ice, so a stance laid against the iron (the RVH's toe, the
# overlap's pad) is sealed on it, not stood off it.
const GIVE_M: float = KeeperGear.PAD_SETTLE_GIVE_M
# A face whose normal is no more than this across the ice is a box's top or
# underside: he is pushed off a post across the ice, never up or down.
const SIDE_MIN: float = 0.3
# How far back toward his net a push off a post may point, of its length.
const BACK_MAX: float = 0.2
const SIGNS: Array[float] = [-1.0, 1.0]
# Rounds of resolution: his leg gear overlaps itself, so out of the post with
# one piece is often into it with the next.
const ROUNDS: int = 4
# Where up a box's height the post is tested against it, of its half height
# either side of its centre: a pad laid at a lean meets the iron off its
# centre's height.
const HEIGHTS: Array[float] = [0.0, -0.7, 0.7]

# The stances a spot is cleared for.
enum Stance { READY, LOW_READY, BUTTERFLY }

# A right-catcher: the stances below are the left-catcher's reflected.
var mirrored: bool = false

var _stances: Array[Array] = [[], [], []]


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


# `spot` moved out of the posts for `stance` (Stance) set there turned
# `facing`: the nearest place to it he can be.
func clear(spot: Vector2, facing: float, stance: int) -> Vector2:
	var boxes: Array[Transform3D] = _stances[stance]
	return spot + out(boxes, spot, facing, mirrored)


# The push across the ice that takes his gear, `boxes` (KeeperGear.boxes, his
# own frame; reflected first when `reflect`), out of both posts with him at
# `at` turned `yaw`. ZERO when he is clear of them.
static func out(boxes: Array[Transform3D], at: Vector2, yaw: float, reflect: bool = false) -> Vector2:
	var turn := Basis(Vector3.UP, yaw)
	var offset := Vector2.ZERO
	for _round: int in ROUNDS:
		var best := Vector2.ZERO
		var here := Vector3(at.x + offset.x, 0.0, at.y + offset.y)
		for part: int in PARTS:
			var box: Transform3D = boxes[part]
			if reflect:
				box = _reflected(box)
			var push: Vector2 = _box_out(Transform3D(turn, here) * box, KeeperGear.half_extents(part))
			if push.length_squared() > best.length_squared():
				best = push
		if best == Vector2.ZERO:
			break
		offset += best
	return offset


# `box` reflected across his centre line: its axes and centre, which is all an
# overlap reads of it.
static func _reflected(box: Transform3D) -> Transform3D:
	var b: Basis = box.basis
	return Transform3D(Basis(Vector3(-b.x.x, b.x.y, b.x.z), Vector3(-b.y.x, b.y.y, b.y.z), Vector3(-b.z.x, b.z.y, b.z.z)),
			Vector3(-box.origin.x, box.origin.y, box.origin.z))


# The push that takes `box` (the net's frame, half extents `half`) out of the
# post it is deepest into, off its nearest side across the ice.
static func _box_out(box: Transform3D, half: Vector3) -> Vector2:
	var r: float = GameRules.NET_POST_RADIUS
	var o: Vector3 = box.origin
	var b: Basis = box.basis
	var reach: float = half.length() + r
	var tall: float = absf(b.x.y) * half.x + absf(b.y.y) * half.y + absf(b.z.y) * half.z
	var best := Vector2.ZERO
	for post: int in 2:
		var px: float = (-1.0 if post == 0 else 1.0) * GameRules.NET_HALF_WIDTH
		if Vector2(px - o.x, -o.z).length() > reach:
			continue
		for share: float in HEIGHTS:
			var y: float = clampf(o.y + tall * share, 0.0, GameRules.NET_HEIGHT)
			var d := Vector3(px - o.x, y - o.y, -o.z)
			var l := Vector3(d.dot(b.x), d.dot(b.y), d.dot(b.z))
			var e: Vector3 = half + Vector3.ONE * (r - GIVE_M)
			if absf(l.x) >= e.x or absf(l.y) >= e.y or absf(l.z) >= e.z:
				continue
			# Off whichever side is nearest across the ice that does not take him
			# back into his net: gear swung or slid onto a post from in front of
			# it comes off in front of it or along the goal line, never round
			# behind it.
			var least: float = INF
			var off := Vector2.ZERO
			for i: int in 3:
				var flat := Vector2(b[i].x, b[i].z)
				var across: float = flat.length()
				if across < SIDE_MIN:
					continue
				for way: float in SIGNS:
					# The post would leave through this face; he goes the other way.
					var push: Vector2 = -flat / across * way
					var go: float = (e[i] - way * l[i]) / across
					if push.y <= BACK_MAX and go < least:
						least = go
						off = push * go
			if off.length_squared() > best.length_squared():
				best = off
	return best
