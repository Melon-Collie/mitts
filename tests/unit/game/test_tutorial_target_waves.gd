extends GutTest

# Pick Your Spot's waves can be cleared from where they stand the player: the
# loft each one asks for reaches its targets, on every blade.

const Manager: GDScript = preload("res://Scripts/game/tutorial_manager.gd")
# A hard wrister and the hardest one, m/s.
const PACES: Array[float] = [28.0, GameRules.DEFAULT_WRISTER_POWER_MAX_M_S]

var _manager: Node = null


func before_each() -> void:
	_manager = autofree(Manager.new(TutorialRegistry.SHOOTING_ID))
	var steps: Array[int] = TutorialRegistry.get_step_ids(TutorialRegistry.SHOOTING_ID)
	_manager.set("_step_ids", steps)
	_manager.set("_step_index", steps.find(TutorialRegistry.STEP_SHOOT_TARGETS))


# Height at the goal line of a puck shot from the slot, staged ahead of the player.
func _height_at_net(loft_tan: float, speed: float) -> float:
	var run: float = GameRules.SLOT_DIST_M - Manager._STAGE_PUCK_AHEAD
	return Manager._ICE_Y + run * loft_tan \
			- GameRules.GRAVITY_M_S2 * run * run * (1.0 + loft_tan * loft_tan) \
			/ (2.0 * speed * speed)


func test_the_last_wave_coaches_high() -> void:
	_manager.set("_targets_phase", Manager._TARGETS_LAST_WAVE)
	assert_eq(_manager.call("_expected_elevation"), ShotMechanics.ELEVATION_HIGH)


# The Shot Accuracy drill shoots from the same spot at the same net.
func test_the_accuracy_drill_calls_the_same_targets() -> void:
	for target: Vector2 in Manager._LOW_TARGETS + Manager._HIGH_TARGETS:
		assert_has(AccuracyDrillRules.TARGET_POSITIONS, target)
	assert_eq(AccuracyDrillRules.HIT_RADIUS, Manager._TARGET_RADIUS)


func test_high_from_the_slot_reaches_the_top_corners_on_every_blade() -> void:
	for curve: int in [PlayerAttributes.CURVE_CLOSED, PlayerAttributes.CURVE_BALANCED,
			PlayerAttributes.CURVE_OPEN]:
		var tan_high: float = PlayerAttributes.new(73, 201, 1, curve, 1, 1).curve_loft_tan_high()
		for pace: float in PACES:
			for target: Vector2 in Manager._HIGH_TARGETS:
				assert_almost_eq(_height_at_net(tan_high, pace), target.y, Manager._TARGET_RADIUS,
						"curve %d at %.0f m/s" % [curve, pace])
