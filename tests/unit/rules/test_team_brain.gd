extends GutTest

# Phase 3 added force_retick() to TeamBrain. This test verifies the
# rate-limit-bypass contract:
#   - tick(delta < TICK_PERIOD) is a no-op (existing behavior).
#   - force_retick() followed by tick(any_delta) computes regardless.
#   - After a forced tick, the natural cadence resumes (next tick
#     fires TICK_PERIOD seconds later, not earlier).

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const TEAM_ID: int = 0


func _make_snapshot(carrier_pid: int, puck_pos: Vector3) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	# Two teammates + opp carrier so possession + assignment have
	# something to compute.
	for entry: Array in [[100, 0, Vector3(0.0, 0.0, 22.0)],
			[110, 0, Vector3(-2.0, 0.0, 22.65)],
			[120, 0, Vector3(2.0, 0.0, 22.0)],
			[200, 1, puck_pos]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	puck.position = puck_pos
	snap.puck_state = puck
	return snap


func _make_brain() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 200: 1}
	return TeamBrain.new(TEAM_ID, team_map)


func test_tick_below_period_is_noop() -> void:
	var brain: TeamBrain = _make_brain()
	var snap: WorldSnapshot = _make_snapshot(200, Vector3(0.0, 0.0, 22.0))
	# 100 ms — well below the 167 ms TICK_PERIOD. Should NOT compute.
	brain.tick(0.1, snap)
	assert_true(brain.slot_assignments.is_empty(),
			"tick() under TICK_PERIOD should be a no-op (no assignments yet)")


func test_force_retick_bypasses_rate_limit() -> void:
	var brain: TeamBrain = _make_brain()
	var snap: WorldSnapshot = _make_snapshot(200, Vector3(0.0, 0.0, 22.0))
	brain.force_retick()
	# Even with a tiny delta the next tick should compute because
	# _force_tick_pending was set.
	brain.tick(0.001, snap)
	assert_false(brain.slot_assignments.is_empty(),
			"force_retick() + tick() should compute regardless of accumulator")
	assert_eq(brain.state, AIPossessionState.State.DZONE,
			"opp carrier deep in our DZ → DZONE")


func test_natural_cadence_resumes_after_forced_tick() -> void:
	var brain: TeamBrain = _make_brain()
	var snap: WorldSnapshot = _make_snapshot(200, Vector3(0.0, 0.0, 22.0))
	brain.force_retick()
	brain.tick(0.001, snap)  # forced tick — accumulator reset to 0
	var assignments_after_forced: Dictionary = brain.slot_assignments.duplicate()

	# Next call within TICK_PERIOD should be a no-op (no double-tick
	# burst). Mutate snapshot so a re-tick would be detectable.
	var snap2: WorldSnapshot = _make_snapshot(100, Vector3(0.0, 0.0, -22.0))  # we now carry
	brain.tick(0.05, snap2)
	assert_eq_deep(brain.slot_assignments, assignments_after_forced,
			"tick() within TICK_PERIOD of a forced tick should not re-compute")

	# After enough delta to clear TICK_PERIOD, the natural cadence
	# fires and assignments update to reflect the new snapshot.
	brain.tick(0.2, snap2)  # 200 ms, > TICK_PERIOD
	assert_eq(brain.state, AIPossessionState.State.OZONE,
			"after natural tick fires, possession state reflects new carrier")


# ── Man-on-threat partition (DZONE) ──────────────────────────────────────────

# 3-on-3 in our DZONE: opp carrier (200) deep with two receivers (210, 220);
# our three (100/110/120) fill PRESSURE + MARK×2. The two MARKs should be
# partitioned across the two NON-carrier opponents — distinct men, neither
# assigned the carrier, and PRESSURE left unassigned.
# SET coverage, not merely "the puck is in our zone": DZONE is now gated on
# coverage readiness (docs/transition-defense-plan.md §9), so a fixture that
# wants the zone shape has to actually look like an established structure —
# a body containing the carrier and each receiver fronted goal-side inside the
# cover envelope. A loose shape correctly reads as a rush still being defended.
func _make_dzone_3v3() -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(0.0, 0.0, 22.5)],     # us — on the carrier
			[110, 0, Vector3(-4.5, 0.0, 21.5)],    # us — fronting 210
			[120, 0, Vector3(4.5, 0.0, 21.5)],     # us — fronting 220
			[200, 1, Vector3(0.0, 0.0, 20.0)],     # opp carrier
			[210, 1, Vector3(-6.0, 0.0, 18.0)],    # opp receiver
			[220, 1, Vector3(6.0, 0.0, 18.0)]]:    # opp receiver
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 200
	puck.position = Vector3(0.0, 0.0, 20.0)
	snap.puck_state = puck
	return snap


func _make_brain_3v3() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 200: 1, 210: 1, 220: 1}
	return TeamBrain.new(TEAM_ID, team_map)


func test_threat_partition_assigns_distinct_men() -> void:
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	brain.tick(0.001, _make_dzone_3v3())
	assert_eq(brain.state, AIPossessionState.State.DZONE, "opp carrier deep → DZONE")

	# Exactly the two MARK defenders get a man.
	assert_eq(brain.threat_assignments.size(), 2,
			"two backline defenders are assigned; got %s" % str(brain.threat_assignments))
	var men: Array = brain.threat_assignments.values()
	assert_ne(men[0], men[1], "defenders cover distinct men")
	assert_false(men.has(200), "no defender is assigned the carrier (PRESSURE owns it)")
	assert_true(men.has(210) and men.has(220),
			"both receivers are covered; got %s" % str(men))

	# The covered defenders are exactly the non-PRESSURE backline peers.
	for pid: int in brain.threat_assignments:
		var slot: int = brain.get_slot(pid)
		assert_eq(slot, AIRoleSlots.Slot.MARK,
				"assigned peer %d is MARK, got slot %d" % [pid, slot])


