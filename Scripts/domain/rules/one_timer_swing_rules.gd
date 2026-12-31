class_name OneTimerSwingRules
extends RefCounted

# When a one-timer's swing meets its feed. Everything is world XZ, and
# `feed` is the puck's velocity in the shooter's frame, so a shooter gliding
# onto the pass and one standing for it read alike.

# A puck slower than this in the shooter's frame (m/s) is not arriving: it is
# struck where it lies.
const STILL_M_S: float = 0.5


# Seconds until the puck is nearest `spot`, negative once it is past it.
static func time_to_spot(spot: Vector2, puck: Vector2, feed: Vector2) -> float:
	var speed_sq: float = feed.length_squared()
	if speed_sq < STILL_M_S * STILL_M_S:
		return 0.0
	return (spot - puck).dot(feed) / speed_sq


# Whether a swing let go now meets the puck. A puck on its way has to come within
# `radius` of the spot inside `early_s`; one already through has to have passed
# within `radius` and still lie within `reach` of the spot, where the stick can
# get back to it. The slack is all along the puck's line: a feed that passes wide
# is missed however well it is timed, and a slapshot comes down to the ice, so
# one in the air is swung under.
static func meets(spot: Vector2, puck: Vector2, feed: Vector2, airborne: bool,
		radius: float, reach: float, early_s: float) -> bool:
	if not PuckReceptionRules.blade_can_interact(false, airborne):
		return false
	var t: float = time_to_spot(spot, puck, feed)
	if spot.distance_to(puck + feed * minf(t, early_s)) > radius:
		return false
	return t >= 0.0 or spot.distance_to(puck) <= reach


# How far off the spot's centre the puck is struck, for the power it costs:
# never less than its line misses by, and otherwise where it lies, less the
# `slack_s` of its own travel no timing could have saved.
static func off_centre(spot: Vector2, puck: Vector2, feed: Vector2, slack_s: float) -> float:
	var miss: float = spot.distance_to(puck + feed * time_to_spot(spot, puck, feed))
	return maxf(miss, spot.distance_to(puck) - feed.length() * slack_s)
