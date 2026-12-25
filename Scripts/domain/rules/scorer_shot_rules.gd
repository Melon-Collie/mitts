class_name ScorerShotRules

# Where the goal close-up's camera stands: beside the scorer on the ice, off his
# front, on whichever side has the room and a clear view of him.

# How far off the camera stands with the whole sheet to itself, and the nearest
# it can be before the scorer fills the lens.
const DISTANCE_M: float = 4.2
const MIN_DISTANCE_M: float = 1.8
# Clear of the boards, so the lens never sits in the dasher.
const BOARDS_MARGIN_M: float = 0.5

# Angles off the scorer's facing, tried in order of preference: a three-quarter
# view of the face first, his back last.
const _ANGLES_DEG: Array[float] = [30.0, -30.0, 55.0, -55.0, 0.0, 85.0, -85.0,
		120.0, -120.0, 150.0, -150.0, 180.0]
# What each step down the list, each metre short of DISTANCE_M and each thing in
# the way costs, so one body in the way loses to any clear front view.
const _STEP_COST: float = 0.12
const _SHORT_COST_PER_M: float = 0.8
const _BLOCKED_COST: float = 1.5
# Half a skater's width across the view, and the net's footprint grown by it.
const _BODY_CLEAR_M: float = 0.6
const _NET_HALF_WIDTH_M: float = 1.3
const _NET_DEPTH_M: float = 1.4
const _SAMPLE_M: float = 0.3


# Unit direction (world XZ) from the scorer to the camera. `others` is every
# other body on the ice.
static func camera_direction(scorer: Vector2, facing: Vector2,
		others: PackedVector2Array) -> Vector2:
	var front: Vector2 = facing.normalized() if facing.length_squared() > 1e-6 else Vector2.DOWN
	var best: Vector2 = front
	var best_cost: float = INF
	for i: int in _ANGLES_DEG.size():
		var dir: Vector2 = front.rotated(deg_to_rad(_ANGLES_DEG[i]))
		var camera: Vector2 = camera_at(scorer, dir)
		var cost: float = i * _STEP_COST \
				+ (DISTANCE_M - scorer.distance_to(camera)) * _SHORT_COST_PER_M
		for other: Vector2 in others:
			if _in_the_way(scorer, camera, other):
				cost += _BLOCKED_COST
		if _through_net(scorer, camera):
			cost += _BLOCKED_COST * 2.0
		if cost < best_cost:
			best_cost = cost
			best = dir
	return best


# Where the camera stands along `dir`, slid along the boards where they are in
# its way. `reach` is the share of DISTANCE_M it stands off.
static func camera_at(scorer: Vector2, dir: Vector2, reach: float = 1.0) -> Vector2:
	return GameRules.clamp_to_rink_inner(scorer + dir * DISTANCE_M * reach, BOARDS_MARGIN_M)


static func _in_the_way(scorer: Vector2, camera: Vector2, body: Vector2) -> bool:
	# A body level with the scorer or behind him is company, not an obstruction.
	if (body - scorer).dot(camera - scorer) <= 0.0:
		return false
	return Geometry2D.get_closest_point_to_segment(body, scorer, camera) \
			.distance_to(body) < _BODY_CLEAR_M


static func _through_net(scorer: Vector2, camera: Vector2) -> bool:
	var distance: float = scorer.distance_to(camera)
	var along: float = 0.0
	while along <= distance:
		var at: Vector2 = scorer.move_toward(camera, along)
		var behind_line: float = absf(at.y) - GameRules.GOAL_LINE_Z
		if absf(at.x) < _NET_HALF_WIDTH_M and behind_line > 0.0 and behind_line < _NET_DEPTH_M:
			return true
		along += _SAMPLE_M
	return false
