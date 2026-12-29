extends GutTest

# A breakaway ends in a shot, skated in facing the net.
#
# A real bot carrier against the real keeper (KeeperController on Goalie.tscn,
# ticked off the bot's puck), alone or with a backchecker on his tail, from the
# red line and the blue line. Each run must release a shot inside the window,
# never lose the puck, and never turn to skate backward or pull up on the way in:
# a carry that cannot price a drive at the net brakes in the slot or cuts back
# toward it facing up the ice, and stands there.
#
# And the shot leaves before he is on the keeper: where each tier lets go, over
# a grid of starts, is pinned in test_where_the_tiers_let_go.

const Duel := preload("res://tests/unit/ai/duel_harness.gd")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const CARRIER := 1
const CHASER := 201
const WINDOW_S: float = 4.0

var _goalie: Node
var _puck: Node
var _shooter: Skater
var _ctrl: GoalieController


func before_each() -> void:
	_goalie = load("res://Scenes/Goalie.tscn").instantiate()
	_puck = load("res://Scenes/Puck.tscn").instantiate()
	_shooter = load("res://Scenes/Skater.tscn").instantiate() as Skater
	_ctrl = KeeperController.new()
	for n: Node in [_goalie, _puck, _shooter, _ctrl]:
		add_child_autofree(n)
	_shooter.set_physics_process(false)
	_shooter.set_process(false)
	_ctrl.setup(_goalie, _puck, -GameRules.GOAL_LINE_Z, true)
	_ctrl.reset_to_crease()


# Skates one breakaway; returns {shot, lost, backward_ticks, min_speed, release,
# start_speed}. `carrier` is his peer id, which seeds his hands' draws.
func _breakaway(start: Vector3, vel: Vector3, chaser_offset: Vector3,
		profile: BotSkillProfile = null, carrier: int = CARRIER) -> Dictionary:
	_ctrl.reset_to_crease()
	var duel := Duel.new()
	duel.add_skater(carrier, 0, start, profile, vel)
	if chaser_offset.is_finite():
		duel.add_skater(CHASER, 1, start + chaser_offset, null, vel)
	duel.start(carrier)
	_shooter.global_position = start
	_puck.set_carrier(_shooter)
	duel.goalie_provider = func(team_id: int, puck_pos: Vector3) -> Variant:
		if team_id != 1:
			return null
		_shooter.global_position = puck_pos
		# His drive is what the keeper retreats off: left at rest, he holds the
		# top of his crease and the carrier skates onto him.
		_shooter.velocity = duel._skater(carrier).vel
		_puck.global_position = puck_pos
		_ctrl._physics_process(DT)
		return _goalie.global_position
	var out := {"shot": false, "lost": false, "backward_ticks": 0, "release": Vector3.INF,
			"min_speed": INF, "start_speed": vel.length()}
	for _t: int in int(WINDOW_S / DT):
		var before: int = duel.releases.size()
		duel.step()
		var s: Object = duel._skater(carrier)
		if duel.releases.size() > before:
			out["shot"] = duel.releases[-1].get("decision", "") == "SHOOT"
			out["release"] = s.pos
			return out
		if duel.carrier_id != carrier:
			out["lost"] = true
			return out
		var v := Vector2(s.vel.x, s.vel.z)
		out["min_speed"] = minf(out["min_speed"], v.length())
		if v.length() > 1.0 and v.normalized().dot(s.facing) < -0.3:
			out["backward_ticks"] += 1
	return out


func _assert_finished(label: String, r: Dictionary) -> void:
	gut.p("%s: shot %s, lost %s, backward %d ticks, slowest %.1f m/s, release %s" % [
			label, r["shot"], r["lost"], r["backward_ticks"], r["min_speed"], r["release"]])
	assert_false(r["lost"], "%s: the carrier keeps the puck to the shot" % label)
	assert_true(r["shot"], "%s: the breakaway ends in a shot inside %.0f s" % [label, WINDOW_S])
	assert_eq(r["backward_ticks"], 0, "%s: he never turns to skate backward" % label)
	assert_gt(r["min_speed"], 0.5 * r["start_speed"],
			"%s: he drives in rather than pulling up in the slot" % label)


func test_a_clean_breakaway_from_the_red_line() -> void:
	_assert_finished("clean", _breakaway(Vector3(0, 0, -1), Vector3(0, 0, -8.5), Vector3.INF))


