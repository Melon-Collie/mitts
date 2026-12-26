extends GutTest

# Even-strength 5v5 D-zone coverage (AIZoneHybrid through TeamBrain): a zone
# while the puck is low, man to man while it is high, a defenseman with the net
# in both. Team 0 defends +z, so depth d is z = NET_Z - d; the strong side is +x.

const TEAM_ID: int = 0
const NET_Z: float = GameRules.GOAL_LINE_Z
const C := 100
const LW := 110
const RW := 120
const LD := 130
const RD := 140
const CARRIER := 200


func _at(x: float, depth: float) -> Vector3:
	return Vector3(x, 0.0, NET_Z - depth)


func _snap(at: Dictionary, carrier: int, puck: Vector3) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for pid: int in at:
		var s := SkaterNetworkState.new()
		s.position = at[pid]
		snap.skater_states[pid] = s
	var p := PuckNetworkState.new()
	p.carrier_peer_id = carrier
	p.position = puck
	snap.puck_state = p
	return snap


func _brain(slots: Dictionary = {C: AIRoleSlots.Slot.ZONE_C,
		LW: AIRoleSlots.Slot.ZONE_W_WEAK, RW: AIRoleSlots.Slot.ZONE_W_STRONG,
		LD: AIRoleSlots.Slot.ZONE_D_WEAK, RD: AIRoleSlots.Slot.ZONE_D_STRONG}) -> TeamBrain:
	var brain := TeamBrain.new(TEAM_ID, {C: 0, LW: 0, RW: 0, LD: 0, RD: 0,
			200: 1, 210: 1, 220: 1, 230: 1, 240: 1}, {}, 5, {C: 0, LW: 1, RW: 2, LD: 3, RD: 4})
	brain.slot_assignments.assign(slots)
	return brain


func _tick(brain: TeamBrain, snap: WorldSnapshot) -> void:
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")


# Who has the puck: the elected owner, else its area's.
func _on_puck(brain: TeamBrain, snap: WorldSnapshot) -> int:
	var slot: int = AIZoneCoverage.pressure_slot(brain, brain.strong_x(), NET_Z,
			snap.puck_state.position)
	for pid: int in brain.slot_assignments:
		if brain.get_slot(pid) == slot:
			return pid
	return -1


# The puck low on the strong wall, their man at the net, one in the slot and
# both points manned; ours at home.
func _low() -> Dictionary:
	return {C: _at(1.5, 6.0), LW: _at(-3.0, 9.0), RW: _at(6.7, 10.7),
			LD: _at(-0.8, 2.0), RD: _at(8.0, 4.0),
			200: _at(9.5, 4.5), 210: _at(-1.0, 3.0), 220: _at(1.0, 7.5),
			230: _at(6.0, 15.0), 240: _at(-6.0, 15.0)}


# The puck at the strong point, each of ours on his man.
func _high() -> Dictionary:
	return {C: _at(1.0, 7.0), LW: _at(-5.0, 13.0), RW: _at(5.5, 12.0),
			LD: _at(-0.8, 2.0), RD: _at(6.0, 5.5),
			200: _at(6.0, 15.0), 210: _at(-1.0, 3.0), 220: _at(1.0, 8.0),
			230: _at(7.5, 6.5), 240: _at(-6.0, 15.0)}


const HIGH_MEN: Dictionary = {C: 220, LW: 240, LD: 210, RD: 230}


# ── The line between them ────────────────────────────────────────────────────

func _mode_at(hybrid: AIZoneHybrid, depth: float) -> bool:
	hybrid.read(true, _snap({}, -1, _at(5.0, depth)), NET_Z, 1.0)
	return hybrid.man_mode


func test_man_to_man_starts_above_the_circles_and_ends_at_the_dots() -> void:
	var hybrid := AIZoneHybrid.new()
	assert_false(_mode_at(hybrid, 9.0), "off the rush it starts as a zone")
	assert_true(_mode_at(hybrid, 11.0), "above the circles")
	assert_true(_mode_at(hybrid, 7.0), "and stays man to man between the lines")
	assert_false(_mode_at(hybrid, 5.5), "until the puck is below the dots")
	assert_false(_mode_at(hybrid, 9.0))


func test_leaving_the_zone_ends_man_to_man() -> void:
	var hybrid := AIZoneHybrid.new()
	assert_true(_mode_at(hybrid, 12.0))
	hybrid.read(false, null, NET_Z, 1.0)
	assert_false(_mode_at(hybrid, 9.0))


# ── The net ──────────────────────────────────────────────────────────────────

