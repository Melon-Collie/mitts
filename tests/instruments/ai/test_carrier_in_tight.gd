extends GutTest

# What a Hard carrier's compete prices at the net and beside a teammate: for a
# carrier standing in tight (out from their goal line × across), a teammate in
# the slot and their D on each, the shot, the best pass and the carry; and for
# a carrier on the half wall, the same with a teammate a few metres off him.
# Team 0 attacks -Z. Prints tables, asserts nothing.

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const GOAL := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)
const INTENT: Dictionary = {0: "carry", 1: "SHOOT", 3: "PASS", 5: "dump"}


func _ctx(self_pos: Vector3, mates: Array[Vector3], opps: Array[Vector3],
		keeper_set_on: Vector3) -> RoleContext:
	var snap := WorldSnapshot.new()
	var team_map: Dictionary = {}
	var bodies: Dictionary = {1: self_pos}
	for i: int in mates.size():
		bodies[2 + i] = mates[i]
	for i: int in opps.size():
		bodies[11 + i] = opps[i]
	for pid: int in bodies:
		var s := SkaterNetworkState.new()
		s.position = bodies[pid]
		s.facing = Vector2(0.0, -1.0) if pid < 10 else Vector2(0.0, 1.0)
		snap.skater_states[pid] = s
		team_map[pid] = 0 if pid < 10 else 1
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 1
	puck.position = self_pos
	snap.puck_state = puck
	var g := GoalieNetworkState.new()
	var to: Vector3 = (keeper_set_on - GOAL)
	to.y = 0.0
	var at: Vector3 = GOAL + to.normalized() * 1.2
	g.position_x = at.x
	g.position_z = at.z
	g.rotation_y = atan2(to.x, to.z)
	snap.goalie_states[1] = g
	var ctx := RoleContext.new()
	ctx.snapshot = snap
	ctx.self_pos = self_pos
	ctx.team_id = 0
	ctx.peer_id = 1
	ctx.attacking_goal_pos = GOAL
	ctx.defending_goal_pos = Vector3(0.0, 0.0, OUR_NET_Z)
	ctx.own_goal_dir = 1.0
	ctx.team_id_by_peer = team_map
	ctx.team_size = 5
	return ctx


func _row(label: String, ctx: RoleContext) -> void:
	var c := AIRoleCarrier.new()
	c.decide(ctx)
	c.decide(ctx)
	var to: String = "-"
	if c.debug_pass_peer_id > 0 and ctx.snapshot.skater_states.has(c.debug_pass_peer_id):
		var p: Vector3 = ctx.snapshot.skater_states[c.debug_pass_peer_id].position
		to = "(%.1f, %.1f out) %.1f m" % [p.x, p.z - GOAL.z, p.distance_to(ctx.self_pos)]
	gut.p("    %-34s | shot %.3f | pass %.3f to %-22s | carry %.3f | picks %s" % [label,
			c.debug_shoot_score, c.debug_pass_score, to, c.debug_carry_score,
			INTENT.get(c.intended_action, str(c.intended_action))])


func test_in_tight() -> void:
	gut.p("  carrier in tight, a teammate in the slot (0, 7 out), their D on the carrier's hip and one on the slot man, keeper set on the carrier")
	for out: float in [0.8, 1.5, 2.5, 3.5]:
		for x: float in [0.0, 1.2, 2.5]:
			var me := Vector3(x, 0.0, GOAL.z + out)
			var mates: Array[Vector3] = [GOAL + Vector3(0.0, 0.0, 7.0), GOAL + Vector3(-8.5, 0.0, 9.0)]
			var opps: Array[Vector3] = [me + Vector3(1.6, 0.0, 0.8), GOAL + Vector3(-0.8, 0.0, 5.5)]
			_row("carrier (%.1f, %.1f out)" % [x, out], _ctx(me, mates, opps, me))
	gut.p("  the same with nobody on the slot man")
	for out: float in [0.8, 1.5, 2.5]:
		for x: float in [0.0, 1.2, 2.5]:
			var me := Vector3(x, 0.0, GOAL.z + out)
			var mates: Array[Vector3] = [GOAL + Vector3(0.0, 0.0, 7.0)]
			var opps: Array[Vector3] = [me + Vector3(1.6, 0.0, 0.8)]
			_row("carrier (%.1f, %.1f out)" % [x, out], _ctx(me, mates, opps, me))
	assert_true(true)


func test_beside_a_teammate() -> void:
	gut.p("  carrier on the half wall (9, 9 out), a defender 3 m off him toward the middle, a teammate d metres up the wall from him")
	var me: Vector3 = GOAL + Vector3(9.0, 0.0, 9.0)
	for d: float in [1.5, 2.5, 4.0, 6.0, 9.0]:
		var mates: Array[Vector3] = [me + Vector3(0.0, 0.0, d), GOAL + Vector3(0.0, 0.0, 7.0)]
		var opps: Array[Vector3] = [me + Vector3(-3.0, 0.0, 0.0), GOAL + Vector3(0.5, 0.0, 5.5)]
		_row("teammate %.1f m up the wall" % d, _ctx(me, mates, opps, me))
	gut.p("  carrier in the high slot (0, 11 out), a defender 3 m in front, a teammate d metres beside him")
	me = GOAL + Vector3(0.0, 0.0, 11.0)
	for d: float in [1.5, 2.5, 4.0, 6.0]:
		var mates: Array[Vector3] = [me + Vector3(d, 0.0, 0.0)]
		var opps: Array[Vector3] = [me + Vector3(0.0, 0.0, -3.0)]
		_row("teammate %.1f m beside him" % d, _ctx(me, mates, opps, me))
	assert_true(true)


func test_what_a_set_keeper_concedes_in_tight() -> void:
	gut.p("  the shot field's set read (AIShotValue.set_keeper) by release spot: rows out from the goal line, columns across from centre")
	var xs: Array[float] = [0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0]
	var head: String = "    out\\x "
	for x: float in xs:
		head += "%6.1f" % x
	gut.p(head)
	for out: float in [0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 5.0, 6.0]:
		var row: String = "    %5.1f  " % out
		for x: float in xs:
			row += "%6.3f" % AIShotValue.set_keeper(Vector3(x, 0.0, GOAL.z + out), GOAL)
		gut.p(row)
	assert_true(true)