func test_the_partition_survives_the_puck_leaving_a_stick() -> void:
	# A pass is in flight: same six bodies, no carrier. Coverage must NOT
	# dissolve — a man is dangerous because of where he stands relative to our
	# net, which does not depend on anyone holding the puck. Requiring a live
	# carrier was measured at 36% of D-zone time with no man on ANY marker, and
	# team-wide all-or-nothing, because every pass / shot / rebound / dump hit
	# the same condition.
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	var snap: WorldSnapshot = _make_dzone_3v3()
	brain.tick(0.001, snap)
	var carried: Dictionary = brain.threat_assignments.duplicate()
	assert_eq(carried.size(), 2, "fixture sanity: both markers start with a man")

	# 200 releases it; the puck is now in flight toward 210.
	snap.puck_state.carrier_peer_id = -1
	snap.puck_state.position = Vector3(-3.0, 0.0, 19.0)
	brain.force_retick()
	brain.tick(0.001, snap)

	assert_eq(brain.threat_assignments.size(), 2,
			"coverage holds through the pass; got %s" % str(brain.threat_assignments))
	var men: Array = brain.threat_assignments.values()
	assert_ne(men[0], men[1], "still distinct men")
	for pid: int in brain.threat_assignments:
		assert_eq(brain.get_slot(pid), AIRoleSlots.Slot.MARK,
				"only MARK peers are assigned")


func test_a_released_carrier_becomes_a_markable_man() -> void:
	# With nobody carrying, PRESSURE owns nobody, so every opponent is a man —
	# the ex-carrier included. He is the most dangerous body on the ice in this
	# fixture (dead centre, 6.7 m out), so the partition must be free to take
	# him rather than treating him as somebody else's problem.
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	var snap: WorldSnapshot = _make_dzone_3v3()
	snap.puck_state.carrier_peer_id = -1
	snap.puck_state.position = Vector3(-3.0, 0.0, 19.0)
	brain.tick(0.001, snap)

	var men: Array = brain.threat_assignments.values()
	assert_true(men.has(200),
			"the released carrier is a coverable man; got %s" % str(men))


# ── Shared threat memo (threat_shoot_base_by_opp) ───────────────────────────

func test_threat_memo_published_while_markers_live() -> void:
	# DZONE slots MARK defenders, so the brain publishes the shared
	# per-opponent shoot-threat bases their unassigned fallback consumes
	# (see threat_shoot_base_by_opp). One base per opponent, carrier included.
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	brain.tick(0.001, _make_dzone_3v3())
	var has_mark: bool = false
	for pid: int in brain.slot_assignments:
		if brain.slot_assignments[pid] == AIRoleSlots.Slot.MARK:
			has_mark = true
	assert_true(has_mark, "fixture sanity: DZONE slots at least one MARK")
	for opp_pid: int in [200, 210, 220]:
		assert_true(brain.threat_shoot_base_by_opp.has(opp_pid),
				"memo carries a base for opponent %d" % opp_pid)
	assert_gt(brain.threat_shoot_base_by_opp[200], 0.0,
			"an opp carrier in our slot is a live threat surface")


func test_threat_memo_empty_without_markers() -> void:
	# We possess (OZONE) → no MARK slot → the memo must stay empty so
	# consumers fall back to the exact local computation, never a stale read.
	var brain: TeamBrain = _make_brain()
	brain.force_retick()
	brain.tick(0.001, _make_snapshot(100, Vector3(0.0, 0.0, -22.0)))
	assert_true(brain.threat_shoot_base_by_opp.is_empty(),
			"no MARK live → memo empty; got %s" % str(brain.threat_shoot_base_by_opp))


func test_threat_partition_cleared_when_we_possess() -> void:
	# When we carry the puck (OZONE/TRANS), there's no defensive man coverage.
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	brain.tick(0.001, _make_dzone_3v3())
	assert_false(brain.threat_assignments.is_empty(), "DZONE populates the partition")

	# Now WE carry deep in the offensive end → no longer DZONE.
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(0.0, 0.0, -20.0)],
			[110, 0, Vector3(-3.0, 0.0, -18.0)],
			[120, 0, Vector3(3.0, 0.0, -18.0)],
			[200, 1, Vector3(0.0, 0.0, 22.0)],
			[210, 1, Vector3(-6.0, 0.0, 22.0)],
			[220, 1, Vector3(6.0, 0.0, 22.0)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 100
	puck.position = Vector3(0.0, 0.0, -20.0)
	snap.puck_state = puck
	brain.tick(0.2, snap)
	assert_ne(brain.state, AIPossessionState.State.DZONE, "we possess → not DZONE")
	assert_true(brain.threat_assignments.is_empty(),
			"partition cleared outside defensive states")


# Helper — GUT doesn't have assert_eq for Dictionary by default; do
# a manual deep compare via string repr (sufficient for small dicts).
func assert_eq_deep(a: Dictionary, b: Dictionary, msg: String = "") -> void:
	assert_eq(str(a), str(b), msg)


# ── team_size branch (5v5) ───────────────────────────────────────────────────

func _make_5v5_snapshot(carrier_pid: int) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(0.0, 0.0, 14.0)],
			[110, 0, Vector3(-6.0, 0.0, 15.0)],
			[120, 0, Vector3(6.0, 0.0, 15.0)],
			[130, 0, Vector3(-3.0, 0.0, 22.0)],
			[140, 0, Vector3(3.0, 0.0, 22.0)],
			[200, 1, Vector3(9.0, 0.0, 23.0)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	puck.position = Vector3(9.0, 0.0, 23.0)
	snap.puck_state = puck
	return snap


func test_brain_routes_to_5v5_slots_when_latched_at_5() -> void:
	# Opp carrier deep in our zone with a full 5v5 lineup (130/140 = D):
	# a team_size-5 brain must produce zone-coverage slots, not the 3v3 set.
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0, 200: 1}
	var positions: Dictionary = {100: 0, 110: 1, 120: 2, 130: 3, 140: 4}
	var brain := TeamBrain.new(TEAM_ID, team_map, {}, 5, positions)
	brain.tick(1.0, _make_5v5_snapshot(200))
	assert_eq(brain.slot_assignments.size(), 5)
	var d_slots: Array[int] = [brain.get_slot(130), brain.get_slot(140)]
	d_slots.sort()
	assert_eq(d_slots, [AIRoleSlots.Slot.ZONE_D_STRONG,
			AIRoleSlots.Slot.ZONE_D_WEAK] as Array[int],
			"the lobby D pair owns the low zone")


func test_brain_keeps_legacy_slots_at_3() -> void:
	var brain: TeamBrain = _make_brain()
	brain.tick(1.0, _make_snapshot(200, Vector3(0.0, 0.0, 22.0)))
	for pid: int in brain.slot_assignments:
		var slot: int = brain.slot_assignments[pid]
		assert_true(slot == AIRoleSlots.Slot.PRESSURE or slot == AIRoleSlots.Slot.MARK,
				"3v3 DZONE stays {PRESSURE, MARK}, got %d" % slot)


