extends GutTest

# A rebound of his own put back by a man in front: the live keeper down in the
# butterfly after a save, the puck lying loose at a spot in front of him, an
# opponent skating to it from a way off and shooting it as he gets there. Per
# spot and how long the man takes, on Normal and Hard: how far up he is as the
# shot leaves (his rest, and whether he rises), and the goals of a fan at
# every loft, along the ice and lofted low / mid and high. With nobody coming he should be up.
# PUT_BACK_TIER=1..2 plays one tier.

const Harness := preload("res://tests/unit/ai/real_goalie_shot_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const GOAL_Z: float = -GameRules.GOAL_LINE_Z
const AIMS: int = 9
const MAX_AIM: float = 0.75
const SHOT_M_S: float = 22.0
const SKATES_M_S: float = 6.0
const SPOTS: Array[Vector2] = [Vector2(0.0, 2.8), Vector2(1.2, 2.6), Vector2(0.0, 3.6), Vector2(-1.6, 3.4), Vector2(0.0, 5.0)]
const ARRIVES_S: Array[float] = [0.2, 0.35, 0.5, 0.7, 1.2]
const HELD_S: float = 0.35
const TIERS: Array[int] = [GoalieSkillProfile.Difficulty.NORMAL, GoalieSkillProfile.Difficulty.HARD]

var _goalie: Goalie = null
var _puck: Puck = null
var _shooter: Skater = null
var _ctrl: KeeperController = null
var _h: RefCounted = null


func before_each() -> void:
	_goalie = load("res://Scenes/Goalie.tscn").instantiate() as Goalie
	_puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	_shooter = load("res://Scenes/Skater.tscn").instantiate() as Skater
	_ctrl = KeeperController.new()
	for n: Node in [_goalie, _puck, _shooter, _ctrl]:
		add_child_autofree(n)
	_h = Harness.new()
	_h.setup(_goalie, _puck, _ctrl, _shooter)
	_ctrl.set_skater_getter(func() -> Array: return [_shooter])


# Down square to `spot` at his depth for it, just let go of a save, the puck
# loose there; then `arrives` seconds of the man skating onto it from out front.
func _stage(spot: Vector2, arrives: float, tier: int) -> void:
	var at := Vector3(spot.x, 0.0, GOAL_Z + spot.y)
	_ctrl.apply_skill_profile(GoalieSkillProfile.for_difficulty(tier))
	_ctrl.reset_to_crease()
	_ctrl._view.invalidate()
	_shooter.current_shot_state = SkaterStateMachine.State.SKATING_WITHOUT_PUCK
	_h.settle_ready(at)
	_puck.clear_carrier()
	_puck.global_position = at
	_puck.linear_velocity = Vector3.ZERO
	var out := Vector3(spot.x, 0.0, spot.y).normalized()
	var stick: float = GameRules.DEFAULT_STICK_LENGTH_M
	_ctrl.motor.save(KeeperSaveMove.Low.BUTTERFLY, 1.0)
	# Held in it until his read has the puck loose, as after a shot.
	_shooter.global_position = at + out * (stick + SKATES_M_S * arrives)
	for _i: int in int(HELD_S / DT):
		_puck.global_position = at
		_puck.linear_velocity = Vector3.ZERO
		_ctrl._view.invalidate()
		_ctrl._physics_process(DT)
	_ctrl.motor.end_save()
	for i: int in int(arrives / DT):
		_shooter.global_position = at + out * (stick + SKATES_M_S * (arrives - (i + 1) * DT))
		_shooter.velocity = -out * SKATES_M_S
		_puck.global_position = at
		_puck.linear_velocity = Vector3.ZERO
		_ctrl._view.invalidate()
		_ctrl._physics_process(DT)


func _him() -> String:
	var m: KeeperMotor = _ctrl.motor
	if m._mover == KeeperMotor.Mover.DROP:
		return "rising %2.0f%%" % (100.0 * (1.0 - m.drop.down))
	return "down" if _ctrl.is_butterfly() else "up"


func _cell(spot: Vector2, arrives: float, tier: int) -> String:
	var low: int = 0
	var high: int = 0
	var him: String = ""
	for loft: int in [ShotMechanics.ELEVATION_FLAT, ShotMechanics.ELEVATION_LOW,
			ShotMechanics.ELEVATION_MID, ShotMechanics.ELEVATION_HIGH]:
		for i: int in AIMS:
			_stage(spot, arrives, tier)
			him = _him()
			var aim := Vector3(lerpf(-MAX_AIM, MAX_AIM, float(i) / float(AIMS - 1)), 0.0, GOAL_Z)
			if _h.fire_at(Vector3(spot.x, 0.0, GOAL_Z + spot.y), aim, loft, SHOT_M_S, 0.0) == Harness.GOAL:
				if loft <= ShotMechanics.ELEVATION_LOW:
					low += 1
				else:
					high += 1
	return "%2d/%2d %-10s" % [low, high, him]


func test_report() -> void:
	var one: String = OS.get_environment("PUT_BACK_TIER")
	for tier: int in TIERS:
		if one != "" and int(one) != tier:
			continue
		gut.p("%s, goals of %d low / as many high, by when he gets there: %s" % [GoalieSkillProfile.Difficulty.keys()[tier], 2 * AIMS,
				" ".join(ARRIVES_S.map(func(s: float) -> String: return "%.2f s          " % s))])
		for spot: Vector2 in SPOTS:
			gut.p("  puck %+.1f across %.1f out | %s" % [spot.x, spot.y,
					" | ".join(ARRIVES_S.map(func(s: float) -> String: return _cell(spot, s, tier)))])
	assert_true(true)