func test_the_strong_d_has_the_net_while_his_partner_is_on_the_puck() -> void:
	var at: Dictionary = _low()
	at[LD] = _at(-1.0, 2.5)
	at[RD] = _at(2.0, 3.0)
	at[210] = _at(4.0, 3.0)
	at[200] = _at(-1.5, 3.5)
	var brain: TeamBrain = _brain()
	var snap: WorldSnapshot = _snap(at, CARRIER, at[200])
	_tick(brain, snap)
	assert_eq(_on_puck(brain, snap), LD,
			"fixture sanity: the weak D has the carrier")
	assert_true(brain.has_the_net(RD))
	assert_true(brain.get_view() == null or brain.get_view().has_the_net(RD))


func test_the_net_front_d_does_not_leave_for_a_man_in_the_corner() -> void:
	# Nobody at the net, a man in the weak corner and nobody on him: the weak D
	# stays, whatever the man is worth.
	for man: Vector3 in [_at(-9.0, 2.0), _at(-9.0, 5.0), _at(-5.5, 1.0)]:
		var at: Dictionary = _low()
		at[210] = man
		var brain: TeamBrain = _brain()
		_tick(brain, _snap(at, CARRIER, at[200]))
		assert_true(brain.has_the_net(LD))
		assert_ne(brain.assigned_threat(LD), 210, "left the net for %s" % str(man))


func test_the_net_is_given_up_only_to_a_partner_who_can_be_there_first() -> void:
	var puck := SkaterNetworkState.new()
	puck.position = _at(9.0, 1.0)
	puck.velocity = Vector3(-6.0, 0.0, 0.0)
	var partner := SkaterNetworkState.new()
	partner.position = _at(2.0, 3.0)
	assert_true(AIZoneHybrid.partner_has_the_net(partner, puck.position, puck.velocity,
			_at(-0.8, 2.0)))
	partner.position = _at(-8.0, 9.0)
	assert_false(AIZoneHybrid.partner_has_the_net(partner, puck.position, puck.velocity,
			_at(-0.8, 2.0)))


# ── The puck low: jobs ───────────────────────────────────────────────────────

func test_with_the_puck_low_the_strong_winger_has_the_point_and_the_weak_one_the_slot() -> void:
	var brain: TeamBrain = _brain()
	_tick(brain, _snap(_low(), CARRIER, _low()[200]))
	assert_eq(brain.assigned_threat(LD), 210, "the net-front man; %s" % str(brain.threat_assignments))
	assert_eq(brain.assigned_threat(RW), 230, "the strong point")
	assert_false(brain.threat_assignments.values().has(240),
			"nobody leaves the slot for the weak point")


func test_the_strong_winger_goes_low_with_his_point_man_and_with_nobody_else() -> void:
	var at: Dictionary = _low()
	at[230] = _at(6.5, 5.5)
	at[RW] = _at(6.0, 6.5)
	at[C] = _at(-1.0, 6.0)
	var went: TeamBrain = _brain()
	went.threat_assignments.assign({RW: 230})
	_tick(went, _snap(at, CARRIER, at[200]))
	assert_eq(went.assigned_threat(RW), 230, "he followed him; %s" % str(went.threat_assignments))
	var never: TeamBrain = _brain()
	_tick(never, _snap(at, CARRIER, at[200]))
	assert_ne(never.assigned_threat(RW), 230, "a man low already is not his")


func _wall_carrier_owner(strong_d: Vector3) -> int:
	var at: Dictionary = _low()
	at[200] = _at(10.0, 9.0)
	at[RD] = strong_d
	var brain: TeamBrain = _brain()
	var snap: WorldSnapshot = _snap(at, CARRIER, at[200])
	_tick(brain, snap)
	return _on_puck(brain, snap)


func test_a_puck_carried_up_the_wall_is_the_ds_while_he_is_on_him_then_the_centres() -> void:
	assert_eq(_wall_carrier_owner(_at(9.4, 8.2)), RD, "under his stick he rides him")
	assert_eq(_wall_carrier_owner(_at(7.5, 5.5)), C,
			"beyond it the centre has him and the winger keeps the point")


# ── The puck high: men ───────────────────────────────────────────────────────