func test_5v5_dzone_fills_the_five_zone_slots() -> void:
	# The 5v5 D-zone election must hand out the hybrid-zone set, one body each
	# — the 3v3 {PRESSURE, MARK} table is a different shape entirely.
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0, 200: 1}
	var positions: Dictionary = {100: 0, 110: 1, 120: 2, 130: 3, 140: 4}
	var brain := TeamBrain.new(TEAM_ID, team_map, {}, 5, positions)
	var snap: WorldSnapshot = _make_5v5_snapshot(200)
	brain.tick(1.0, snap)
	var seen: Dictionary = {}
	for pid: int in [100, 110, 120, 130, 140]:
		seen[brain.get_slot(pid)] = true
	for slot: int in [AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.ZONE_D_WEAK,
			AIRoleSlots.Slot.ZONE_C, AIRoleSlots.Slot.ZONE_W_STRONG,
			AIRoleSlots.Slot.ZONE_W_WEAK]:
		assert_true(seen.has(slot), "5v5 DZONE left slot %d unfilled" % slot)


# ── Ping orders and the partition ────────────────────────────────────────────

func test_a_marker_ordered_onto_the_carrier_gives_up_his_man() -> void:
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	brain.tick(0.001, _make_dzone_3v3())
	assert_eq(brain.assigned_threat(110), 210, "fixture sanity: 110 has a man")
	brain.apply_ping(PingRules.Type.PRESSURE_CARRIER, 120, 200, 110, Vector3.ZERO)
	brain.tick(0.001, _make_dzone_3v3())
	assert_eq(brain.get_slot(110), AIRoleSlots.Slot.PRESSURE)
	assert_false(brain.threat_assignments.has(110),
			"he covers nobody; got %s" % str(brain.threat_assignments))


func test_cover_him_sends_one_defender_to_that_man() -> void:
	# 110 is ordered onto the man 120 has: 120 is matched to the one left, not
	# left on the same man.
	var brain: TeamBrain = _make_brain_3v3()
	brain.force_retick()
	brain.tick(0.001, _make_dzone_3v3())
	assert_eq(brain.assigned_threat(120), 220, "fixture sanity: 120 has him")
	brain.apply_ping(PingRules.Type.COVER_HIM, 100, 220, 110, Vector3.ZERO)
	brain.tick(0.001, _make_dzone_3v3())
	assert_eq(brain.assigned_threat(110), 220, "the order holds")
	assert_eq(brain.assigned_threat(120), 210,
			"and his partner takes the man he left; got %s" % str(brain.threat_assignments))


func test_a_bot_ordered_to_defend_is_handed_a_man() -> void:
	# The man on the puck is ordered off it to DEFEND, with one marker a long
	# skate from either receiver: he is a marker in the matching, and nearer
	# the second man than that marker is.
	var brain: TeamBrain = _make_brain_3v3()
	var snap: WorldSnapshot = _make_dzone_3v3()
	snap.skater_states[120].position = Vector3(-10.0, 0.0, 9.0)
	brain.apply_ping(PingRules.Type.DEFEND, 110, 100, 100, Vector3.ZERO)
	brain.tick(0.001, snap)
	assert_eq(brain.get_slot(100), AIRoleSlots.Slot.MARK)
	assert_eq(brain.assigned_threat(100), 220,
			"he has the man nearest him; got %s" % str(brain.threat_assignments))


# ── 5v5 zone partition (the matching that replaced five per-role argmaxes) ───

func _make_5v5_zone_snapshot() -> WorldSnapshot:
	# Opp carrier in the strong corner plus three attackers spread across
	# distinct areas: the net-front box, the slot, and the weak high ice.
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(0.0, 0.0, 19.0)],    # us — C, slot
			[110, 0, Vector3(-7.0, 0.0, 15.0)],   # us — LW, weak high
			[120, 0, Vector3(7.0, 0.0, 15.0)],    # us — RW, strong high
			[130, 0, Vector3(3.0, 0.0, 23.0)],    # us — LD
			[140, 0, Vector3(-1.0, 0.0, 24.5)],   # us — RD, net front
			[200, 1, Vector3(9.0, 0.0, 23.5)],    # opp carrier, strong corner
			[210, 1, Vector3(-1.5, 0.0, 24.0)],   # opp — net-front box
			[220, 1, Vector3(0.5, 0.0, 20.5)],    # opp — the slot
			[230, 1, Vector3(-6.0, 0.0, 16.0)]]:  # opp — weak high
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 200
	puck.position = Vector3(9.0, 0.0, 23.5)
	snap.puck_state = puck
	return snap


func _zone_brain() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1, 230: 1}
	var positions: Dictionary = {100: 0, 110: 1, 120: 2, 130: 3, 140: 4}
	return TeamBrain.new(TEAM_ID, team_map, {}, 5, positions)


func test_zone_defenders_never_cover_the_same_man() -> void:
	# The defect this replaced: five roles each ran an independent argmax over
	# deliberately OVERLAPPING areas, so 61% of D-zone ticks had a man covered
	# twice and 52% of all locks were stacked on somebody else's body. A single
	# matching makes distinct men structural.
	var brain: TeamBrain = _zone_brain()
	brain.force_retick()
	brain.tick(0.001, _make_5v5_zone_snapshot())
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")

	var men: Array = brain.threat_assignments.values()
	assert_gt(men.size(), 1, "fixture sanity: more than one defender got a man")
	var seen: Dictionary = {}
	for m: int in men:
		assert_false(seen.has(m), "man %d was assigned twice: %s"
				% [m, str(brain.threat_assignments)])
		seen[m] = true


func test_a_zone_defender_is_only_given_a_man_in_his_own_area() -> void:
	# Areas enter the matcher as ELIGIBILITY. Whatever the reward says, a
	# defender may not be handed a body standing outside the ice he owns —
	# chasing out of the structure is the thing the zone exists to prevent. The
	# puck owner's area is everyone's while he is on the puck, and so is a man
	# who is behind the holder of every area he stands in.
	var brain: TeamBrain = _zone_brain()
	brain.force_retick()
	var snap: WorldSnapshot = _make_5v5_zone_snapshot()
	brain.tick(0.001, snap)
	var owner_slot: int = AIZoneCoverage.pressure_owner(
			brain.strong_x(), GameRules.GOAL_LINE_Z, snap.puck_state.position)

	for def_pid: int in brain.threat_assignments:
		var slot: int = brain.get_slot(def_pid)
		if not AIRoleSlots5.is_zone_slot(slot):
			continue
		var man_pos: Vector3 = snap.skater_states[
				brain.threat_assignments[def_pid]].position
		var in_own: bool = AIZoneCoverage.in_area(slot, brain.strong_x(),
				GameRules.GOAL_LINE_Z, man_pos, AIZoneCoverage.AREA_RELEASE_MARGIN_M)
		var in_owners: bool = AIZoneCoverage.in_area(owner_slot, brain.strong_x(),
				GameRules.GOAL_LINE_Z, man_pos)
		assert_true(in_own or in_owners or _behind_every_holder(brain, snap, man_pos),
				"peer %d (slot %d) was given a man outside its area at %s"
				% [def_pid, slot, str(man_pos)])


