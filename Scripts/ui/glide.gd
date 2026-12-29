class_name Glide
extends RefCounted

# Eases from one moving target to another without trailing either: only the gap
# left when the target changes hands is smoothed away (critically damped), so
# once settled it sits exactly on a target however fast that moves.

var _rate: float = 0.0
var _gap := Vector3.ZERO
var _gap_speed := Vector3.ZERO


# `rate` in 1/s: the gap is all but closed after 5 / rate seconds.
func _init(rate: float) -> void:
	_rate = rate


# The target moves over by `jump` this instant.
func hand_over(jump: Vector3) -> void:
	_gap -= jump


# How far off the target it still is, `delta` on from the last call.
func step(delta: float) -> Vector3:
	var push: Vector3 = (_gap_speed + _rate * _gap) * delta
	var decay: float = exp(-_rate * delta)
	_gap = (_gap + push) * decay
	_gap_speed = (_gap_speed - _rate * push) * decay
	return _gap


func settle() -> void:
	_gap = Vector3.ZERO
	_gap_speed = Vector3.ZERO