func test_with_the_puck_high_a_defender_follows_his_man_out_of_his_area() -> void:
	var brain: TeamBrain = _brain()
	brain.threat_assignments.assign(HIGH_MEN)
	var at: Dictionary = _high()
	_tick(brain, _snap(at, CARRIER, at[200]))
	assert_eq(brain.assigned_threat(C), 220, "fixture sanity: %s" % str(brain.threat_assignments))
	# Their third forward cuts to the weak side and up, into the ice of a weak
	# winger whose own man has left the zone.
	at[240] = _at(-6.0, 26.0)
	at[220] = _at(-7.0, 10.0)
	at[LW] = _at(-6.5, 8.0)
	at[C] = _at(-6.0, 8.8)
	_tick(brain, _snap(at, CARRIER, at[200]))
	assert_eq(brain.assigned_threat(C), 220, "wherever he goes; %s" % str(brain.threat_assignments))


func test_a_beaten_defender_loses_his_man() -> void:
	assert_true(AIZoneHybrid.beaten(_at(0.0, 12.0), _at(0.0, 5.0), NET_Z))
	assert_false(AIZoneHybrid.beaten(_at(0.0, 4.0), _at(0.0, 12.0), NET_Z),
			"goal-side he is not beaten, however far")
	assert_false(AIZoneHybrid.beaten(_at(1.0, 6.0), _at(0.0, 5.0), NET_Z),
			"nor under his stick")


func test_with_the_puck_high_a_free_defender_takes_an_open_man_anywhere() -> void:
	# A man high on the weak wall in nobody's ice but the weak winger's, who has the
	# weak point; the strong D has nobody, and the weak D has the net.
	var hybrid := AIZoneHybrid.new()
	var at: Dictionary = _high()
	at[230] = _at(-9.0, 13.0)
	var still: Dictionary = {}
	for pid: int in at:
		still[pid] = Vector3.ZERO
	hybrid.slot_by_def = {LW: AIRoleSlots.Slot.ZONE_W_WEAK, LD: AIRoleSlots.Slot.ZONE_D_WEAK,
			RD: AIRoleSlots.Slot.ZONE_D_STRONG}
	hybrid.elect_net_keeper()
	hybrid.set_bodies([LW, LD, RD], at, still, {})
	hybrid.set_men([230, 240], at, {230: 0.2, 240: 0.2}, {})
	var eligible: Dictionary = {LW: {230: true, 240: true}, LD: {-1: true}, RD: {-1: true}}
	assert_false(hybrid.match_men(eligible.duplicate(true), {LW: 240}).has(RD),
			"in the zone he keeps his ice")
	hybrid.man_mode = true
	var matched: Dictionary = hybrid.match_men(eligible.duplicate(true), {LW: 240})
	assert_eq(matched, {LW: 240, RD: 230}, "man to man he goes, and the net stays held")


func test_two_men_who_cross_are_handed_across() -> void:
	var brain: TeamBrain = _brain()
	var at: Dictionary = _high()
	brain.threat_assignments.assign(HIGH_MEN)
	at[220] = _at(-7.0, 12.5)
	at[240] = _at(1.5, 9.0)
	at[C] = _at(1.0, 7.0)
	at[LW] = _at(-6.0, 11.5)
	_tick(brain, _snap(at, CARRIER, at[200]))
	assert_eq(brain.assigned_threat(C), 240, str(brain.threat_assignments))
	assert_eq(brain.assigned_threat(LW), 220)


func test_a_pass_between_the_points_leaves_every_body_on_his_man() -> void:
	var brain: TeamBrain = _brain()
	brain.threat_assignments.assign(HIGH_MEN)
	var at: Dictionary = _high()
	var from: WorldSnapshot = _snap(at, CARRIER, at[200])
	_tick(brain, from)
	assert_eq(_on_puck(brain, from), RW,
			"fixture sanity: the strong winger is on their point man")
	var to: WorldSnapshot = _snap(at, 240, at[240])
	_tick(brain, to)
	assert_eq(_on_puck(brain, to), LW, "whose man has it, has the puck")
	assert_eq(brain.assigned_threat(RW), 200, "the passer's man has him still; %s"
			% str(brain.threat_assignments))
	assert_eq(brain.assigned_threat(C), 220)


func test_an_open_man_in_front_of_the_net_is_somebodys() -> void:
	# Their third forward is alone in the slot with our centre beaten up ice:
	# man to man gives way for him.
	var brain: TeamBrain = _brain()
	brain.threat_assignments.assign(HIGH_MEN)
	var at: Dictionary = _high()
	at[C] = _at(3.0, 14.0)
	at[220] = _at(1.5, 5.0)
	_tick(brain, _snap(at, CARRIER, at[200]))
	assert_true(brain.threat_assignments.values().has(220), str(brain.threat_assignments))
	assert_ne(brain.assigned_threat(C), 220, "not the man he beat")


