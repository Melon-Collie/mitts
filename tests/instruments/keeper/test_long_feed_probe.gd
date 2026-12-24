extends GutTest

# The long feed across the zone: a pass from one side of the blue line, or the
# far dot, to a receiver on the other dot or in the high slot, shot off the
# pass or caught and shot. The live keeper sets on the passer, reads the pass
# to the receiver (KeeperPlayRead.read_pass) and gets across; then the receiver
# fires a fan across the mouth at every loft. Per feed, pace and tier: how far
# his centre is off the receiver's angle line as the shot leaves, how fast he
# is still going, how far his body is still turned off the receiver, whether he
# has sunk into the low ready, and the goals of the fan's
# shots on net (one over the bar or wide counts as neither), by loft.
# LONG_FEED_TIER=0..2 plays one tier; LONG_FEED_TRACE=1 adds him every few
# ticks of the first feed.

const Harness := preload("res://tests/unit/ai/real_goalie_shot_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const GOAL_Z: float = -GameRules.GOAL_LINE_Z
const AIMS: int = 13
const MAX_AIM: float = 0.8
const LOFTS: Array[int] = [ShotMechanics.ELEVATION_FLAT, ShotMechanics.ELEVATION_LOW,
		ShotMechanics.ELEVATION_MID, ShotMechanics.ELEVATION_HIGH]
const DOT_OUT: float = GameRules.GOAL_LINE_Z - GameRules.ICING_FACEOFF_DOT_Z
const DOT_X: float = GameRules.END_ZONE_FACEOFF_DOT_X
# Across, and out from the goal line: passer, receiver.
const FEEDS: Array = [
	["set on R dot", Vector2(DOT_X, DOT_OUT), Vector2(DOT_X, DOT_OUT)],
	["L point > R dot", Vector2(-6.0, 16.5), Vector2(DOT_X, DOT_OUT)],
	["L dot > R dot", Vector2(-DOT_X, DOT_OUT), Vector2(DOT_X, DOT_OUT)],
	["L half wall > slot", Vector2(-10.0, 9.0), Vector2(1.5, 7.0)],
	["L point > R circle", Vector2(-6.0, 16.5), Vector2(4.5, 7.5)],
]
const PASSES_M_S: Array[float] = [14.0, 20.0, 26.0]
const SHOT_M_S: float = 32.0
const CATCH_S: float = 0.3
# How long a one-timer holds the puck before it goes (the skater's retention).
const RETAINED_S: float = 0.11
const TIERS: Array[int] = [GoalieSkillProfile.Difficulty.EASY, GoalieSkillProfile.Difficulty.NORMAL,
		GoalieSkillProfile.Difficulty.HARD]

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


static func _ice(v: Vector2) -> Vector3:
	return Vector3(v.x, 0.0, GOAL_Z + v.y)


func _tick() -> void:
	_ctrl._view.invalidate()
	_ctrl._physics_process(DT)


# Him set on the passer, the pass to the receiver, and `hold` seconds of it on
# his stick; what he looks like as the shot is about to leave.
func _stage(feed: Array, pace: float, hold: float, tier: int, trace: bool) -> void:
	var from: Vector3 = _ice(feed[1])
	var to: Vector3 = _ice(feed[2])
	_ctrl.apply_skill_profile(GoalieSkillProfile.for_difficulty(tier))
	_ctrl.reset_to_crease()
	_ctrl._view.invalidate()
	_shooter.current_shot_state = SkaterStateMachine.State.SKATING_WITHOUT_PUCK
	_h.settle_ready(from)
	for _i: int in 60:
		_puck.global_position = from
		_puck.linear_velocity = Vector3.ZERO
		_tick()
	_puck.clear_carrier()
	_shooter.global_position = to
	_shooter.velocity = Vector3.ZERO
	if hold <= RETAINED_S:
		_shooter.current_shot_state = SkaterStateMachine.State.SLAPPER_CHARGE_WITHOUT_PUCK
	var vel: Vector3 = (to - from).normalized() * pace
	var ticks: int = int(from.distance_to(to) / pace / DT)
	for i: int in ticks:
		_puck.global_position = from + vel * DT * (i + 1)
		_puck.linear_velocity = vel
		_tick()
		if trace and i % 4 == 0:
			gut.p("   t %.2f %s" % [(i + 1) * DT, _him(to)])
	if hold > 0.0:
		_puck.set_carrier(_shooter)
		_puck.linear_velocity = Vector3.ZERO
		for i: int in int(hold / DT):
			_puck.global_position = to
			_tick()
			if trace and i % 4 == 0:
				gut.p("   held %.2f %s" % [(i + 1) * DT, _him(to)])
		_puck.clear_carrier()


func _off_m(at: Vector3) -> float:
	var shot: Vector3 = _ctrl._net.affine_inverse() * at
	return absf(Vector2(shot.x, shot.z).normalized().cross(Vector2(_ctrl.motor.x, _ctrl.motor.z)))


func _him(at: Vector3) -> String:
	var shot: Vector3 = _ctrl._net.affine_inverse() * at
	var m: KeeperMotor = _ctrl.motor
	var turn: float = KeeperPositioning.facing(Vector2(m.x, m.z), Vector2(shot.x, shot.z))
	return "at %+.2f %+.2f off %.2f m | %.1f m/s | turned off %3.0f deg | sunk %.1f" % [m.x, m.z, _off_m(at),
			m.moving().length(), rad_to_deg(absf(angle_difference(m.yaw + m.lead, turn))), m.low_ready.share]


func _goals(feed: Array, pace: float, hold: float, tier: int) -> String:
	var per: PackedStringArray = []
	var all: int = 0
	var on_net: int = 0
	var him: String = ""
	for loft: int in LOFTS:
		var goals: int = 0
		var on: int = 0
		for i: int in AIMS:
			_stage(feed, pace, hold, tier, false)
			var at: Vector3 = _ice(feed[2])
			if him == "":
				him = _him(at)
			var aim := Vector3(lerpf(-MAX_AIM, MAX_AIM, float(i) / float(AIMS - 1)), 0.0, GOAL_Z)
			var o: int = _h.fire_at(at, aim, loft, SHOT_M_S, 0.0)
			goals += 1 if o == Harness.GOAL else 0
			on += 1 if o == Harness.GOAL or o == Harness.SAVE else 0
		per.append("%d/%d" % [goals, on])
		all += goals
		on_net += on
	return "%2d of %d (%s) | %s" % [all, on_net, " ".join(per), him]


func test_report() -> void:
	var one: String = OS.get_environment("LONG_FEED_TIER")
	var trace: bool = OS.get_environment("LONG_FEED_TRACE") == "1"
	for tier: int in TIERS:
		if one != "" and int(one) != tier:
			continue
		if trace:
			_stage(FEEDS[1], 20.0, RETAINED_S, tier, true)
		gut.p("%s: goals of shots on net (flat low mid high)" % GoalieSkillProfile.Difficulty.keys()[tier])
		for feed: Array in FEEDS:
			for pace: float in PASSES_M_S:
				if feed[1] != feed[2]:
					gut.p("  %-19s %2.0f m/s one-timer %s" % [feed[0], pace, _goals(feed, pace, RETAINED_S, tier)])
			gut.p("  %-19s %2.0f m/s caught    %s" % [feed[0], 20.0, _goals(feed, 20.0, CATCH_S, tier)])
	assert_true(true)
