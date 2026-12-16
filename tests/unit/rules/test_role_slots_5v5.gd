extends GutTest

# AIRoleSlots5 — the position-aware 5v5 election (plan §1–§2). Pure-function:
# same snapshot harness as test_role_slots.gd. Peers 1–5 are team 0
# (defending +Z): lobby positions C=slot 0, LW=1, RW=2, LD=3, RD=4.

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const TEAM_ID: int = 0


func _make_snapshot(skaters: Array, carrier_pid: int = -1, puck_z: float = 0.0,
		puck_x: float = 0.0) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for entry: Array in skaters:
		var s := SkaterNetworkState.new()
		s.position = entry[2]
		if entry.size() > 3:
			s.velocity = entry[3]
		snap.skater_states[entry[0]] = s
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	if carrier_pid != -1:
		for entry: Array in skaters:
			if entry[0] == carrier_pid:
				puck.position = entry[2]
				break
	else:
		puck.position = Vector3(puck_x, 0.0, puck_z)
	snap.puck_state = puck
	return snap


func _resolver(skaters: Array) -> Dictionary:
	var team_map: Dictionary = {}
	for entry: Array in skaters:
		team_map[entry[0]] = entry[1]
	return team_map


# Standard lineup: peer 1=C, 2=LW, 3=RW, 4=LD, 5=RD.
func _positions() -> Dictionary:
	return {1: 0, 2: 1, 3: 2, 4: 3, 5: 4}


func _assign(skaters: Array, state: int, carrier_pid: int = -1,
		puck_z: float = 0.0, puck_x: float = 0.0, prev: Dictionary = {},
		strong_x: float = 1.0, positions: Dictionary = {},
		carrier_lane: int = 0) -> Dictionary:
	var snap: WorldSnapshot = _make_snapshot(skaters, carrier_pid, puck_z, puck_x)
	var pos: Dictionary = positions if not positions.is_empty() else _positions()
	return AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z, state,
			_resolver(skaters), prev, strong_x, {}, pos, carrier_lane)


func _slot_of(assignments: Dictionary, slot: int) -> int:
	for pid: int in assignments:
		if assignments[pid] == slot:
			return pid
	return -1


# ── Slot sets ────────────────────────────────────────────────────────────────

func test_every_state_fields_five_distinct_jobs() -> void:
	# Every possession state must give 5 peers 5 assignments (MARK repeats
	# by design in TRANS_DEFENSE; all other states hand out distinct slots).
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 5)], [2, 0, Vector3(-5, 0, 8)],
		[3, 0, Vector3(5, 0, 8)], [4, 0, Vector3(-4, 0, 16)],
		[5, 0, Vector3(4, 0, 16)],
		[10, 1, Vector3(0, 0, -10)],
	]
	for state: int in [AIPossessionState.State.DZONE, AIPossessionState.State.OZONE,
			AIPossessionState.State.TRANS_OFFENSE, AIPossessionState.State.TRANS_DEFENSE,
			AIPossessionState.State.NEUTRAL, AIPossessionState.State.BREAKOUT,
			AIPossessionState.State.FORECHECK]:
		var a: Dictionary = _assign(skaters, state, -1, -12.0)
		assert_eq(a.size(), 5, "state %d must slot all five skaters" % state)


# ── Group scoping: D stay home, F play forward ───────────────────────────────

func test_ozone_points_go_to_the_defensemen() -> void:
	# Both D are FURTHER from the point spots than the forwards are — group
	# scoping must still hand them the points (position identity, not
	# proximity, decides who plays D).
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -20)],    # C deep in the O-zone
		[2, 0, Vector3(-8, 0, -18)],   # LW low
		[3, 0, Vector3(8, 0, -6)],     # RW right at the blue line
		[4, 0, Vector3(-2, 0, 2)],     # LD back in the NZ
		[5, 0, Vector3(2, 0, 2)],      # RD back in the NZ
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 1)
	assert_eq(a[1], AIRoleSlots.Slot.CARRIER)
	var point_holders: Array[int] = [
		_slot_of(a, AIRoleSlots.Slot.POINT_STRONG),
		_slot_of(a, AIRoleSlots.Slot.POINT_WEAK)]
	point_holders.sort()
	assert_eq(point_holders, [4, 5] as Array[int],
			"the D group owns the points even when a forward is nearer")
	# The remaining forwards fill the low F jobs.
	assert_true(a[2] == AIRoleSlots.Slot.NET_FRONT or a[2] == AIRoleSlots.Slot.HIGH_SLOT)
	assert_true(a[3] == AIRoleSlots.Slot.NET_FRONT or a[3] == AIRoleSlots.Slot.HIGH_SLOT)


func test_dzone_defensemen_take_the_low_zone() -> void:
	# Puck deep in our corner: the D pair mans the battle + net front; the
	# forwards take the C/wall/weak-high coverage.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 14)],
		[2, 0, Vector3(-6, 0, 15)],
		[3, 0, Vector3(6, 0, 15)],
		[4, 0, Vector3(-3, 0, 22)],
		[5, 0, Vector3(3, 0, 22)],
		[10, 1, Vector3(9, 0, 23)],  # opp carrier in our strong-side corner
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.DZONE, 10,
			23.0, 9.0)
	var d_slots: Array[int] = [a[4], a[5]]
	d_slots.sort()
	assert_eq(d_slots, [AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.ZONE_D_WEAK] as Array[int])
	var f_slots: Array[int] = [a[1], a[2], a[3]]
	f_slots.sort()
	assert_eq(f_slots, [AIRoleSlots.Slot.ZONE_C, AIRoleSlots.Slot.ZONE_W_STRONG,
			AIRoleSlots.Slot.ZONE_W_WEAK] as Array[int])


func test_forecheck_f1_is_a_forward_and_line_is_held_by_d() -> void:
	# Opp retrieving deep in THEIR zone (team 0 attacks -Z). Even with a D
	# parked nearest the puck, F1 comes from the F group; the D pair holds
	# the offensive blue line.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -14)],
		[2, 0, Vector3(-6, 0, -12)],
		[3, 0, Vector3(6, 0, -12)],
		[4, 0, Vector3(-1, 0, -20)],   # LD (mis)parked closest to the puck
		[5, 0, Vector3(2, 0, -4)],
		[10, 1, Vector3(0, 0, -24)],   # opp carrier behind their net
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.FORECHECK, 10)
	var f1: int = _slot_of(a, AIRoleSlots.Slot.F1_PRESSURE)
	assert_true(f1 in [1, 2, 3], "F1 must be a forward, got peer %d" % f1)
	var dp: Array[int] = [
		_slot_of(a, AIRoleSlots.Slot.DP_STRONG),
		_slot_of(a, AIRoleSlots.Slot.DP_WEAK)]
	dp.sort()
	assert_eq(dp, [4, 5] as Array[int], "the D pair holds the line")