func _behind_every_holder(brain: TeamBrain, snap: WorldSnapshot, man_pos: Vector3) -> bool:
	return AIZoneCoverage.behind_every_holder(snap, brain.slot_assignments,
			brain.strong_x(), OUR_NET_Z, man_pos, false, false)


# ── A man behind the bodies whose ice he is in ───────────────────────────────
# An odd-man rush just turned into zone coverage: their carrier (200) low on
# the strong wall with our strong D (130) on him, a man (210) driving the high
# slot with our weak D (140) beside him, a third (220) low on the weak side.
# Our centre (100) is at `centre`; our wingers are still outside the line.
func _net_drive_snapshot(centre: Vector3) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, centre, Vector3(0.0, 0.0, 6.0)],
			[110, 0, Vector3(-6.0, 0.0, 4.0), Vector3(0.0, 0.0, 6.0)],
			[120, 0, Vector3(6.0, 0.0, 3.0), Vector3(0.0, 0.0, 6.0)],
			[130, 0, Vector3(6.8, 0.0, 22.4), Vector3.ZERO],
			[140, 0, Vector3(1.6, 0.0, 18.6), Vector3(0.0, 0.0, 5.5)],
			[200, 1, Vector3(9.0, 0.0, 21.5), Vector3.ZERO],
			[210, 1, Vector3(0.5, 0.0, 18.3), Vector3(0.0, 0.0, 6.5)],
			[220, 1, Vector3(-6.0, 0.0, 21.0), Vector3.ZERO]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var p := PuckNetworkState.new()
	p.carrier_peer_id = 200
	p.position = Vector3(9.0, 0.0, 21.5)
	snap.puck_state = p
	return snap


func _net_drive_brain() -> TeamBrain:
	var brain: TeamBrain = _entry_brain()
	brain.slot_assignments = {100: AIRoleSlots.Slot.ZONE_C,
			110: AIRoleSlots.Slot.ZONE_W_WEAK, 120: AIRoleSlots.Slot.ZONE_W_STRONG,
			130: AIRoleSlots.Slot.ZONE_D_STRONG, 140: AIRoleSlots.Slot.ZONE_D_WEAK}
	return brain


func test_a_man_behind_his_areas_holders_is_the_d_beside_hims() -> void:
	# The high slot is the centre's ice and the strong winger's, and neither is
	# back: held to the areas, the D beside the driver is handed the wide man
	# and leaves him.
	var brain: TeamBrain = _net_drive_brain()
	var snap: WorldSnapshot = _net_drive_snapshot(Vector3(0.0, 0.0, 9.0))
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(140), AIRoleSlots.Slot.ZONE_D_WEAK, "fixture sanity: labels")
	assert_false(AIZoneCoverage.in_area(AIRoleSlots.Slot.ZONE_D_WEAK, brain.strong_x(),
			OUR_NET_Z, snap.skater_states[210].position),
			"fixture sanity: the driver is outside the weak D's own box")
	assert_eq(brain.assigned_threat(140), 210,
			"the D beside the driver has him; got %s" % str(brain.threat_assignments))


func test_a_man_whose_areas_holder_is_goal_side_of_him_stays_that_holders() -> void:
	var brain: TeamBrain = _net_drive_brain()
	brain.force_retick()
	brain.tick(0.001, _net_drive_snapshot(Vector3(0.3, 0.0, 20.2)))
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.assigned_threat(100), 210,
			"the centre, home below him, has the slot man; got %s"
			% str(brain.threat_assignments))
	assert_ne(brain.assigned_threat(140), 210)


# ── A man past the edge of a free defender's ice ─────────────────────────────
# Their carrier (200) low on the strong wall with our strong D (130) on him, and
# two men in our weak winger's ice, him goal-side of both: 210 high, 220 at
# `second`. Our centre (100) and weak D (140) have nobody.
func _overloaded_weak_side(second: Vector3) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(-0.5, 0.0, 19.5)],
			[110, 0, second + Vector3(0.0, 0.0, 1.0)],
			[120, 0, Vector3(6.0, 0.0, 13.0)],
			[130, 0, Vector3(7.5, 0.0, 22.5)],
			[140, 0, Vector3(-1.0, 0.0, 24.0)],
			[200, 1, Vector3(9.0, 0.0, 21.5)],
			[210, 1, Vector3(-10.5, 0.0, 17.2)],
			[220, 1, second]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		snap.skater_states[entry[0]] = s
	var p := PuckNetworkState.new()
	p.carrier_peer_id = 200
	p.position = Vector3(9.0, 0.0, 21.5)
	snap.puck_state = p
	return snap


func _ticked_net_drive_brain(snap: WorldSnapshot) -> TeamBrain:
	var brain: TeamBrain = _net_drive_brain()
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(100), AIRoleSlots.Slot.ZONE_C, "fixture sanity: labels")
	return brain


func test_a_free_defender_takes_an_open_man_at_the_edge_of_his_ice() -> void:
	var second := Vector3(-6.0, 0.0, 18.0)
	var brain: TeamBrain = _ticked_net_drive_brain(_overloaded_weak_side(second))
	assert_false(AIZoneCoverage.in_area(AIRoleSlots.Slot.ZONE_C, brain.strong_x(),
			OUR_NET_Z, second), "fixture sanity: he is outside the centre's corridor")
	assert_eq(brain.assigned_threat(100), 220, "the centre has the man by the slot")
	assert_eq(brain.assigned_threat(110), 210,
			"which frees the winger for the high man; got %s" % str(brain.threat_assignments))


