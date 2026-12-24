class_name FigureStance
extends RefCounted

# How a display figure (LockerMannequin) holds itself and its stick in one of
# the FigurePoses. READY is the figure's own standing pose and has no stance.
#
# Points are metres from the middle of the shoulders on a medium build, y up and
# −z ahead of him; x is toward the side his blade is on, so a stance is written
# once for both shots. The top hand hangs from the −x shoulder.

class Hand:
	# Where on the shaft it grips, as a share of the shaft from heel to butt; the
	# figure slides it to where the arm reaches. Negative: off the stick, at
	# `target`.
	var along: float = -1.0
	var target: Vector3 = Vector3.ZERO
	# The way the elbow points.
	var pole: Vector3 = Vector3.ZERO
	# Gripping with the thumb toward the butt, as a hand holds an upright pole.
	var thumb_to_butt: bool = false

	static func on_shaft(p_along: float, p_pole: Vector3, p_thumb_to_butt: bool = false) -> Hand:
		var h := Hand.new()
		h.along = p_along
		h.pole = p_pole
		h.thumb_to_butt = p_thumb_to_butt
		return h

	static func reaching(p_target: Vector3, p_pole: Vector3) -> Hand:
		var h := Hand.new()
		h.target = p_target
		h.pole = p_pole
		return h


# The point `hold_along` of the way up the shaft is held at `hold`.
var hold: Vector3 = Vector3.ZERO
var hold_along: float = 0.9
# Heel to butt. Planted, only its horizontal heading counts: the shaft leans as
# far as puts the blade flat on the ice.
var shaft: Vector3 = Vector3.UP
var planted: bool = false
# The side of the shaft the blade's toe is on, for a stick off the ice.
var toe: Vector3 = Vector3.UP
var top: Hand = null
var bottom: Hand = null
# Chin up, radians.
var chin_up: float = 0.0

const _DOWN_AND_OUT: float = 0.55


# Null for READY.
static func of(pose: int) -> FigureStance:
	var s := FigureStance.new()
	var top_down := Vector3(-_DOWN_AND_OUT, -1.0, 0.2)
	var bottom_down := Vector3(_DOWN_AND_OUT, -1.0, 0.2)
	match pose:
		FigurePoses.Pose.ANTHEM:
			s._plant(Vector3(0.0, -0.30, -0.32), 0.90, Vector3(0.0, 0.0, 1.0))
			s.top = Hand.on_shaft(0.94, Vector3(-1.0, -0.8, 0.2), true)
			s.bottom = Hand.on_shaft(0.84, Vector3(1.0, -0.8, 0.2), true)
			s.chin_up = deg_to_rad(4.0)
		FigurePoses.Pose.HAND_ON_HIP:
			s._plant(Vector3(-0.36, -0.30, -0.24), 0.90, Vector3(-0.1, 0.0, 1.0))
			s.top = Hand.on_shaft(0.90, top_down, true)
			s.bottom = Hand.reaching(Vector3(0.22, -0.47, -0.05), Vector3(0.7, 0.0, 0.8))
		FigurePoses.Pose.OVER_SHOULDER:
			s._carry(Vector3(-0.21, -0.01, -0.30), 0.72, Vector3(0.0, -0.31, -0.951), Vector3.DOWN)
			s.top = Hand.on_shaft(0.72, top_down)
			s.bottom = Hand.reaching(Vector3(0.27, -0.55, -0.06), bottom_down)
		FigurePoses.Pose.SALUTE:
			s._carry(Vector3(-0.30, 0.44, -0.14), 0.58, Vector3(-0.72, -0.69, 0.0), Vector3.RIGHT)
			s.top = Hand.on_shaft(0.58, Vector3(-1.0, -0.4, 0.1))
			s.bottom = Hand.reaching(Vector3(0.30, -0.52, -0.10), bottom_down)
			s.chin_up = deg_to_rad(8.0)
		FigurePoses.Pose.FIST_PUMP:
			s._plant(Vector3(-0.32, -0.46, -0.20), 0.90, Vector3(-0.15, 0.0, 1.0))
			s.top = Hand.on_shaft(0.90, top_down)
			s.bottom = Hand.reaching(Vector3(0.34, 0.24, -0.22), Vector3(1.0, -0.7, -0.2))
			s.chin_up = deg_to_rad(6.0)
		FigurePoses.Pose.OVERHEAD:
			s._carry(Vector3(0.0, 0.50, -0.10), 0.52, Vector3.LEFT, Vector3.UP)
			s.top = Hand.on_shaft(0.74, Vector3(-1.0, -0.2, 0.0))
			s.bottom = Hand.on_shaft(0.30, Vector3(1.0, -0.2, 0.0), true)
			s.chin_up = deg_to_rad(10.0)
		FigurePoses.Pose.ARMS_WIDE:
			s._carry(Vector3(-0.60, 0.30, -0.12), 0.55, Vector3(0.40, -0.92, 0.0), Vector3.LEFT)
			s.top = Hand.on_shaft(0.55, Vector3(-0.3, -1.0, 0.1))
			s.bottom = Hand.reaching(Vector3(0.60, 0.30, -0.12), Vector3(0.3, -1.0, 0.1))
			s.chin_up = deg_to_rad(10.0)
		_:
			return null
	return s


func _plant(at: Vector3, along: float, heading: Vector3) -> void:
	planted = true
	hold = at
	hold_along = along
	shaft = heading.normalized()


func _carry(at: Vector3, along: float, heading: Vector3, toe_side: Vector3) -> void:
	hold = at
	hold_along = along
	shaft = heading.normalized()
	toe = toe_side
