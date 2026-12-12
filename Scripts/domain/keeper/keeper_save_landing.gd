class_name KeeperSaveLanding
extends RefCounted

# Where a low save leaves him beside a post (KeeperSave tests each candidate
# from there): the save's own drop (KeeperSaveMove) played from the pose he is
# in, the posts moving him off them as his gear comes down onto one
# (KeeperIron.out), as they will when he makes it. A stance that is clear of
# the posts once landed can still have swept a pad through one on the way.

const _TICK_S: float = preload("res://Scripts/game/constants.gd").TICK_DURATION

var _move := KeeperSaveMove.new()
var _pose := KeeperPose.new()
var _skel := KeeperSkeleton.new()
var _boxes: Array[Transform3D] = []


func _init() -> void:
	_boxes.resize(KeeperGear.PART_COUNT)


# How far the posts move him over the save `low` to `side`, made from `from`
# at `at` turned `yaw` and falling for `fall_s`, tick by tick as the motor
# makes it; ZERO where it never meets one.
func off(from: KeeperPose, low: int, side: float, at: Vector2, yaw: float, mirrored: bool,
		fall_s: float) -> Vector2:
	_move.drop_s = fall_s
	_move.fall = 1.0
	_move.start(from, low, side, at, Vector2.ZERO)
	_move.landing(_pose)
	_skel.pose(_pose)
	KeeperGear.boxes(_skel, _boxes)
	# Toward where the landed stance lies clear, as the motor is moved.
	var toward: Vector2 = at + KeeperIron.out(_boxes, at, yaw, mirrored)
	var now: Vector2 = at
	while not _move.is_set():
		_move.step(_TICK_S)
		_move.pose(_pose)
		_skel.pose(_pose)
		KeeperGear.boxes(_skel, _boxes)
		now += KeeperIron.out(_boxes, now, yaw, mirrored, KeeperIron.PARTS, false, toward)
	return now - at