func test_a_pinching_strong_point_keeps_his_job() -> void:
	# The strong point sinking down his wall at speed is the role doing its job,
	# not leaving it: the points are raced on the LATERAL trip, so his pinch
	# (and his momentum away from the line) does not hand the strong point to
	# the weak D sliding toward the middle — even with the lobby-side bias on
	# the weak D's side (RD is home on +X).
	var skaters: Array = [
		[1, 0, Vector3(6.8, 0, -21.0)],                          # carrier, strong wall
		[2, 0, Vector3(-6.0, 0, -20.0)],
		[3, 0, Vector3(0.5, 0, -16.0)],
		[4, 0, Vector3(5.2, 0, -11.5), Vector3(-2.0, 0, -5.4)],  # LD pinching on +X
		[5, 0, Vector3(-5.6, 0, -9.3), Vector3(2.6, 0, 0.0)],    # RD sliding in
	]
	var prev: Dictionary = {4: AIRoleSlots.Slot.POINT_STRONG, 5: AIRoleSlots.Slot.POINT_WEAK}
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 1, 0.0, 0.0, prev, 1.0)
	assert_eq(a[4], AIRoleSlots.Slot.POINT_STRONG, "the pinch stays the strong point's")
	assert_eq(a[5], AIRoleSlots.Slot.POINT_WEAK)


# ── Cross-fill: the emergent cover rotation ──────────────────────────────────

func test_d_carrier_vacated_point_is_covered_by_a_forward() -> void:
	# LD carries in the O-zone: only one D remains for two point slots, and a
	# forward takes the second ("D activates, F3 covers", plan §2).
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -18)],
		[2, 0, Vector3(-8, 0, -20)],
		[3, 0, Vector3(8, 0, -20)],
		[4, 0, Vector3(-4, 0, -16)],   # LD, deep with the puck
		[5, 0, Vector3(3, 0, -7)],     # RD at the line
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 4)
	assert_eq(a[4], AIRoleSlots.Slot.CARRIER)
	var point_holders: Array[int] = [
		_slot_of(a, AIRoleSlots.Slot.POINT_STRONG),
		_slot_of(a, AIRoleSlots.Slot.POINT_WEAK)]
	assert_has(point_holders, 5, "the remaining D holds one point")
	var filler: int = point_holders[0] if point_holders[1] == 5 else point_holders[1]
	assert_true(filler in [1, 2, 3],
			"a forward takes the vacated point, got peer %d" % filler)


func test_a_d_carriers_own_point_goes_to_the_soonest_forward() -> void:
	# The LD has carried it down the strong wall, off his point. That point is the
	# one a forward covers, the forward soonest up to it; his partner keeps the
	# point on his own side. Given the strong point as the one D left, the partner
	# crossed the ice to stand behind the carrier and the weak point he had left
	# went to whichever forward the net front and the high slot had not taken.
	var skaters: Array = [
		[1, 0, Vector3(-2, 0, -16)],    # C, nearest the carrier's point
		[2, 0, Vector3(-9, 0, -23)],
		[3, 0, Vector3(6, 0, -22)],
		[4, 0, Vector3(-10, 0, -15)],   # LD, 7 m inside the line with the puck
		[5, 0, Vector3(4, 0, -9.5)],    # RD on the weak point
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 4, 0.0, 0.0, {}, -1.0)
	assert_eq(a[4], AIRoleSlots.Slot.CARRIER)
	assert_eq(a[5], AIRoleSlots.Slot.POINT_WEAK,
			"his partner keeps his own side; got %s" % str(a))
	assert_eq(a[1], AIRoleSlots.Slot.POINT_STRONG,
			"the forward soonest to the carrier's point covers it; got %s" % str(a))
	var low: Array[int] = [a[2], a[3]]
	low.sort()
	var want: Array[int] = [AIRoleSlots.Slot.NET_FRONT, AIRoleSlots.Slot.HIGH_SLOT]
	want.sort()
	assert_eq(low, want, "the other two forwards stay low")


func test_a_d_carrying_on_his_point_holds_it() -> void:
	# LD has the puck on the strong point, a stride inside the line. He IS that
	# point: the RD takes the other, and no forward is pulled up to the line — the
	# third one is a low FINISHER (#942: four high, one low).
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -17)],
		[2, 0, Vector3(-8, 0, -20)],
		[3, 0, Vector3(8, 0, -22)],
		[4, 0, Vector3(6, 0, -9)],     # LD, carrying on the strong point
		[5, 0, Vector3(-3, 0, -9)],    # RD, weak point
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 4)
	assert_eq(a[4], AIRoleSlots.Slot.CARRIER)
	assert_eq(a[5], AIRoleSlots.Slot.POINT_WEAK, "the RD takes the point the carrier is not on")
	assert_eq(_slot_of(a, AIRoleSlots.Slot.POINT_STRONG), -1,
			"the carrier's own point is not handed out; got %s" % str(a))
	var f_slots: Array[int] = [a[1], a[2], a[3]]
	f_slots.sort()
	var want: Array[int] = [AIRoleSlots.Slot.FINISHER, AIRoleSlots.Slot.NET_FRONT,
			AIRoleSlots.Slot.HIGH_SLOT]
	want.sort()
	assert_eq(f_slots, want, "the forwards play net front, high slot and a low finisher")


func test_a_covered_point_stays_covered_until_the_d_is_back_on_it() -> void:
	# LD carrying 3 m inside the line: short of the slack past his stand, so fresh
	# he still holds it; but once a forward covers it, he must be back on the stand.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -17)],
		[2, 0, Vector3(-8, 0, -20)],
		[3, 0, Vector3(5, 0, -11)],
		[4, 0, Vector3(6, 0, -10.8)],  # LD, 3.0 m inside the line
		[5, 0, Vector3(-3, 0, -9)],
	]
	var fresh: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 4)
	assert_false(_forward_on_a_point(fresh),
			"inside the slack he still holds his point; got %s" % str(fresh))
	var prev: Dictionary = {4: AIRoleSlots.Slot.CARRIER, 5: AIRoleSlots.Slot.POINT_WEAK,
			3: AIRoleSlots.Slot.POINT_STRONG, 1: AIRoleSlots.Slot.HIGH_SLOT,
			2: AIRoleSlots.Slot.NET_FRONT}
	var held: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, 4, 0.0, 0.0, prev)
	assert_true(_forward_on_a_point(held),
			"a forward already covering keeps a point; got %s" % str(held))


