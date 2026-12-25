class_name WarmupRules
## The pregame skate: each team circles its own half in one long loop, spaced
## evenly round it. Positions and velocities are on the ice (x, z).

const _CENTER_Z: float = 13.5
const _HALF_WIDTH: float = 8.6
const _HALF_LENGTH: float = 8.8
# How far up the loop a skater steers for.
const _LOOK_AHEAD_M: float = 4.0
const _PACE_M_S: float = 5.6
# Off his place in the spacing, a skater hurries or eases by this much a radian.
const _CATCH_UP_M_S: float = 2.2
const _PACE_MIN_M_S: float = 3.6
const _PACE_MAX_M_S: float = 7.2
# Short of the velocity he wants by this much, he skates flat out for it.
const _FULL_STICK_M_S: float = 1.5
const _EASE_OFF_MAX: float = 0.35
# One he is catching is passed this wide, from this far back.
const _PASS_WITHIN_M: float = 5.0
const _PASS_WIDE_M: float = 3.0
# Seconds round the loop at the pace (its mean radius is close enough).
const _LAP_S: float = TAU * (_HALF_WIDTH + _HALF_LENGTH) * 0.5 / _PACE_M_S


static func _center(team_id: int) -> Vector2:
	return Vector2(0.0, _CENTER_Z if team_id == 0 else -_CENTER_Z)


# The spot on a team's loop at `angle`, `lane` metres outside its line.
static func loop_point(team_id: int, angle: float, lane: float) -> Vector2:
	return _center(team_id) + Vector2(cos(angle) * (_HALF_WIDTH + lane),
			sin(angle) * (_HALF_LENGTH + lane))


static func angle_at(team_id: int, at: Vector2) -> float:
	var off: Vector2 = at - _center(team_id)
	return atan2(off.y / _HALF_LENGTH, off.x / _HALF_WIDTH)


# Where the `index`th of `count` belongs `time_s` after the team's first man was at
# `start_angle`. Each follows the one before him.
static func place(start_angle: float, time_s: float, index: int, count: int) -> float:
	return start_angle + TAU * (time_s / _LAP_S - float(index) / float(maxi(count, 1)))


# How far out of his lane a skater swings for one at `other`: the side of him he is
# already on, and only when it is ahead and close.
static func swing_wide(team_id: int, at: Vector2, velocity: Vector2, other: Vector2) -> float:
	var gap: Vector2 = other - at
	var distance: float = gap.length()
	if distance > _PASS_WITHIN_M or gap.dot(velocity) <= 0.0:
		return 0.0
	var center: Vector2 = _center(team_id)
	var side: float = -1.0 if at.distance_to(center) < other.distance_to(center) else 1.0
	return side * _PASS_WIDE_M * (1.0 - distance / _PASS_WITHIN_M)


# The stick: whatever turns the velocity he has into the one he wants, toward the
# loop ahead at his pace. Easing off is mostly a glide, never a stop.
static func move_for(team_id: int, at: Vector2, velocity: Vector2, lane: float,
		belongs_at: float) -> Vector2:
	var angle: float = angle_at(team_id, at)
	var behind: float = angle_difference(angle, belongs_at)
	var pace: float = clampf(_PACE_M_S + behind * _CATCH_UP_M_S, _PACE_MIN_M_S, _PACE_MAX_M_S)
	var ahead: float = _LOOK_AHEAD_M / _HALF_LENGTH
	var wanted: Vector2 = (loop_point(team_id, angle + ahead, lane) - at).normalized() * pace
	var short_by: Vector2 = (wanted - velocity) / _FULL_STICK_M_S
	var travel: Vector2 = velocity.normalized()
	var against: float = short_by.dot(travel)
	if against < -_EASE_OFF_MAX:
		short_by -= travel * (against + _EASE_OFF_MAX)
	return short_by.limit_length(1.0)
