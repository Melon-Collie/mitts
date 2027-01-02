class_name ReleaseSnap
extends RefCounted

# A wrister or a quick pass between the button and the puck leaving: the shot is
# settled at the commit and the blade drives the puck down its line until the
# ticks run out (State.RELEASE_SNAP). Losing the puck on the way calls it off.

# The most the wire carries (WorldStateCodec): 4 bits, 167 ms.
const MAX_TICKS: int = 15

# Ticks until the puck leaves.
var ticks_left: int = 0
var ticks_total: int = 0
var is_pass: bool = false
# The release settled at the commit, before the skater's motion joins it.
var direction: Vector3 = Vector3.ZERO
var push: float = 0.0
# The stick where the commit found it: world offsets from the skater, who stood
# at `body_from`.
var hand_from: Vector3 = Vector3.ZERO
var blade_from: Vector3 = Vector3.ZERO
var body_from: Vector3 = Vector3.ZERO


static func ticks_for(seconds: float) -> int:
	return clampi(roundi(seconds * float(Constants.PHYSICS_TICK)), 0, MAX_TICKS)


static func seconds_for(seconds: float) -> float:
	return float(ticks_for(seconds)) * Constants.TICK_DURATION


func start(ticks: int) -> void:
	ticks_left = ticks
	ticks_total = ticks


# How far the stick has moved from where it sits on a skater now at `body_at`:
# on along the shot line by its share of `push_m`, and back across it by
# whatever the body has drifted sideways, so the puck runs down the line it was
# aimed on however he is skating.
func travel(body_at: Vector3, push_m: float) -> Vector3:
	var line := Vector3(direction.x, 0.0, direction.z).normalized()
	var drift := Vector3(body_at.x - body_from.x, 0.0, body_at.z - body_from.z)
	return line * (_pushed(push_m) + drift.dot(line)) - drift


# How far the puck still has to go, from a body at `velocity`, until it leaves.
func left_to_go(velocity: Vector3, push_m: float) -> Vector3:
	var line := Vector3(direction.x, 0.0, direction.z).normalized()
	return line * (push_m - _pushed(push_m)
			+ velocity.dot(line) * float(ticks_left) * Constants.TICK_DURATION)


func _pushed(push_m: float) -> float:
	var u: float = 1.0 - float(ticks_left) / float(maxi(ticks_total, 1))
	return push_m * u * (0.5 + 0.5 * u)


func copy_from(other: ReleaseSnap) -> void:
	ticks_left = other.ticks_left
	ticks_total = other.ticks_total
	is_pass = other.is_pass
	direction = other.direction
	push = other.push
	hand_from = other.hand_from
	blade_from = other.blade_from
	body_from = other.body_from