func test_a_point_its_d_has_left_is_the_high_slot_of_the_forward_beside_it() -> void:
	# The RD carried down off the strong point and has just lost the puck there,
	# still skating in. The C was covering his point and is a few strides from
	# it; the LW held the high slot from low on the far wall. The high slot's job
	# is that point now, so it is the C's: raced to its post in the slot it went
	# to the LW, who skated the length of the zone up past him (#942's four high).
	var skaters: Array = [
		[1, 0, Vector3(-1.7, 0, -13.2), Vector3(-3.5, 0, 3.0)],   # C, heading up to the point
		[2, 0, Vector3(5.6, 0, -21.3), Vector3(-4.0, 0, 0.0)],    # LW, low on the far wall
		[3, 0, Vector3(-0.9, 0, -23.2)],                           # RW, net front
		[4, 0, Vector3(2.7, 0, -9.4)],                             # LD on the weak point
		[5, 0, Vector3(-4.4, 0, -16.2), Vector3(-1.0, 0, -4.0)],  # RD, 8.6 m inside the line
	]
	var prev: Dictionary = {1: AIRoleSlots.Slot.POINT_STRONG, 2: AIRoleSlots.Slot.HIGH_SLOT,
			3: AIRoleSlots.Slot.NET_FRONT, 4: AIRoleSlots.Slot.POINT_WEAK,
			5: AIRoleSlots.Slot.CARRIER}
	var a: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, -1, -16.5, -3.9,
			prev, -1.0)
	assert_eq(a[5], AIRoleSlots.Slot.POINT_STRONG, "the D keeps his label; got %s" % str(a))
	assert_eq(a[1], AIRoleSlots.Slot.HIGH_SLOT,
			"the forward beside the point covers it; got %s" % str(a))
	assert_eq(a[2], AIRoleSlots.Slot.FINISHER, "the low winger stays low; got %s" % str(a))
	# Back on his point, the high slot is raced to its own post again.
	skaters[4] = [5, 0, Vector3(-6.7, 0, -9.6)]
	var home: Dictionary = _assign(skaters, AIPossessionState.State.OZONE, -1, -16.5, -3.9,
			prev, -1.0)
	assert_eq(home[2], AIRoleSlots.Slot.HIGH_SLOT,
			"with both D home the slot's holder keeps it; got %s" % str(home))


func _forward_on_a_point(a: Dictionary) -> bool:
	for pid: int in [1, 2, 3]:
		if a.get(pid, -1) in [AIRoleSlots.Slot.POINT_STRONG, AIRoleSlots.Slot.POINT_WEAK]:
			return true
	return false


func test_trans_do_trailer_is_the_activating_d_when_a_forward_carries() -> void:
	# C carries the rush: wingers take the wide lanes, one D is the safety
	# valve, and the OTHER D joins as the trailer — the activating fourth man.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -2)],     # C with the puck in the NZ
		[2, 0, Vector3(-7, 0, 0)],
		[3, 0, Vector3(7, 0, 0)],
		[4, 0, Vector3(-3, 0, 6)],
		[5, 0, Vector3(3, 0, 8)],
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_OFFENSE, 1)
	assert_eq(a[1], AIRoleSlots.Slot.CARRIER)
	assert_eq(a[2], AIRoleSlots.Slot.LANE_L)
	assert_eq(a[3], AIRoleSlots.Slot.LANE_R)
	var trailer: int = _slot_of(a, AIRoleSlots.Slot.TRAILER)
	var valve: int = _slot_of(a, AIRoleSlots.Slot.DVALVE)
	assert_true(trailer in [4, 5], "the trailer is the activating D")
	assert_true(valve in [4, 5], "the valve is the other D")
	assert_ne(trailer, valve)


func test_trans_do_lanes_fill_round_a_carrier_on_the_wall() -> void:
	# The LW carries up his wall: the C nearest the middle drives it and the RW
	# keeps the far wing, rather than both outside with the LW's lane doubled.
	var skaters: Array = [
		[1, 0, Vector3(-1, 0, 0)],
		[2, 0, Vector3(-9, 0, -2)],    # LW with the puck on the left wall
		[3, 0, Vector3(8, 0, 0)],
		[4, 0, Vector3(-3, 0, 8)],
		[5, 0, Vector3(3, 0, 8)],
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_OFFENSE, 2,
			0.0, 0.0, {}, 1.0, {}, -1)
	assert_eq(a[2], AIRoleSlots.Slot.CARRIER)
	assert_eq(a[1], AIRoleSlots.Slot.LANE_L, "the C drives the middle lane")
	assert_eq(a[3], AIRoleSlots.Slot.LANE_R, "the RW keeps the far wing")


# ── TRANS_DEFENSE: contain from the D group, everyone else marks ──────────────────

func test_trans_od_is_the_1_1_3() -> void:
	# The set neutral-zone shape: three across our line, a middle "1" and a high
	# "1". Replaces the old CONTAIN + MARK x4, which had one body defending and
	# four escorting men.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 18)],     # C already home
		[2, 0, Vector3(-4, 0, -4)],
		[3, 0, Vector3(4, 0, -4)],
		[4, 0, Vector3(-2, 0, 10)],    # LD
		[5, 0, Vector3(2, 0, 8)],      # RD
		[10, 1, Vector3(0, 0, -2)],    # opp carrier at center
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)
	for slot: int in [AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots.Slot.BACK_MID,
			AIRoleSlots.Slot.BACK_WEAK, AIRoleSlots.Slot.NZ_MID,
			AIRoleSlots.Slot.NZ_F1]:
		assert_ne(_slot_of(a, slot), -1,
				"every layer is filled; missing slot %d" % slot)
	# Nobody is left marking a man — the structure is lanes, not men.
	for pid: int in a:
		assert_ne(a[pid], AIRoleSlots.Slot.MARK,
				"peer %d fell through to man-marking" % pid)


