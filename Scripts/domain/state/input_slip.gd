class_name InputSlip
extends RefCounted

# Whether a client's input queue on the host has settled behind its stamps. One
# input is made and one played a tick, so a queue that falls behind stays there
# until two are played in one.

# An input plays on the first tick at or past its stamp, so a queue that keeps up
# is anywhere up to one tick behind; the rest keeps a phase near the edge from
# missing a tick and catching it up in turn.
const SLIPPED_TICKS: float = 1.25
# Held this long, it is where the queue sits and not one burst.
const HOLD_S: float = 0.5

var _tick_s: float = 0.0
var _behind: int = 0


func _init(tick_s: float) -> void:
	_tick_s = tick_s


func note_played(overdue_s: float, allowed_s: float = 0.0) -> void:
	_behind = _behind + 1 if overdue_s > SLIPPED_TICKS * _tick_s + allowed_s else 0


# A tick with no input to play, or one that caught up.
func reset() -> void:
	_behind = 0


func wants_catch_up() -> bool:
	return float(_behind) * _tick_s >= HOLD_S