func test_a_free_defender_does_not_leave_his_ice_for_a_far_man() -> void:
	var brain: TeamBrain = _ticked_net_drive_brain(
			_overloaded_weak_side(Vector3(-11.5, 0.0, 16.0)))
	assert_eq(brain.assigned_threat(100), -1, "the centre keeps the slot")
	assert_eq(brain.assigned_threat(140), -1, "the weak D keeps the net front")


func test_the_area_owning_the_puck_covers_nobody() -> void:
	# Whoever pressure_owner names is on the carrier, not on a man — handing
	# him one too is the double-commit the area split exists to prevent.
	var brain: TeamBrain = _zone_brain()
	brain.force_retick()
	var snap: WorldSnapshot = _make_5v5_zone_snapshot()
	brain.tick(0.001, snap)
	var owner_slot: int = AIZoneCoverage.pressure_owner(
			brain.strong_x(), GameRules.GOAL_LINE_Z, snap.puck_state.position)
	for def_pid: int in brain.threat_assignments:
		assert_ne(brain.get_slot(def_pid), owner_slot,
				"the pressure owner (slot %d) was also assigned a man" % owner_slot)


func test_a_loose_puck_is_the_elected_chasers_and_the_area_owner_covers_a_man() -> void:
	# The corner puck squirts loose and one of ours (120) is elected to race it:
	# he is on the puck, so he takes no man, and the strong D whose ice holds it
	# is handed one instead of standing off the puck and every man.
	var brain: TeamBrain = _zone_brain()
	brain.force_retick()
	brain.tick(0.001, _make_5v5_zone_snapshot())
	var snap: WorldSnapshot = _make_5v5_zone_snapshot()
	snap.puck_state.carrier_peer_id = -1
	snap.puck_state.position = Vector3(8.0, 0.0, 24.5)
	snap.puck_state.velocity = Vector3(-1.0, 0.0, 0.5)
	snap.closest_to_puck_by_team[TEAM_ID] = 120
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_false(brain.threat_assignments.has(120), "the chaser takes no man")
	var owner_slot: int = AIZoneCoverage.pressure_owner(
			brain.strong_x(), GameRules.GOAL_LINE_Z, snap.puck_state.position)
	var area_owner: int = -1
	for pid: int in brain.slot_assignments:
		if brain.slot_assignments[pid] == owner_slot:
			area_owner = pid
	assert_ne(area_owner, 120, "fixture sanity: the chaser is not the area's owner")
	assert_true(brain.threat_assignments.has(area_owner),
			"the area's owner covers a man; partition %s" % str(brain.threat_assignments))


# Their point man (200) on the puck at the strong point, a man on the weak wall
# (230) whom our strong D (140) is skating across to, and our weak D (130) on
# the net-front man (210). `puck` moves the carrier.
func _label_swap_snapshot(puck: Vector3 = Vector3(1.9, 0.0, 16.0)) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(2.0, 0.0, 21.8), Vector3.ZERO],
			[110, 0, Vector3(-1.2, 0.0, 16.8), Vector3.ZERO],
			[120, 0, Vector3(1.5, 0.0, 15.4), Vector3.ZERO],
			[130, 0, Vector3(0.2, 0.0, 23.5), Vector3.ZERO],
			[140, 0, Vector3(-4.5, 0.0, 22.0), Vector3(-6.0, 0.0, 3.0)],
			[200, 1, puck, Vector3.ZERO],
			[210, 1, Vector3(0.9, 0.0, 24.7), Vector3.ZERO],
			[220, 1, Vector3(1.2, 0.0, 21.1), Vector3.ZERO],
			[230, 1, Vector3(-7.1, 0.0, 20.8), Vector3.ZERO],
			[240, 1, Vector3(-3.7, 0.0, 15.8), Vector3.ZERO]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var p := PuckNetworkState.new()
	p.carrier_peer_id = 200
	p.position = puck
	snap.puck_state = p
	return snap


func _label_swap_brain() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1, 230: 1, 240: 1}
	var brain := TeamBrain.new(TEAM_ID, team_map, {}, 5,
			{100: 0, 110: 1, 120: 2, 130: 3, 140: 4})
	brain.slot_assignments = {100: AIRoleSlots.Slot.ZONE_C,
			110: AIRoleSlots.Slot.ZONE_W_WEAK, 120: AIRoleSlots.Slot.ZONE_W_STRONG,
			130: AIRoleSlots.Slot.ZONE_D_WEAK, 140: AIRoleSlots.Slot.ZONE_D_STRONG}
	brain.threat_assignments = {100: 220, 110: 240, 130: 210, 140: 230}
	return brain


func test_a_d_whose_man_only_his_label_may_have_keeps_the_label() -> void:
	# Skating across to the weak wall, the strong D reads nearer the net-front
	# post than his partner; swapped, the weak D's area (the box) would not
	# hold his man, and the partner who could have him has the net-front man.
	var snap: WorldSnapshot = _label_swap_snapshot()
	var brain: TeamBrain = _label_swap_brain()
	var raced: Dictionary = AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.DZONE, brain._team_id_by_peer,
			brain.slot_assignments, 1.0, {}, brain._position_by_peer)
	assert_eq(raced[140], AIRoleSlots.Slot.ZONE_D_WEAK,
			"fixture sanity: the race alone swaps the D labels")
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(140), AIRoleSlots.Slot.ZONE_D_STRONG)
	assert_eq(brain.get_slot(130), AIRoleSlots.Slot.ZONE_D_WEAK)
	assert_eq(brain.assigned_threat(140), 230, "the weak-wall man stays covered")
	assert_eq(brain.assigned_threat(130), 210)


func test_a_puck_in_the_low_battle_is_raced_whatever_man_the_d_had() -> void:
	# The puck comes down to the strong corner: its owner's area is everyone's,
	# so no man pins a label, and the D nearer the battle takes it.
	var snap: WorldSnapshot = _label_swap_snapshot(Vector3(9.0, 0.0, 26.1))
	snap.skater_states[140].velocity = Vector3.ZERO
	var brain: TeamBrain = _label_swap_brain()
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(130), AIRoleSlots.Slot.ZONE_D_STRONG)
	assert_eq(brain.get_slot(140), AIRoleSlots.Slot.ZONE_D_WEAK)


func test_the_net_front_d_waits_for_his_partner_before_he_goes_to_the_corner() -> void:
	# The same puck, his partner still skating the other way: the carrier can be
	# at the net first, so the D there stays.
	var brain: TeamBrain = _label_swap_brain()
	brain.force_retick()
	brain.tick(0.001, _label_swap_snapshot(Vector3(9.0, 0.0, 26.1)))
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(130), AIRoleSlots.Slot.ZONE_D_WEAK)
	assert_eq(brain.get_slot(140), AIRoleSlots.Slot.ZONE_D_STRONG)