func test_trans_od_d_pair_is_d_scoped() -> void:
	# The D posts of our line belong to the D group even though a backchecking
	# forward is nearer our net — the F/D split is the identity layer.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 18)],     # C already home, deepest body
		[2, 0, Vector3(-4, 0, -4)],
		[3, 0, Vector3(4, 0, -4)],
		[4, 0, Vector3(-2, 0, 10)],    # LD
		[5, 0, Vector3(2, 0, 8)],      # RD
		[10, 1, Vector3(0, 0, -2)],
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)
	assert_true(_slot_of(a, AIRoleSlots.Slot.BACK_STRONG) in [4, 5],
			"BACK_STRONG is D-scoped")
	assert_true(_slot_of(a, AIRoleSlots.Slot.BACK_MID) in [4, 5],
			"BACK_MID is D-scoped")


func test_trans_od_back_line_cross_fills_when_both_d_are_caught() -> void:
	# Forecheck turnover: both D are caught at the opponent blue line while the
	# carrier breaks out through the NZ at full flight. Neither D can beat him
	# to our line (raw race + set margin), so the D-scoping must yield —
	# BACK_STRONG cross-fills to the deepest backchecker, and the caught D fall
	# to the jobs up the ice. Regression for "everyone marked a man but nobody picked up
	# the carrier": a hopeless front layer means the rush walks in unopposed.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 5)],        # C backchecking, deepest man back
		[2, 0, Vector3(-6, 0, -10)],     # LW deep on the dead forecheck
		[3, 0, Vector3(6, 0, -10)],      # RW deep
		[4, 0, Vector3(-5, 0, -7.8)],    # LD caught at their blue line
		[5, 0, Vector3(5, 0, -7.8)],     # RD caught at their blue line
		[10, 1, Vector3(0, 0, 0), Vector3(0, 0, 8.0)],  # carrier flying at our net
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)
	assert_eq(a[1], AIRoleSlots.Slot.BACK_STRONG,
			"the feasible backchecker picks up the carrier, not a caught D")
	for caught: int in [4, 5]:
		assert_true(a[caught] in [AIRoleSlots.Slot.NZ_F1,
				AIRoleSlots.Slot.NZ_MID,
				AIRoleSlots.Slot.BACK_WEAK,
				AIRoleSlots.Slot.BACK_MID],
				"caught D %d takes a recovery job, got %d" % [caught, a[caught]])


func test_trans_od_back_line_stays_d_scoped_when_a_d_can_beat_the_rush_home() -> void:
	# Same rush, but the valve D is home at center ice: he beats the carrier
	# back with the set margin in hand, so the D group keeps the front layer
	# even though the backchecking C is nearer our net. The deadline is a
	# feasibility floor, not a proximity contest.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 14)],       # C even deeper than the valve D
		[2, 0, Vector3(-6, 0, -10)],
		[3, 0, Vector3(6, 0, -10)],
		[4, 0, Vector3(-2, 0, 12)],      # LD home — feasible gap defender
		[5, 0, Vector3(5, 0, -7.8)],     # RD caught at their line
		[10, 1, Vector3(0, 0, -6), Vector3(0, 0, 7.0)],  # carrier entering the NZ
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)
	assert_eq(a[4], AIRoleSlots.Slot.BACK_STRONG,
			"a feasible D keeps the front layer over a deeper forward")


# Once nobody can be on our line before the carrier is (a carrier at speed a
# couple of metres off it, both D already back past it), the line is lost and
# BACK_STRONG rides him back: the D in the strong lane keeps him, though he is
# riding back hardest and so has the most to brake out to get back up to the
# post — whichever D he is.
func test_trans_od_a_lost_line_keeps_the_d_riding_the_strong_lane() -> void:
	for rider: int in [4, 5]:
		var other: int = 9 - rider
		var skaters: Array = [
			[1, 0, Vector3(0, 0, -6)],
			[2, 0, Vector3(-6, 0, -8)],
			[3, 0, Vector3(6, 0, -8)],
			[rider, 0, Vector3(2.0, 0, 8.9), Vector3(-0.9, 0, 6.6)],   # strong lane, riding back
			[other, 0, Vector3(-0.4, 0, 7.6), Vector3(0.2, 0, 4.9)],   # the middle, slower
			[10, 1, Vector3(4.9, 0, 4.9), Vector3(-2.2, 0, 8.9)],
		]
		var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)
		assert_eq(a[rider], AIRoleSlots.Slot.BACK_STRONG,
				"D %d riding him back in the strong lane keeps the carrier" % rider)


# #1029: a winger carries down the wall at our line, lost to him already. The
# strong-side D is riding him back half a second off his lane and not yet at the
# line's depth; his partner holds the middle, deeper. The partner crossing the
# post's depth changes nothing about who is on the carrier: read off the post's
# depth alone, that crossing handed him the strong post and swapped the pair's
# labels mid-rush. (Read off test_set_shape_rush_trace's v8.5/z24/c0, mirrored.)
func test_trans_od_a_lost_line_s_pair_keep_their_posts_as_one_passes_its_depth() -> void:
	for partner_z: float in [7.7, 7.9]:
		var skaters: Array = [
			[1, 0, Vector3(1.1, 0, -9.5), Vector3(0.9, 0, 8.5)],
			[2, 0, Vector3(7.9, 0, -7.7), Vector3(1.4, 0, 8.4)],
			[3, 0, Vector3(-5.6, 0, -11.5), Vector3(0.3, 0, 8.5)],
			[4, 0, Vector3(3.7, 0, 4.9), Vector3(2.9, 0, 5.8)],        # riding him back
			[5, 0, Vector3(-1.5, 0, partner_z), Vector3(0.0, 0, 5.2)],  # the middle
			[10, 1, Vector3(10.8, 0, 3.3), Vector3(0.0, 0, 8.5)],
		]
		var prev: Dictionary = {1: AIRoleSlots.Slot.NZ_MID, 2: AIRoleSlots.Slot.NZ_F1,
				3: AIRoleSlots.Slot.BACK_WEAK, 4: AIRoleSlots.Slot.BACK_STRONG,
				5: AIRoleSlots.Slot.BACK_MID}
		var a: Dictionary = _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10, 0.0,
				0.0, prev)
		assert_gt(GameRules.BLUE_LINE_Z, 7.7, "the fixture: the first depth is short of the post")
		assert_lt(GameRules.BLUE_LINE_Z, 7.9, "the fixture: the second is past it")
		assert_eq(a[4], AIRoleSlots.Slot.BACK_STRONG,
				"partner at z %.1f: the D on the carrier keeps the strong post" % partner_z)
		assert_eq(a[5], AIRoleSlots.Slot.BACK_MID,
				"partner at z %.1f: the middle stays the middle's" % partner_z)


