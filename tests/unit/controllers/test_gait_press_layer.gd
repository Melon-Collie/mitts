extends GutTest

# The press reads (GaitPressLayer) from replicated state: touching another body,
# the one committed and skating into him leans into him and sets a lunge; the one
# braking sits deeper than his stance and leans back into the push. Skating away
# from him, or nobody touching, is no press. A body out of it, skating off a man
# who leans on him, is held: he strains the way he skates, on his own legs.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION

var _skater: Skater = null
var _other: Skater = null
var _controller: SkaterController = null
var _coord: SkaterSkatingCoordinator = null


func before_each() -> void:
	_skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(_skater)
	_skater.set_physics_process(false)
	_skater.set_process(false)
	_other = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(_other)
	_other.set_physics_process(false)
	_other.set_process(false)
	_controller = SkaterController.new()
	autofree(_controller)
	_coord = SkaterSkatingCoordinator.new()
	_coord.setup(_skater, SkaterStateMachine.new(), _controller)
	_skater.set_facing(Vector2(0.0, -1.0))
	var both: Array = [_skater, _other]
	_skater.set_skater_collision_provider(func() -> Array: return both)
	_skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)


# The other body touching ours, `along` (unit XZ) from us, or far off.
func _place_other(along: Vector3, touching: bool = true) -> void:
	var gap: float = _skater.collision_radius() + _other.collision_radius()
	_other.global_position = _skater.global_position + along * (gap if touching else gap + 3.0)


func _settle() -> void:
	for _i: int in 90:
		_coord.apply(DT)


# The crouch over a further second: the stride bobs it, so one tick's reads
# the stroke's phase.
func _mean_drop() -> float:
	var sum: float = 0.0
	for _i: int in 90:
		_coord.apply(DT)
		sum += _coord.crouch_drop
	return sum / 90.0


func test_a_driver_leans_into_the_man() -> void:
	_skater.hit_committed = true
	_skater.move_intent = Vector2(0.0, -1.0)
	_place_other(Vector3(0.0, 0.0, -1.0), false)
	_settle()
	var committed_only: float = _coord.trunk_pitch_add
	_place_other(Vector3(0.0, 0.0, -1.0))
	_settle()
	assert_eq(_coord._press._role, GaitPressLayer.Role.DRIVE)
	assert_lt(_coord.trunk_pitch_add, committed_only - deg_to_rad(_controller.press_drive_lean_deg) * 0.9,
			"folded forward into the man by the drive's lean")


func test_skating_away_is_no_press() -> void:
	_skater.hit_committed = true
	_skater.move_intent = Vector2(0.0, 1.0)
	_place_other(Vector3(0.0, 0.0, -1.0))
	_settle()
	assert_true(_coord._press.is_quiet())


func test_dug_in_he_sits_deeper_and_leans_back_into_the_push() -> void:
	_skater.hit_committed = true
	_skater.brake_intent = true
	_place_other(Vector3(0.0, 0.0, 1.0), false)
	_settle()
	var commit_drop: float = _coord.crouch_drop
	var commit_pitch: float = _coord.trunk_pitch_add
	_place_other(Vector3(0.0, 0.0, 1.0))
	_settle()
	assert_eq(_coord._press._role, GaitPressLayer.Role.ANCHOR)
	assert_gt(_coord.crouch_drop, commit_drop, "sat deeper than the commit alone")
	assert_gt(_coord.trunk_pitch_add, commit_pitch + deg_to_rad(_controller.press_anchor_lean_deg) * 0.9,
			"leaning back toward the man pushing him")


func test_braking_without_the_button_is_no_dig_in() -> void:
	_skater.brake_intent = true
	_place_other(Vector3(0.0, 0.0, 1.0))
	_settle()
	assert_true(_coord._press.is_quiet())


# The other body behind us (+z), engaged and skating into us.
func _leaned_on() -> void:
	_other.hit_committed = true
	_other.move_intent = Vector2(0.0, -1.0)
	_place_other(Vector3(0.0, 0.0, 1.0))


func test_a_held_man_strains_the_way_he_skates() -> void:
	_skater.move_intent = Vector2(0.0, -1.0)
	_place_other(Vector3(0.0, 0.0, 1.0))
	_settle()
	var free_pitch: float = _coord.trunk_pitch_add
	var free_drop: float = _mean_drop()
	_leaned_on()
	_settle()
	assert_eq(_coord._press._role, GaitPressLayer.Role.HELD)
	assert_lt(_coord.trunk_pitch_add, free_pitch - deg_to_rad(_controller.press_held_lean_deg) * 0.9,
			"folded the way he skates by the held lean")
	assert_gt(_mean_drop(), free_drop, "and sat lower")
	assert_eq(_coord._press.stride_hold(), 0.0, "his legs are still his own")


func test_nobody_is_held_by_a_man_who_does_not_lean_on_him() -> void:
	_skater.move_intent = Vector2(0.0, -1.0)
	_leaned_on()
	_other.hit_committed = false
	_settle()
	assert_true(_coord._press.is_quiet(), "skating into him without the button")
	_leaned_on()
	_other.brake_intent = true
	_settle()
	assert_true(_coord._press.is_quiet(), "set, he leans on nobody")
	_leaned_on()
	_other.move_intent = Vector2(1.0, 0.0)
	_settle()
	assert_true(_coord._press.is_quiet(), "skating past him")


func test_a_man_going_nowhere_or_engaged_himself_is_not_held() -> void:
	_leaned_on()
	_settle()
	assert_true(_coord._press.is_quiet(), "standing, he is only pushed")
	_skater.hit_committed = true
	_skater.move_intent = Vector2(1.0, 0.0)
	_settle()
	assert_true(_coord._press.is_quiet(), "engaged, he is in the press and out of the hold")