# Their point man (200) walking the strong point toward the middle, our strong
# winger (120, on the puck) drifting in with him, and our weak winger (110)
# riding the weak-point man (240) in. `puck` moves the carrier; `drift` scales
# the wingers' velocities.
func _winger_swap_snapshot(puck: Vector3 = Vector3(2.8, 0.0, 15.7),
		drift: float = 1.0) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(1.3, 0.0, 20.0), Vector3.ZERO],
			[110, 0, Vector3(-1.5, 0.0, 15.5), Vector3(7.0 * drift, 0.0, 0.0)],
			[120, 0, Vector3(1.5, 0.0, 16.5), Vector3(-7.0 * drift, 0.0, 0.0)],
			[130, 0, Vector3(-0.5, 0.0, 24.6), Vector3.ZERO],
			[140, 0, Vector3(0.3, 0.0, 23.1), Vector3.ZERO],
			[200, 1, puck, Vector3.ZERO],
			[210, 1, Vector3(0.3, 0.0, 24.5), Vector3.ZERO],
			[220, 1, Vector3(1.1, 0.0, 21.1), Vector3.ZERO],
			[230, 1, Vector3(-7.5, 0.0, 19.8), Vector3.ZERO],
			[240, 1, Vector3(-3.6, 0.0, 15.8), Vector3(1.2, 0.0, 0.0)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var p := PuckNetworkState.new()
	p.carrier_peer_id = 200
	p.position = puck
	snap.puck_state = p
	return snap


func _winger_swap_brain() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1, 230: 1, 240: 1}
	var brain := TeamBrain.new(TEAM_ID, team_map, {}, 5,
			{100: 0, 110: 1, 120: 2, 130: 3, 140: 4})
	brain.slot_assignments = {100: AIRoleSlots.Slot.ZONE_C,
			110: AIRoleSlots.Slot.ZONE_W_WEAK, 120: AIRoleSlots.Slot.ZONE_W_STRONG,
			130: AIRoleSlots.Slot.ZONE_D_WEAK, 140: AIRoleSlots.Slot.ZONE_D_STRONG}
	brain.threat_assignments = {100: 220, 110: 240, 130: 210, 140: 230}
	return brain


func test_a_winger_whose_man_only_his_label_may_have_keeps_the_label() -> void:
	# The two wingers converge on the middle: the weak winger reads nearer the
	# strong post, but his man is on the weak side, outside the strong half.
	# Swapped, the two would cross the ice to trade him.
	var snap: WorldSnapshot = _winger_swap_snapshot()
	var brain: TeamBrain = _winger_swap_brain()
	var raced: Dictionary = AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.DZONE, brain._team_id_by_peer,
			brain.slot_assignments, 1.0, {}, brain._position_by_peer)
	assert_eq(raced[110], AIRoleSlots.Slot.ZONE_W_STRONG,
			"fixture sanity: the race alone swaps the winger labels")
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.get_slot(110), AIRoleSlots.Slot.ZONE_W_WEAK)
	assert_eq(brain.get_slot(120), AIRoleSlots.Slot.ZONE_W_STRONG)
	assert_eq(brain.assigned_threat(110), 240, "the weak winger keeps his man")


func test_a_strong_side_flip_still_mirrors_the_winger_labels() -> void:
	# The puck goes across to the other point: the weak winger's man is on the
	# new strong side, outside his own label's half, so nothing pins it and the
	# winger standing there takes the strong label.
	var snap: WorldSnapshot = _winger_swap_snapshot(Vector3(-3.0, 0.0, 15.7), 0.0)
	var brain: TeamBrain = _winger_swap_brain()
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.strong_x(), -1.0, "fixture sanity: the strong side flipped")
	assert_eq(brain.get_slot(110), AIRoleSlots.Slot.ZONE_W_STRONG)
	assert_eq(brain.get_slot(120), AIRoleSlots.Slot.ZONE_W_WEAK)


# ── A carrier at pace across our line ────────────────────────────────────────

# 5v5: their carrier just across our line on the left wall at `carrier_vel`, his
# two trailers still in the neutral zone; our D who rode him back (130) goal-side
# of him, our backchecker (110) a stride behind him.
func _entry_snapshot(carrier_vel: Vector3) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(1.0, 0.0, 16.0), Vector3(0.0, 0.0, 4.0)],
			[110, 0, Vector3(-7.5, 0.0, 6.5), Vector3(0.0, 0.0, 6.0)],
			[120, 0, Vector3(5.0, 0.0, 15.0), Vector3(0.0, 0.0, 4.0)],
			[130, 0, Vector3(-4.0, 0.0, 15.5), Vector3(0.0, 0.0, 6.5)],
			[140, 0, Vector3(1.5, 0.0, 12.0), Vector3(0.0, 0.0, 5.0)],
			[200, 1, Vector3(-8.0, 0.0, 9.0), carrier_vel],
			[210, 1, Vector3(-1.0, 0.0, -4.0), Vector3(0.0, 0.0, 9.0)],
			[220, 1, Vector3(1.0, 0.0, -7.0), Vector3(0.0, 0.0, 9.0)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 200
	puck.position = Vector3(-8.0, 0.0, 9.0)
	snap.puck_state = puck
	return snap


func _entry_brain() -> TeamBrain:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1}
	return TeamBrain.new(TEAM_ID, team_map, {}, 5,
			{100: 0, 110: 1, 120: 2, 130: 3, 140: 4})


func test_a_carrier_at_pace_is_kept_by_the_zone_role_goal_side_of_him() -> void:
	var brain: TeamBrain = _entry_brain()
	brain.force_retick()
	brain.tick(0.001, _entry_snapshot(Vector3(0.0, 0.0, 9.0)))
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	var owner_slot: int = brain.pressure_slot_override()
	assert_ne(owner_slot, AIRoleSlots.Slot.NONE, "a carrier at pace has an owner")
	var holder: int = -1
	for pid: int in brain.slot_assignments:
		if brain.slot_assignments[pid] == owner_slot:
			holder = pid
	assert_ne(holder, 110, "not the backchecker he has already passed")
	brain.build_view()
	assert_eq(brain.get_view().pressure_slot_override(), owner_slot, "the view carries it")