# ── NEUTRAL: global chase, D shape behind ────────────────────────────────────

func test_neutral_chase_is_global_but_shape_is_grouped() -> void:
	# The RD is far and away nearest the loose puck — retrieval is a global
	# race, so he takes CHASE; a forward then cross-fills his DBACK post.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 8)],
		[2, 0, Vector3(-6, 0, 9)],
		[3, 0, Vector3(6, 0, 9)],
		[4, 0, Vector3(-4, 0, 12)],
		[5, 0, Vector3(2, 0, 1)],      # RD right beside the puck
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.NEUTRAL, -1, 0.0)
	assert_eq(a[5], AIRoleSlots.Slot.CHASE, "nearest body wins the loose puck race")
	assert_eq(a[4], AIRoleSlots.Slot.DBACK_L, "remaining D holds his side")
	var dback_r: int = _slot_of(a, AIRoleSlots.Slot.DBACK_R)
	assert_true(dback_r in [1, 2, 3], "a forward cross-fills the vacated D post")


# ── Home-side rest bias ──────────────────────────────────────────────────────

func test_home_side_bias_settles_symmetric_d_pair() -> void:
	# Both D dead-center and equidistant from both DBACK posts: the lobby
	# L/R identity decides — LD left, RD right.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -8)],
		[2, 0, Vector3(-9, 0, -6)],
		[3, 0, Vector3(9, 0, -6)],
		[4, 0, Vector3(0, 0, GameRules.BLUE_LINE_Z)],   # LD dead-center on our blue line
		[5, 0, Vector3(0, 0, 8.0)],    # RD dead-center, a hair deeper
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.NEUTRAL, -1, -3.0)
	assert_eq(a[4], AIRoleSlots.Slot.DBACK_L, "LD rests on the left post")
	assert_eq(a[5], AIRoleSlots.Slot.DBACK_R, "RD rests on the right post")


func test_home_side_bias_mirrors_for_the_team_defending_minus_z() -> void:
	# Team 1 faces +Z, so its left is +X: the LD rests on the +X post (DBACK_R),
	# the RD on -X (DBACK_L) — the mirror of the team-0 rest above.
	var skaters: Array = [
		[1, 1, Vector3(0, 0, 8)],
		[2, 1, Vector3(9, 0, 6)],
		[3, 1, Vector3(-9, 0, 6)],
		[4, 1, Vector3(0, 0, -GameRules.BLUE_LINE_Z)],  # LD dead-center on our blue line
		[5, 1, Vector3(0, 0, -8.0)],   # RD dead-center, a hair deeper
	]
	var snap: WorldSnapshot = _make_snapshot(skaters, -1, 3.0)
	var a: Dictionary = AIRoleSlots5.assign(snap, 1, -OUR_NET_Z,
			AIPossessionState.State.NEUTRAL, _resolver(skaters), {}, 1.0, {},
			_positions())
	assert_eq(a[4], AIRoleSlots.Slot.DBACK_R, "team 1's LD rests on the +X post")
	assert_eq(a[5], AIRoleSlots.Slot.DBACK_L, "team 1's RD rests on the -X post")


func test_kinematic_advantage_overrides_home_bias() -> void:
	# The pair has fully exchanged sides mid-play: RD is far left, LD far
	# right. The 0.35 s rest bias must not drag them across each other.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, -8)],
		[2, 0, Vector3(-9, 0, -6)],
		[3, 0, Vector3(9, 0, -6)],
		[4, 0, Vector3(9, 0, 7.0)],    # LD holding the RIGHT side
		[5, 0, Vector3(-9, 0, 7.0)],   # RD holding the LEFT side
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.NEUTRAL, -1, -3.0)
	assert_eq(a[4], AIRoleSlots.Slot.DBACK_R, "exchanged LD keeps the right post")
	assert_eq(a[5], AIRoleSlots.Slot.DBACK_L, "exchanged RD keeps the left post")


# ── Strong/weak emergence ────────────────────────────────────────────────────

func test_strong_side_d_wins_the_corner_battle() -> void:
	# Puck in our LEFT corner (strong_x = -1): whichever D is nearer that
	# battle takes ZONE_D_STRONG; the other fronts the net.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 14)],
		[2, 0, Vector3(-6, 0, 15)],
		[3, 0, Vector3(6, 0, 15)],
		[4, 0, Vector3(-5, 0, 21)],    # LD nearest the left-corner battle
		[5, 0, Vector3(3, 0, 21)],
		[10, 1, Vector3(-9, 0, 23)],
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.DZONE, 10,
			23.0, -9.0, {}, -1.0)
	assert_eq(a[4], AIRoleSlots.Slot.ZONE_D_STRONG)
	assert_eq(a[5], AIRoleSlots.Slot.ZONE_D_WEAK)


func test_a_kept_body_holds_his_slot_against_the_race() -> void:
	# The same corner battle, with RD named kept on ZONE_D_STRONG: he holds it
	# though LD is nearer the puck, and LD takes the post left over.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 14)],
		[2, 0, Vector3(-6, 0, 15)],
		[3, 0, Vector3(6, 0, 15)],
		[4, 0, Vector3(-5, 0, 21)],
		[5, 0, Vector3(3, 0, 21)],
		[10, 1, Vector3(-9, 0, 23)],
	]
	var snap: WorldSnapshot = _make_snapshot(skaters, 10)
	var a: Dictionary = AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.DZONE, _resolver(skaters), {}, -1.0, {}, _positions(),
			0, {5: AIRoleSlots.Slot.ZONE_D_STRONG})
	assert_eq(a[5], AIRoleSlots.Slot.ZONE_D_STRONG)
	assert_eq(a[4], AIRoleSlots.Slot.ZONE_D_WEAK)
	var held: Dictionary = {}
	for pid: int in a:
		assert_false(held.has(a[pid]), "slot %d handed out twice: %s" % [a[pid], str(a)])
		held[a[pid]] = true


