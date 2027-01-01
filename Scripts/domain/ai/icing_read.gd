class_name AIIcingRead
extends RefCounted

# NHL hybrid icing (IcingRace) as a bot reads a release before it makes it: the
# puck leaves our half, crosses their goal line before anybody plays it, and
# their side wins the race for it. Callers walk the puck's path and know who
# touches it when; this reads the rule off those.

# A faceoff is a coin flip for the puck: the share of their possession of the
# dot an icing hands over.
const FACEOFF_LOSS_SHARE: float = 0.5


# When the puck walked on `path` from `origin` (its position every `step_dt` from
# the release) first crosses the goal line at the end `attack_z` attacks (its
# sign). INF when it does not within the walk.
static func crossing_s(path: Array[Vector3], step_dt: float, attack_z: float,
		origin: Vector3) -> float:
	var before: float = origin.z * attack_z
	for i: int in path.size():
		var depth: float = path[i].z * attack_z
		if depth > GameRules.GOAL_LINE_Z:
			var share: float = 0.0 if before >= GameRules.GOAL_LINE_Z \
					else (GameRules.GOAL_LINE_Z - before) / (depth - before)
			return (float(i) + share) * step_dt
		before = depth
	return INF


# Whether a release from `origin_z` toward the end `attack_z` attacks, crossing
# their goal line at `crossed_s` and first played at `touched_s`, is iced: from
# our half, across untouched, and our side not on the puck (`ours_meet_s`) ahead
# of theirs (`theirs_meet_s`) by the referee's clear margin.
static func ices(origin_z: float, attack_z: float, crossed_s: float, touched_s: float,
		ours_meet_s: float, theirs_meet_s: float) -> bool:
	if not InfractionRules.behind_red_line(origin_z, attack_z):
		return false
	if crossed_s >= touched_s:
		return false
	return InfractionRules.judge_icing_race(ours_meet_s, theirs_meet_s) \
			== InfractionRules.IcingCall.ICING


# Where the faceoff for `team_id`'s icing is taken: its own end's dot on the
# release's side.
static func faceoff_spot(team_id: int, release_x: float) -> Vector3:
	var dot: Vector2 = GameRules.icing_faceoff_dot(team_id, release_x)
	return Vector3(dot.x, 0.0, dot.y)