func test_a_stalled_carrier_leaves_the_puck_to_its_area() -> void:
	var brain: TeamBrain = _entry_brain()
	brain.force_retick()
	brain.tick(0.001, _entry_snapshot(Vector3.ZERO))
	assert_eq(brain.pressure_slot_override(), AIRoleSlots.Slot.NONE)


# 5v5, a draw lost at our left dot (team 0 defends +z): their centre (200) has it
# on the dot, ours (100) a stride goal-side of him, our wingers inside, one D on
# the boards and one in front of the net.
func _lost_draw_snapshot() -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, Vector3(-6.7, 0.0, 22.5)], [110, Vector3(-2.0, 0.0, 21.9)],
			[120, Vector3(-0.8, 0.0, 21.9)], [130, Vector3(-11.4, 0.0, 21.9)],
			[140, Vector3(-2.0, 0.0, 23.9)],
			[200, Vector3(-6.7, 0.0, 19.6)], [210, Vector3(-2.0, 0.0, 20.1)],
			[220, Vector3(-11.4, 0.0, 20.1)], [230, Vector3(1.2, 0.0, 8.8)],
			[240, Vector3(-6.7, 0.0, 8.8)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[1]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 200
	puck.position = Vector3(-6.2, 0.0, 20.2)
	snap.puck_state = puck
	return snap


func test_a_lost_draw_is_the_centres_who_is_already_on_their_centre() -> void:
	var team_map: Dictionary = {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1, 230: 1, 240: 1}
	var brain := TeamBrain.new(TEAM_ID, team_map, {}, 5,
			{100: 0, 110: 1, 120: 2, 130: 3, 140: 4})
	brain.force_retick()
	brain.tick(0.001, _lost_draw_snapshot())
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_eq(brain.pressure_slot_override(), brain.slot_assignments[100],
			"the man on the carrier owns him, whatever area the dot is in")
	assert_false(brain.threat_assignments.has(100), "and he covers no one else")
	var covered: Array = brain.threat_assignments.values()
	covered.sort()
	# Their weak point (230) is given up with the puck this low.
	assert_eq(covered, [210, 220, 240], "the rest take a man each: %s" % [brain.threat_assignments])
	for i: int in covered.size() - 1:
		assert_ne(covered[i], covered[i + 1], "no man is covered twice")


# 5v5 neutral zone: their carrier up the middle at the red line at pace, two
# wingers wide of him; our D pair back, one (140) in front of him, one (130)
# wide on the strong side; our forwards caught up the ice behind the play.
func _middle_rush_snapshot() -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in [
			[100, 0, Vector3(0.0, 0.0, -10.0), Vector3(0.0, 0.0, 7.0)],
			[110, 0, Vector3(-4.0, 0.0, -11.0), Vector3(0.0, 0.0, 7.0)],
			[120, 0, Vector3(4.0, 0.0, -11.0), Vector3(0.0, 0.0, 7.0)],
			[130, 0, Vector3(6.5, 0.0, 9.0), Vector3(0.0, 0.0, 6.0)],
			[140, 0, Vector3(-1.0, 0.0, 7.0), Vector3(0.0, 0.0, 6.0)],
			[200, 1, Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 8.5)],
			[210, 1, Vector3(-8.0, 0.0, -1.5), Vector3(0.0, 0.0, 8.5)],
			[220, 1, Vector3(8.0, 0.0, -1.5), Vector3(0.0, 0.0, 8.5)]]:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = 200
	puck.position = Vector3(1.0, 0.0, 0.0)
	snap.puck_state = puck
	return snap


func test_a_carrier_up_the_middle_is_the_back_line_d_in_front_of_him() -> void:
	var brain: TeamBrain = _entry_brain()
	brain.force_retick()
	brain.tick(0.001, _middle_rush_snapshot())
	assert_eq(brain.state, AIPossessionState.State.TRANS_DEFENSE,
			"fixture sanity: TRANS_DEFENSE")
	assert_true(AIRoleSlots.is_back_line_d(brain.slot_assignments.get(130, -1))
			and AIRoleSlots.is_back_line_d(brain.slot_assignments.get(140, -1)),
			"fixture sanity: the D pair is the back line; got %s" % str(brain.slot_assignments))
	var owner_slot: int = brain.pressure_slot_override()
	assert_eq(owner_slot, brain.slot_assignments[140],
			"the D on his line owns him, whichever post he holds")
	assert_true(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[140]))
	assert_false(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[130]),
			"and the D across from him does not")


func test_a_slowed_carrier_stays_with_the_d_whose_lane_he_is_in() -> void:
	# Elected while the carrier comes at pace, the D in front of him keeps him
	# once he slows and no election runs — not handed to BACK_STRONG's label.
	var brain: TeamBrain = _entry_brain()
	brain.force_retick()
	brain.tick(0.001, _middle_rush_snapshot())
	assert_eq(brain.pressure_slot_override(), brain.slot_assignments[140],
			"fixture sanity: 140 elected")
	var slowed: WorldSnapshot = _middle_rush_snapshot()
	slowed.skater_states[200].velocity = Vector3(-1.0, 0.0, 1.0)
	brain.force_retick()
	brain.tick(0.001, slowed)
	assert_eq(brain.state, AIPossessionState.State.TRANS_DEFENSE, "fixture sanity")
	assert_true(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[140]),
			"the D on him keeps him; slots %s, owner %s" % [str(brain.slot_assignments),
					AIRoleSlots.label(brain.pressure_slot_override())])


func test_a_carrier_cutting_across_is_switched_to_the_d_on_that_side() -> void:
	# The D-to-D switch: no longer coming at our net, he skates across the ice
	# toward 130's lane, and he is 130's.
	var brain: TeamBrain = _entry_brain()
	brain.force_retick()
	brain.tick(0.001, _middle_rush_snapshot())
	assert_eq(brain.pressure_slot_override(), brain.slot_assignments[140],
			"fixture sanity: 140 elected")
	var across: WorldSnapshot = _middle_rush_snapshot()
	across.skater_states[200].position = Vector3(3.0, 0.0, 0.0)
	across.puck_state.position = Vector3(3.0, 0.0, 0.0)
	across.skater_states[200].velocity = Vector3(8.0, 0.0, 1.0)
	brain.force_retick()
	brain.tick(0.001, across)
	assert_true(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[130]),
			"the D on the side he picked takes him; slots %s, owner %s" % [
					str(brain.slot_assignments),
					AIRoleSlots.label(brain.pressure_slot_override())])