func test_the_zone_label_pairs_are_the_d_and_the_wingers() -> void:
	for slot: int in [AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.ZONE_D_WEAK,
			AIRoleSlots.Slot.ZONE_W_STRONG, AIRoleSlots.Slot.ZONE_W_WEAK]:
		var partner: int = AIRoleSlots5.zone_pair_partner(slot)
		assert_ne(partner, slot)
		assert_eq(AIRoleSlots5.zone_pair_partner(partner), slot, "the pair is mutual")
	assert_eq(AIRoleSlots5.zone_pair_partner(AIRoleSlots.Slot.ZONE_D_STRONG),
			AIRoleSlots.Slot.ZONE_D_WEAK)
	assert_eq(AIRoleSlots5.zone_pair_partner(AIRoleSlots.Slot.ZONE_W_STRONG),
			AIRoleSlots.Slot.ZONE_W_WEAK)
	assert_eq(AIRoleSlots5.zone_pair_partner(AIRoleSlots.Slot.ZONE_C), AIRoleSlots.Slot.NONE)


func test_missing_positions_default_to_forward_group() -> void:
	# Peers with no lobby position (tests / degenerate rosters) are rovers:
	# they can fill F jobs and cross-fill D posts, and nothing crashes.
	var skaters: Array = [
		[1, 0, Vector3(0, 0, 5)], [2, 0, Vector3(-5, 0, 8)],
		[3, 0, Vector3(5, 0, 8)], [4, 0, Vector3(-4, 0, 16)],
		[5, 0, Vector3(4, 0, 16)],
	]
	var a: Dictionary = AIRoleSlots5.assign(
			_make_snapshot(skaters, -1, -12.0), TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.FORECHECK, _resolver(skaters), {}, 1.0, {}, {})
	assert_eq(a.size(), 5, "all five slotted even with no position data")


# ── The spare body while our own pass is in flight ───────────────────────────

# Our-possession lineup deep in THEIR zone (we defend +Z, so attack -Z).
func _ozone_lineup() -> Array:
	return [
		[1, TEAM_ID, Vector3(0.0, 0.0, -18.0)],    # C
		[2, TEAM_ID, Vector3(-7.0, 0.0, -20.0)],   # LW
		[3, TEAM_ID, Vector3(7.0, 0.0, -20.0)],    # RW
		[4, TEAM_ID, Vector3(-5.0, 0.0, -8.0)],    # LD
		[5, TEAM_ID, Vector3(5.0, 0.0, -8.0)],     # RD
		[90, 1 - TEAM_ID, Vector3(0.0, 0.0, -24.0)],
	]


func test_our_pass_in_flight_leaves_a_spare_body() -> void:
	# OZONE specs four slots; CARRIER is assigned separately and only when one
	# of OURS actually holds the puck. So the moment we pass, a body is spare —
	# measured at 46% of our offensive-possession ticks, in 0.40 s episodes.
	var lineup: Array = _ozone_lineup()
	var carried: Dictionary = _assign(lineup, AIPossessionState.State.OZONE, 1)
	assert_eq(_slot_of(carried, AIRoleSlots.Slot.CARRIER), 1,
			"while we carry, the puck holder is CARRIER")
	assert_eq(_slot_of(carried, AIRoleSlots.Slot.FINISHER), -1,
			"…and nobody is spare")

	# Same bodies, puck in flight between them: the spare is a third low
	# forward, not SUPPORT, whose O-zone post is at their line.
	var flight: Dictionary = _assign(lineup, AIPossessionState.State.OZONE, -1,
			-19.0, 3.0)
	assert_eq(_slot_of(flight, AIRoleSlots.Slot.CARRIER), -1,
			"no carrier to slot while it is in the air")
	var spare: int = _slot_of(flight, AIRoleSlots.Slot.FINISHER)
	assert_true(spare in [1, 2, 3], "a forward is the spare FINISHER; got %s" % str(flight))
	assert_eq(_slot_of(flight, AIRoleSlots.Slot.SUPPORT), -1,
			"nobody is sent up to SUPPORT's post")
	assert_eq(flight.size(), lineup.size() - 1, "everybody still has a job")


func test_a_transition_pass_in_flight_still_spares_support() -> void:
	for state: int in [AIPossessionState.State.TRANS_OFFENSE,
			AIPossessionState.State.BREAKOUT]:
		var got: Dictionary = _assign(_ozone_lineup(), state, -1, -19.0, 3.0)
		assert_eq(_slot_of(got, AIRoleSlots.Slot.FINISHER), -1,
				"state %d: no FINISHER outside the zone: %s" % [state, str(got)])


func test_the_spare_body_is_never_given_a_defensive_role_while_we_attack() -> void:
	# MARK is the wrong job here twice over: the threat partition only runs in
	# DZONE / TRANS_DEFENSE, so it could never be assigned a man, and its
	# unassigned fallback is a defender's recovery read pointed at our own end —
	# during our own offensive possession.
	for state: int in [AIPossessionState.State.OZONE,
			AIPossessionState.State.TRANS_OFFENSE,
			AIPossessionState.State.BREAKOUT]:
		var got: Dictionary = _assign(_ozone_lineup(), state, -1, -19.0, 3.0)
		assert_eq(_slot_of(got, AIRoleSlots.Slot.MARK), -1,
				"state %d handed the spare body MARK: %s" % [state, str(got)])


func test_a_defensive_remainder_still_marks() -> void:
	# The other side of the same branch: an EXTRA body in a defensive state is a
	# genuine spare marker, and there the partition can actually give him a man.
	var lineup: Array = _ozone_lineup()
	lineup.append([6, TEAM_ID, Vector3(2.0, 0.0, 20.0)])   # sixth skater
	var got: Dictionary = _assign(lineup, AIPossessionState.State.DZONE, 90)
	assert_ne(_slot_of(got, AIRoleSlots.Slot.MARK), -1,
			"the extra defensive body marks; got %s" % str(got))


