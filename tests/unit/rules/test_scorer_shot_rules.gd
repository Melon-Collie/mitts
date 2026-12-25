extends GutTest

# Where the goal close-up stands: in front of the scorer, inside the boards,
# with nobody and no net between.

const NOBODY: PackedVector2Array = []


func test_open_ice_shows_his_face() -> void:
	var facing := Vector2(0.0, 1.0)
	var dir: Vector2 = ScorerShotRules.camera_direction(Vector2(0.0, 10.0), facing, NOBODY)
	assert_almost_eq(dir.length(), 1.0, 0.001)
	assert_gt(dir.dot(facing), 0.7, "a three-quarter front view")
	assert_almost_eq(ScorerShotRules.camera_at(Vector2(0.0, 10.0), dir).distance_to(Vector2(0.0, 10.0)),
			ScorerShotRules.DISTANCE_M, 0.001)


func test_facing_the_boards_he_is_shot_from_the_open_side() -> void:
	var scorer := Vector2(GameRules.INNER_HALF_WIDTH - 0.6, 5.0)
	var dir: Vector2 = ScorerShotRules.camera_direction(scorer, Vector2(1.0, 0.0), NOBODY)
	assert_gt(ScorerShotRules.camera_at(scorer, dir).distance_to(scorer), ScorerShotRules.MIN_DISTANCE_M)


func test_the_camera_never_leaves_the_ice() -> void:
	for x: float in [-12.0, -6.0, 0.0, 6.0, 12.0]:
		for z: float in [-26.0, -15.0, 0.0, 15.0, 26.0]:
			for step: int in 8:
				var scorer: Vector2 = GameRules.clamp_to_rink_inner(Vector2(x, z), 0.4)
				var dir: Vector2 = ScorerShotRules.camera_direction(
						scorer, Vector2.from_angle(step * TAU / 8.0), NOBODY)
				var camera: Vector2 = ScorerShotRules.camera_at(scorer, dir)
				assert_gt(GameRules.distance_to_rink_inner(camera), 0.3,
						"scorer %s facing step %d" % [scorer, step])
				assert_gt(camera.distance_to(scorer), ScorerShotRules.MIN_DISTANCE_M,
						"room for the lens: scorer %s facing step %d" % [scorer, step])


func test_a_body_in_the_way_moves_the_camera() -> void:
	var scorer := Vector2(0.0, 10.0)
	var facing := Vector2(0.0, 1.0)
	var clear: Vector2 = ScorerShotRules.camera_direction(scorer, facing, NOBODY)
	var others := PackedVector2Array([scorer + clear * 2.0])
	var moved: Vector2 = ScorerShotRules.camera_direction(scorer, facing, others)
	assert_gt(rad_to_deg(absf(clear.angle_to(moved))), 15.0)
	assert_gt(moved.dot(facing), 0.0, "and still sees his face")


func test_a_body_behind_him_does_not() -> void:
	var scorer := Vector2(0.0, 10.0)
	var facing := Vector2(0.0, 1.0)
	var clear: Vector2 = ScorerShotRules.camera_direction(scorer, facing, NOBODY)
	assert_eq(ScorerShotRules.camera_direction(scorer, facing,
			PackedVector2Array([scorer - clear])), clear)


func test_a_scorer_at_the_crease_is_not_shot_through_the_net() -> void:
	for end: float in [-1.0, 1.0]:
		var scorer := Vector2(0.0, end * (GameRules.GOAL_LINE_Z - 1.0))
		var dir: Vector2 = ScorerShotRules.camera_direction(scorer, Vector2(0.0, end), NOBODY)
		var camera: Vector2 = ScorerShotRules.camera_at(scorer, dir)
		var at: Vector2 = scorer
		while at != camera:
			var depth: float = absf(at.y) - GameRules.GOAL_LINE_Z
			assert_false(absf(at.x) < GameRules.NET_BACK_HALF_WIDTH
					and depth > 0.0 and depth < GameRules.NET_DEPTH, "through the net at %s" % at)
			at = at.move_toward(camera, 0.1)
