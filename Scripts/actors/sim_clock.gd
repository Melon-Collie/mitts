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
static var _last_hold_reading_us: int = -1
# The reading once drive() has taken the clock off the wall, -1 while it
# follows the wall.
static var _driven_us: int = -1


static func ticks_usec() -> int:
	if _driven_us >= 0:
		return _driven_us
	var raw: int = _hold_started_us if _hold_started_us >= 0 else Time.get_ticks_usec()
	return raw - _held_us


static func now_s() -> float:
	return ticks_usec() / 1000000.0


static func is_held() -> bool:
	return _hold_started_us >= 0


# What the clock read at its most recent hold; -1 before the first. A stamp
# taken off this clock at or before it was taken before that pause ended.
static func last_hold_usec() -> int:
	return _last_hold_reading_us


static func hold() -> void:
	if _hold_started_us < 0:
		_hold_started_us = Time.get_ticks_usec()
		_last_hold_reading_us = _driven_us if _driven_us >= 0 else _hold_started_us - _held_us


static func release() -> void:
	if _hold_started_us < 0:
		return
	_held_us += Time.get_ticks_usec() - _hold_started_us
	_hold_started_us = -1


# Takes the clock off the wall: from here it reads what it read now and moves
# only by advance(). For a sim stepped by something other than real time, whose
# ticks cost more or less wall time than they simulate (a headless match run a
# command at a time, or faster than real time).
static func drive() -> void:
	if _driven_us < 0:
		_driven_us = ticks_usec()


static func is_driven() -> bool:
	return _driven_us >= 0


# Moves a driven clock on by `usec`; a held one stands still, as it does on the
# wall, and one following the wall is not this function's to move.
static func advance(usec: int) -> void:
	if _driven_us >= 0 and _hold_started_us < 0:
		_driven_us += usec


# Back onto the wall, carrying on from the driven reading.
static func follow_wall() -> void:
	if _driven_us < 0:
		return
	var from: int = _hold_started_us if _hold_started_us >= 0 else Time.get_ticks_usec()
	_held_us = from - _driven_us
	_driven_us = -1
