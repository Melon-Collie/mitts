class_name KeeperDrift
extends RefCounted

# What is left of the speed he dropped with, still sliding him over the ice on
# his pads whatever his knees are doing. It carries him as far along its way as
# he wants to go: no shorter than his edge stops him in, and no further than the
# pads' friction lets him slide. Pure, in the stances' frame (KeeperSlide).

# The pads' friction on the ice, and that with his edge dug in (m/s²).
var friction: float = 1.0
var brake: float = 1.0

var velocity := Vector2.ZERO
# How far it still carries him.
var left: float = 0.0


func start(speed: Vector2) -> void:
	velocity = speed
	left = speed.length_squared() / (2.0 * friction)


func stop() -> void:
	velocity = Vector2.ZERO
	left = 0.0


# What takes him from `at` with `spot` where he wants to be.
func reach(at: Vector2, spot: Vector2) -> Vector2:
	var v: float = velocity.length()
	if v < 1e-4:
		return Vector2.ZERO
	var way: Vector2 = velocity / v
	return way * clampf((spot - at).dot(way), v * v / (2.0 * brake), v * v / (2.0 * friction))


# Set to run out where that leaves him; how far off that is.
func aim(at: Vector2, spot: Vector2) -> Vector2:
	var to: Vector2 = reach(at, spot)
	left = to.length()
	return to


# One tick of it: how far it moved him.
func step(dt: float) -> Vector2:
	var v: float = velocity.length()
	if v < 1e-4 or left < 1e-4:
		stop()
		return Vector2.ZERO
	var on: float = maxf(v - v * v / (2.0 * left) * dt, 0.0)
	var went: Vector2 = velocity / v * (0.5 * (v + on) * dt)
	left -= went.length()
	velocity *= on / v
	return went


# Where it comes to rest, from where he is.
func rest() -> Vector2:
	return velocity.normalized() * left


func wire(w: KeeperWire) -> void:
	velocity = w.v2_16(velocity, KeeperWire.SPEED)
	left = w.s16(left, KeeperWire.MM)