func test_trans_od_back_post_never_goes_to_a_man_behind_the_carrier() -> void:
	# A wide carrier has crossed our line, the puck a stride ahead of him. The LD
	# is goal-side of him but a stride short of the post (at the puck's depth),
	# the RD level, and the C 10 m behind the play flying back. Nobody makes the
	# deadline, and the C is the soonest to the spot only because the carrier is
	# already past it: a man behind the play cannot hold a post in front of him,
	# so the post stays with the D goal-side of him. (Read off the 5v5 set-shape
	# duel, mirrored.)
	var skaters: Array = [
		[1, 0, Vector3(-3.98, 0, -2.14), Vector3(-1.01, 0, 9.73)],   # C, behind the play
		[2, 0, Vector3(2.98, 0, 3.25), Vector3(3.16, 0, 9.47)],
		[3, 0, Vector3(-2.23, 0, -3.77), Vector3(-0.59, 0, 9.47)],
		[4, 0, Vector3(2.01, 0, 8.4), Vector3(2.92, 0, 5.15)],       # LD, goal-side
		[5, 0, Vector3(0.15, 0, 7.42), Vector3(2.32, 0, 6.51)],      # RD, level
		[10, 1, Vector3(-5.06, 0, 7.87), Vector3(3.17, 0, 8.62)],    # the carrier
	]
	var snap: WorldSnapshot = _make_snapshot(skaters, 10)
	snap.puck_state.position = Vector3(-4.79, 0.0, 8.84)
	var prev: Dictionary = {1: AIRoleSlots.Slot.NZ_MID, 2: AIRoleSlots.Slot.BACK_WEAK,
			3: AIRoleSlots.Slot.NZ_F1, 4: AIRoleSlots.Slot.BACK_STRONG,
			5: AIRoleSlots.Slot.BACK_MID}
	var a: Dictionary = AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.TRANS_DEFENSE, _resolver(skaters), prev, -1.0, {},
			_positions())
	assert_true(_slot_of(a, AIRoleSlots.Slot.BACK_STRONG) in [4, 5],
			"BACK_STRONG stays with a D, got peer %d" % _slot_of(a, AIRoleSlots.Slot.BACK_STRONG))


func test_trans_od_back_post_stays_with_the_d_riding_the_carrier_back() -> void:
	# The carrier crosses our line with both D riding him back a step behind in
	# depth (inside a stick: level, not beaten), the back posts riding
	# with him so nobody is deeper than them, and the C 7 m up the ice flying
	# back. Nobody makes BACK_STRONG's deadline; a D level with the carrier is
	# with him, and the C is soonest to the post only because the carrier is past
	# him. (Read off test_five_on_five_set_shape's v7.0/z24/c6, mirrored: #899.)
	var skaters: Array = [
		[1, 0, Vector3(2.7, 0, 0.0), Vector3(0.8, 0, 8.8)],      # C, behind the play
		[2, 0, Vector3(-0.5, 0, 0.9), Vector3(-5.1, 0, 8.1)],
		[3, 0, Vector3(0.0, 0, -2.7), Vector3(1.2, 0, 9.9)],
		[4, 0, Vector3(0.0, 0, 7.1), Vector3(0.7, 0, 7.4)],      # LD, a step behind
		[5, 0, Vector3(-2.1, 0, 6.9), Vector3(0.3, 0, 7.1)],     # RD, a step behind
		[10, 1, Vector3(4.2, 0, 7.4), Vector3(-0.4, 0, 8.8)],    # the carrier, at our line
	]
	var prev: Dictionary = {1: AIRoleSlots.Slot.NZ_F1, 2: AIRoleSlots.Slot.BACK_WEAK,
			3: AIRoleSlots.Slot.NZ_MID, 4: AIRoleSlots.Slot.BACK_STRONG,
			5: AIRoleSlots.Slot.BACK_MID}
	var a: Dictionary = AIRoleSlots5.assign(_make_snapshot(skaters, 10), TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.TRANS_DEFENSE, _resolver(skaters), prev, 1.0, {},
			_positions())
	assert_true(_slot_of(a, AIRoleSlots.Slot.BACK_STRONG) in [4, 5],
			"BACK_STRONG stays with a D, got peer %d" % _slot_of(a, AIRoleSlots.Slot.BACK_STRONG))
	assert_false(_slot_of(a, AIRoleSlots.Slot.NZ_F1) in [4, 5],
			"no D is sent up the ice as the first forechecker, got %s" % str(a))


func test_trans_od_a_man_more_than_a_stick_behind_the_carrier_is_behind_him() -> void:
	# The same entry with the C 3.7 m behind the carrier, flying in: past a stick
	# back he is behind the play, however fast, and the post is the D's.
	var skaters: Array = [
		[1, 0, Vector3(2.1, 0, 3.7), Vector3(-0.9, 0, 9.2)],     # C, 3.7 m behind
		[2, 0, Vector3(-0.5, 0, 0.9), Vector3(-5.1, 0, 8.1)],
		[3, 0, Vector3(0.0, 0, -2.7), Vector3(1.2, 0, 9.9)],
		[4, 0, Vector3(0.0, 0, 7.1), Vector3(0.7, 0, 7.4)],
		[5, 0, Vector3(-2.1, 0, 6.9), Vector3(0.3, 0, 7.1)],
		[10, 1, Vector3(4.2, 0, 7.4), Vector3(-0.4, 0, 8.8)],
	]
	var prev: Dictionary = {1: AIRoleSlots.Slot.NZ_F1, 2: AIRoleSlots.Slot.BACK_WEAK,
			3: AIRoleSlots.Slot.NZ_MID, 4: AIRoleSlots.Slot.BACK_STRONG,
			5: AIRoleSlots.Slot.BACK_MID}
	var a: Dictionary = AIRoleSlots5.assign(_make_snapshot(skaters, 10), TEAM_ID, OUR_NET_Z,
			AIPossessionState.State.TRANS_DEFENSE, _resolver(skaters), prev, 1.0, {},
			_positions())
	assert_true(_slot_of(a, AIRoleSlots.Slot.BACK_STRONG) in [4, 5],
			"BACK_STRONG stays with a D, got peer %d" % _slot_of(a, AIRoleSlots.Slot.BACK_STRONG))



# ── A man short in our own end (a penalty) ───────────────────────────────────

# Their carrier on our strong-side half wall. Ours: 1=C, 2=LW, 3=RW, 4=LD, 5=RD.
func _dzone_short(ours: Array) -> Dictionary:
	var skaters: Array = ours.duplicate()
	skaters.append([10, 1, Vector3(8.0, 0.0, OUR_NET_Z - 9.0)])
	return _assign(skaters, AIPossessionState.State.DZONE, 10)


