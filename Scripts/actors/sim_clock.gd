class_name SimClock
extends Object

# The wall clock with every pause taken out: it stands still from hold() to
# release() and carries on from where it stopped. Anything that measures
# gameplay time off the wall clock (the host's time base, a cooldown, a window)
# reads this, so a paused match costs it nothing.
#
# A plain static for the reason RenderClock is: it is read from every layer.
static var _held_us: int = 0
static var _hold_started_us: int = -1


static func ticks_usec() -> int:
	var raw: int = _hold_started_us if _hold_started_us >= 0 else Time.get_ticks_usec()
	return raw - _held_us


static func now_s() -> float:
	return ticks_usec() / 1000000.0


static func hold() -> void:
	if _hold_started_us < 0:
		_hold_started_us = Time.get_ticks_usec()


static func release() -> void:
	if _hold_started_us < 0:
		return
	_held_us += Time.get_ticks_usec() - _hold_started_us
	_hold_started_us = -1