# ── The puck behind our net ──────────────────────────────────────────────────

func _behind_ctx(self_id: int, facing: Vector2, velocity: Vector3) -> RoleContext:
	var at: Dictionary = _low()
	at[200] = _at(0.5, -2.2)
	at[RD] = _at(2.0, 1.2)
	at[LD] = _at(-2.0, 1.2)
	at[210] = _at(-9.0, 12.0)
	var snap: WorldSnapshot = _snap(at, CARRIER, at[200])
	snap.skater_states[200].facing = facing
	snap.skater_states[200].velocity = velocity
	var brain: TeamBrain = _brain()
	_tick(brain, snap)
	return _ctx(self_id, brain, snap)


func _ctx(self_id: int, brain: TeamBrain, snap: WorldSnapshot) -> RoleContext:
	var ctx := RoleContext.new()
	ctx.peer_id = self_id
	ctx.team_id = TEAM_ID
	ctx.team_brain = brain
	ctx.snapshot = snap
	ctx.team_id_by_peer = brain._team_id_by_peer
	ctx.self_pos = snap.skater_states[self_id].position
	ctx.defending_goal_pos = Vector3(0.0, 0.0, NET_Z)
	ctx.attacking_goal_pos = Vector3(0.0, 0.0, -NET_Z)
	ctx.own_goal_dir = 1.0
	return ctx


func test_the_ds_hold_the_posts_on_a_carrier_moving_behind_the_net() -> void:
	var facing := Vector2(-0.95, -0.31)
	var away := Vector3(-7.0, 0.0, 0.0)
	var strong: RoleDecision = AIRoleZoneDefense.decide(
			_behind_ctx(RD, facing, away), AIRoleSlots.Slot.ZONE_D_STRONG)
	assert_almost_eq(strong.target_position, AIZoneHybrid.post(1.0, NET_Z), Vector3.ONE * 0.01)
	var weak: RoleDecision = AIRoleZoneDefense.decide(
			_behind_ctx(LD, facing, away), AIRoleSlots.Slot.ZONE_D_WEAK)
	assert_almost_eq(weak.target_position, AIZoneHybrid.post(-1.0, NET_Z), Vector3.ONE * 0.01)


func test_a_d_goes_behind_the_net_after_a_carrier_stopped_or_with_his_back_turned() -> void:
	var square := Vector2(0.0, -1.0)
	var turned := Vector2(0.0, 1.0)
	for look: Array in [[square, Vector3.ZERO], [turned, Vector3(-7.0, 0.0, 0.0)]]:
		var ctx: RoleContext = _behind_ctx(RD, look[0], look[1])
		assert_true(AIZoneHybrid.go_behind_after(ctx, ctx.snapshot.skater_states[200], 1.0),
				str(look))
	var moving: RoleContext = _behind_ctx(RD, square, Vector3(-7.0, 0.0, 0.0))
	assert_false(AIZoneHybrid.go_behind_after(
			moving, moving.snapshot.skater_states[200], 1.0))


# ── Off the rush ─────────────────────────────────────────────────────────────

func test_with_the_puck_wide_the_man_driving_the_middle_is_met_goal_side() -> void:
	# The puck carried wide with their middle man driving the net, our centre
	# still behind the play: the weak D's stand is between him and the net.
	var at: Dictionary = _low()
	at[200] = _at(10.0, 7.0)
	at[RD] = _at(8.5, 5.5)
	at[210] = _at(-1.0, 9.0)
	at[LD] = _at(-0.5, 6.5)
	at[220] = _at(-8.0, 14.0)
	at[C] = _at(3.0, 17.0)
	at[LW] = _at(-6.0, 17.0)
	at[RW] = _at(6.0, 17.0)
	var snap: WorldSnapshot = _snap(at, CARRIER, at[200])
	snap.skater_states[210].velocity = Vector3(0.0, 0.0, 7.0)
	var brain: TeamBrain = _brain()
	_tick(brain, snap)
	assert_eq(brain.assigned_threat(LD), 210, str(brain.threat_assignments))
	var ctx: RoleContext = _ctx(LD, brain, snap)
	ctx.assigned_threat_peer = 210
	var d: RoleDecision = AIRoleZoneDefense.decide(ctx, AIRoleSlots.Slot.ZONE_D_WEAK)
	var net := Vector3(0.0, 0.0, NET_Z)
	assert_lt(d.target_position.distance_to(net), at[210].distance_to(net),
			"stood at %s" % str(d.target_position))
	assert_lt(absf(d.target_position.x - at[210].x), 2.0)