func _our(seat: String) -> Array:
	match seat:
		"C":
			return [1, 0, Vector3(1.0, 0.0, OUR_NET_Z - 6.0)]
		"LW":
			return [2, 0, Vector3(-6.0, 0.0, OUR_NET_Z - 10.0)]
		"RW":
			return [3, 0, Vector3(7.0, 0.0, OUR_NET_Z - 10.0)]
		"LD":
			return [4, 0, Vector3(-2.0, 0.0, OUR_NET_Z - 2.5)]
	return [5, 0, Vector3(3.0, 0.0, OUR_NET_Z - 3.0)]


func test_with_a_defenseman_off_a_forward_fronts_the_net() -> void:
	for boxed: String in ["LD", "RD"]:
		var ours: Array = []
		for seat: String in ["C", "LW", "RW", "LD", "RD"]:
			if seat != boxed:
				ours.append(_our(seat))
		var a: Dictionary = _dzone_short(ours)
		assert_ne(_slot_of(a, AIRoleSlots.Slot.ZONE_D_STRONG), -1, "%s off" % boxed)
		var net_front: int = _slot_of(a, AIRoleSlots.Slot.ZONE_D_WEAK)
		assert_true(net_front in [1, 2, 3], "%s off: a forward takes the net front" % boxed)
		assert_ne(_slot_of(a, AIRoleSlots.Slot.ZONE_C), -1, "%s off: the slot is held" % boxed)
		assert_eq(_slot_of(a, AIRoleSlots.Slot.ZONE_W_WEAK), -1,
				"%s off: the weak-side winger's is the ice given up" % boxed)


func test_with_a_forward_off_both_defensemen_stay_low() -> void:
	var a: Dictionary = _dzone_short([_our("C"), _our("LW"), _our("LD"), _our("RD")])
	var low: Array[int] = [a[4], a[5]]
	low.sort()
	assert_eq(low, [AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.ZONE_D_WEAK] as Array[int])
	assert_eq(_slot_of(a, AIRoleSlots.Slot.ZONE_W_WEAK), -1)


func test_three_men_hold_the_puck_the_net_front_and_the_slot() -> void:
	var a: Dictionary = _dzone_short([_our("C"), _our("RW"), _our("RD")])
	for slot: int in [AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots.Slot.ZONE_D_WEAK,
			AIRoleSlots.Slot.ZONE_C]:
		assert_ne(_slot_of(a, slot), -1, "%s is held" % AIRoleSlots.Slot.keys()[slot])


func test_a_full_team_still_keeps_the_net_front_for_a_defenseman() -> void:
	var a: Dictionary = _dzone_short(
			[_our("C"), _our("LW"), _our("RW"), _our("LD"), _our("RD")])
	assert_true(_slot_of(a, AIRoleSlots.Slot.ZONE_D_WEAK) in [4, 5])


# ── A man short, their puck outside our zone: the 1-3 ────────────────────────

# Their carrier coming out of his own end. Ours: 1=C, 2=LW, 3=RW, 4=LD, 5=RD.
func _set_shape_short(seats: Array[String]) -> Dictionary:
	var spots: Dictionary = {
		"C": [1, 0, Vector3(0.0, 0.0, -4.0)], "LW": [2, 0, Vector3(-6.0, 0.0, 2.0)],
		"RW": [3, 0, Vector3(6.0, 0.0, 2.0)], "LD": [4, 0, Vector3(-4.0, 0.0, 8.0)],
		"RD": [5, 0, Vector3(4.0, 0.0, 8.0)]}
	var skaters: Array = []
	for seat: String in seats:
		skaters.append(spots[seat])
	skaters.append([10, 1, Vector3(3.0, 0.0, -16.0)])
	return _assign(skaters, AIPossessionState.State.TRANS_DEFENSE, 10)


func _is_a_one_three(a: Dictionary, label: String) -> void:
	for slot: int in [AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots.Slot.BACK_MID,
			AIRoleSlots.Slot.BACK_WEAK]:
		assert_ne(_slot_of(a, slot), -1, "%s: %s is held"
				% [label, AIRoleSlots.Slot.keys()[slot]])
	assert_ne(_slot_of(a, AIRoleSlots.Slot.NZ_F1), -1, "%s: the one is the high man" % label)
	assert_eq(_slot_of(a, AIRoleSlots.Slot.NZ_MID), -1,
			"%s: the middle layer is the post given up" % label)


func test_a_man_short_the_set_shape_is_three_back_and_the_high_man() -> void:
	_is_a_one_three(_set_shape_short(["C", "LW", "LD", "RD"]), "a forward off")
	_is_a_one_three(_set_shape_short(["C", "LW", "RW", "RD"]), "a defenseman off")


func test_two_men_short_the_set_shape_is_the_three_back() -> void:
	var a: Dictionary = _set_shape_short(["C", "LD", "RD"])
	for slot: int in [AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots.Slot.BACK_MID,
			AIRoleSlots.Slot.BACK_WEAK]:
		assert_ne(_slot_of(a, slot), -1, "%s is held" % AIRoleSlots.Slot.keys()[slot])


func test_at_full_strength_the_set_shape_keeps_both_ones() -> void:
	var a: Dictionary = _set_shape_short(["C", "LW", "RW", "LD", "RD"])
	assert_ne(_slot_of(a, AIRoleSlots.Slot.NZ_F1), -1)
	assert_ne(_slot_of(a, AIRoleSlots.Slot.NZ_MID), -1)


# ── BREAKOUT_D2 is raced to where its role stands ────────────────────────────

func test_the_d_on_the_weak_side_is_the_reverse_valve() -> void:
	# A forward carries low in the strong corner with both D free: one beside
	# our net on the strong side, one already low on the weak side, where the
	# reverse valve stands (AIRoleBreakout, weak). Raced to the net front, the
	# strong-side D won it and crossed the ice to where his partner stood.
	var skaters: Array = [
		[1, 0, Vector3(9.0, 0.0, OUR_NET_Z - 3.0)],
		[2, 0, Vector3(-6.0, 0.0, 12.0)],
		[3, 0, Vector3(10.0, 0.0, 14.0)],
		[4, 0, Vector3(-8.0, 0.0, OUR_NET_Z - 4.0)],
		[5, 0, Vector3(2.5, 0.0, OUR_NET_Z - 2.0)],
	]
	var a: Dictionary = _assign(skaters, AIPossessionState.State.BREAKOUT, 1)
	assert_eq(_slot_of(a, AIRoleSlots.Slot.BREAKOUT_D2), 4,
			"the weak-side D holds the valve; got %s" % str(a))