func test_a_breakaway_with_a_backchecker_on_his_tail() -> void:
	_assert_finished("chased", _breakaway(Vector3(0, 0, -1), Vector3(0, 0, -8.5),
			Vector3(0.5, 0, 3.0)))


func test_a_breakaway_down_the_wing_with_a_backchecker() -> void:
	_assert_finished("wing", _breakaway(Vector3(6, 0, -3), Vector3(-1, 0, -8.5),
			Vector3(-1, 0, 4.0)))


func test_a_slow_breakaway_from_the_blue_line() -> void:
	_assert_finished("slow", _breakaway(Vector3(-2, 0, -GameRules.GOAL_LINE_Z + 19.0),
			Vector3(0, 0, -5.0), Vector3(0, 0, 5.0)))


# ── Where the tiers let go ────────────────────────────────────────────────────
# A release depth from one start says little: half a metre of start moves it by
# metres, and a seed only redraws the hands' hold on the same skate in. So each
# tier skates every start from a grid of offsets round it, a seed each, and the
# table of what came of it is pinned: how many ended in a shot, the median depth
# they left at, and how many left from inside the crease, on the keeper, which
# no tier does: a lower tier misses by shooting worse, not by skating the puck
# into the goalie. That a lower tier's compete prices its shot over its
# own hold (#943) is held where it can be resolved, in
# test_skater_agent_state_machine.gd.

const Snapshot := preload("res://tests/snapshot.gd")
const SNAPSHOT_PATH: String = "res://tests/slow/ai/snapshots/breakaway_finish.txt"
const JITTER_X_M: Array[float] = [-0.5, 0.0, 0.5]
const JITTER_Z_M: Array[float] = [-0.4, 0.0, 0.4]
const _SEEDS: Array[int] = [1, 2, 3, 4, 5, 6]
const NET := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
# Seconds of a bot skating at the live keeper differ by millimetres between
# machines; a median depth that moves by more than this is the finish changing.
const ROW_TOLERANCE: float = 0.02


# Start, velocity and chaser offset of each breakaway the tiers are held over.
func _starts() -> Array:
	return [
		[Vector3(0, 0, -1), Vector3(0, 0, -8.5), Vector3.INF],
		[Vector3(0, 0, -1), Vector3(0, 0, -8.5), Vector3(0.5, 0, 3.0)],
		[Vector3(6, 0, -3), Vector3(-1, 0, -8.5), Vector3(-1, 0, 4.0)],
		[Vector3(-2, 0, -GameRules.GOAL_LINE_Z + 19.0), Vector3(0, 0, -5.0), Vector3(0, 0, 5.0)],
	]


# Where each of `profile`'s breakaways over the grid is released; a run that
# ends without a shot is left out.
func _releases(profile: BotSkillProfile) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var run: int = 0
	for c: Array in _starts():
		for dx: float in JITTER_X_M:
			for dz: float in JITTER_Z_M:
				var r: Dictionary = _breakaway(c[0] + Vector3(dx, 0.0, dz), c[1], c[2],
						profile, _SEEDS[run % _SEEDS.size()])
				run += 1
				if r["shot"]:
					out.append(r["release"])
	return out


func test_where_the_tiers_let_go() -> void:
	var snap := Snapshot.new(SNAPSHOT_PATH, ROW_TOLERANCE)
	var runs: int = _starts().size() * JITTER_X_M.size() * JITTER_Z_M.size()
	# name, profile
	for tier: Array in [["hard", BotSkillProfile.hard()],
			["normal", BotSkillProfile.normal()],
			["easy", BotSkillProfile.easy()]]:
		var releases: Array[Vector3] = _releases(tier[1])
		var depths: Array[float] = []
		var in_crease: int = 0
		for at: Vector3 in releases:
			depths.append(at.z + GameRules.GOAL_LINE_Z)
			if at.distance_to(NET) < CreaseRules.ARC_RADIUS:
				in_crease += 1
		depths.sort()
		snap.record("%s: shots of %d" % [tier[0], runs], releases.size())
		snap.record("%s: median release depth m" % tier[0],
				depths[depths.size() / 2] if not depths.is_empty() else -1.0)
		snap.record("%s: released from inside the crease" % tier[0], in_crease)
		assert_eq(in_crease, 0, "%s: no shot is carried into the crease" % tier[0])
	snap.verify(self)