func test_a_carrier_down_the_wall_is_the_d_on_that_side_not_the_higher_one() -> void:
	# Their winger carries down 130's wall at pace. 140, in the middle, is the
	# higher of the pair, so his stick gets onto the winger's line farther out;
	# crossing to him leaves the middle to the man driving it.
	var brain: TeamBrain = _entry_brain()
	var wall: WorldSnapshot = _middle_rush_snapshot()
	wall.skater_states[200].position = Vector3(1.0, 0.0, -1.5)
	wall.skater_states[220].position = Vector3(8.5, 0.0, 0.0)
	wall.skater_states[220].velocity = Vector3(-1.5, 0.0, 6.0)
	wall.skater_states[140].position = Vector3(0.0, 0.0, 4.0)
	wall.skater_states[130].position = Vector3(5.0, 0.0, 10.0)
	wall.puck_state.carrier_peer_id = 220
	wall.puck_state.position = wall.skater_states[220].position
	brain.force_retick()
	brain.tick(0.001, wall)
	assert_eq(brain.state, AIPossessionState.State.TRANS_DEFENSE, "fixture sanity")
	var dir: Vector3 = (Vector3(0.0, 0.0, GameRules.GOAL_LINE_Z)
			- wall.skater_states[220].position).normalized()
	assert_gt(wall.skater_states[220].velocity.dot(dir), AIRoleRushD.GAP_UP_CLOSING_M_S,
			"fixture sanity: he comes at our net at pace")
	assert_eq(AIRoleSlots.carrier_owner(wall, 0, GameRules.GOAL_LINE_Z, brain._team_id_by_peer,
			[130, 140], brain._caps_by_peer, -1), 140,
			"fixture sanity: the cut-off alone names the higher D")
	assert_true(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[130]),
			"the D on his side has him; slots %s, owner %s" % [str(brain.slot_assignments),
					AIRoleSlots.label(brain.pressure_slot_override())])
	assert_false(AIRoleSlots.owns_back_line_carrier(brain, brain.slot_assignments[140]),
			"and the D in the middle stays there")


func test_zone_coverage_takes_no_man_still_up_the_ice() -> void:
	# His trailers are in the neutral zone: escorting them walks the coverage
	# away from the puck. A third man already in front of our net gives the
	# matching someone to cover, so the trailers lose to him on the merits.
	var brain := TeamBrain.new(TEAM_ID, {100: 0, 110: 0, 120: 0, 130: 0, 140: 0,
			200: 1, 210: 1, 220: 1, 230: 1}, {}, 5,
			{100: 0, 110: 1, 120: 2, 130: 3, 140: 4})
	var snap: WorldSnapshot = _entry_snapshot(Vector3(0.0, 0.0, 9.0))
	var slot_man := SkaterNetworkState.new()
	slot_man.position = Vector3(3.0, 0.0, OUR_NET_Z - 6.0)
	snap.skater_states[230] = slot_man
	brain.force_retick()
	brain.tick(0.001, snap)
	assert_eq(brain.state, AIPossessionState.State.DZONE, "fixture sanity: DZONE")
	assert_true(230 in brain.threat_assignments.values(),
			"the man in front of our net is covered; got %s" % str(brain.threat_assignments))
	for def_pid: int in brain.threat_assignments:
		assert_false(brain.threat_assignments[def_pid] in [210, 220],
				"peer %d covers a man up the ice" % def_pid)


# ── Whether we have the numbers (their rush read of our attack) ─────────────
# Our three a stride short of their line at speed; their lone D backing in
# ahead, and `backcheckers` of theirs on our hip. Team 0 attacks -Z.
func _three_on_one(backcheckers: int, carrier: int = 100) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	var v := Vector3(0.0, 0.0, -7.0)
	var rows: Array = [[100, 0, Vector3(-6.0, 0.0, -1.5), v],
			[110, 0, Vector3(-1.0, 0.0, -1.0), v],
			[120, 0, Vector3(4.0, 0.0, -1.0), v],
			[200, 1, Vector3(0.0, 0.0, -7.5), Vector3(0.0, 0.0, -3.0)]]
	for i: int in backcheckers:
		rows.append([210 + i, 1, Vector3(-4.0 + 5.0 * i, 0.0, 1.5), Vector3(0.0, 0.0, -7.5)])
	for r: Array in rows:
		var s := SkaterNetworkState.new()
		s.position = r[2]
		s.velocity = r[3]
		snap.skater_states[r[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier
	puck.position = snap.skater_states[carrier].position
	snap.puck_state = puck
	return snap


func _numbers_up(snap: WorldSnapshot) -> bool:
	var team_map: Dictionary = {}
	for pid: int in snap.skater_states:
		team_map[pid] = 0 if pid < 200 else 1
	var brain := TeamBrain.new(TEAM_ID, team_map)
	brain._compute_tick(snap)
	return brain.numbers_up()


func test_a_three_on_one_is_numbers_up() -> void:
	assert_true(_numbers_up(_three_on_one(0)))


func test_a_backchecker_on_the_hip_is_a_man_back() -> void:
	# Their own read counts him (AIRushRead.BACKCHECK_WINDOW_S): one makes it a
	# 3-on-2, still ours; two make it even.
	assert_true(_numbers_up(_three_on_one(1)), "3-on-2")
	assert_false(_numbers_up(_three_on_one(2)), "3-on-3")


func test_never_numbers_up_on_their_puck() -> void:
	assert_false(_numbers_up(_three_on_one(0, 200)))


# Our carrier a stride short of their line with two of ours behind him, moving
# at `mates_vel`; their lone D ahead.
func _carrier_and_two_behind(mates_vel: Vector3) -> WorldSnapshot:
	var snap: WorldSnapshot = _three_on_one(0)
	for pid: int in [110, 120]:
		var s: SkaterNetworkState = snap.skater_states[pid]
		s.position.z = 6.0
		s.velocity = mates_vel
	return snap


func test_men_standing_behind_the_puck_are_not_in_the_break() -> void:
	# They could arrive in time, so their side defends them (attackers), but a
	# carrier with two men standing behind him has no 3-on-1 to play.
	assert_false(_numbers_up(_carrier_and_two_behind(Vector3.ZERO)))


func test_trailers_skating_up_behind_the_puck_are_in_the_break() -> void:
	assert_true(_numbers_up(_carrier_and_two_behind(Vector3(0.0, 0.0, -7.0))))

