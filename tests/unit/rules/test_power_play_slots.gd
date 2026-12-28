extends GutTest

# AIPowerPlayShape through AIRoleSlots5.assign: a man up in their zone the
# election is the 1-3-1. Peers 1–5 are team 0 (defending +Z, attacking -Z, so
# the attackers' right is +x): C, LW, RW, LD, RD. Four killers stand in.

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const TEAM_ID: int = 0
const S := AIRoleSlots.Slot


func _post(slot: int) -> Vector3:
	return AIPowerPlayShape.post(slot, OUR_NET_Z)


func _caps(left_handed: bool) -> AISkaterCaps:
	var caps := AISkaterCaps.new()
	caps.is_left_handed = left_handed
	return caps


# `ours` is peer → position; `right_handed` names the right shots (the rest
# shoot left).
func _assign(ours: Dictionary, right_handed: Array[int] = [], carrier_pid: int = -1,
		prev: Dictionary = {}, man_up: bool = true,
		state: int = AIPossessionState.State.OZONE) -> Dictionary:
	var snap := WorldSnapshot.new()
	var team_map: Dictionary = {}
	var caps_by_peer: Dictionary = {}
	for pid: int in ours:
		var s := SkaterNetworkState.new()
		s.position = ours[pid]
		snap.skater_states[pid] = s
		team_map[pid] = TEAM_ID
		caps_by_peer[pid] = _caps(not right_handed.has(pid))
	for i: int in 4:
		var k := SkaterNetworkState.new()
		k.position = Vector3(-3.0 + 2.0 * i, 0.0, -22.0)
		snap.skater_states[10 + i] = k
		team_map[10 + i] = 1
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	puck.position = ours[carrier_pid] if carrier_pid != -1 else Vector3(0.0, 0.0, -12.0)
	snap.puck_state = puck
	return AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z, state, team_map, prev, 1.0,
			caps_by_peer, {1: 0, 2: 1, 3: 2, 4: 3, 5: 4}, 0, {}, man_up)


# Everyone in a clump at the top of their zone, so only the rules decide.
func _clump() -> Dictionary:
	return {1: Vector3(0, 0, -12), 2: Vector3(-1, 0, -12), 3: Vector3(1, 0, -12),
			4: Vector3(-1, 0, -10), 5: Vector3(1, 0, -10)}


func _slot_of(a: Dictionary, slot: int) -> int:
	var pid: Variant = a.find_key(slot)
	return pid if pid != null else -1


func _is_d(pid: int) -> bool:
	return pid == 4 or pid == 5


func test_the_posts_are_a_one_three_one() -> void:
	var top: Vector3 = _post(S.PP_POINT)
	var bumper: Vector3 = _post(S.PP_BUMPER)
	var low: Vector3 = _post(S.NET_FRONT)
	assert_almost_eq(top.x, 0.0, 0.001)
	assert_almost_eq(bumper.x, 0.0, 0.001)
	assert_almost_eq(low.x, 0.0, 0.001)
	assert_lt(_post(S.PP_FLANK_L).x, 0.0)
	assert_almost_eq(_post(S.PP_FLANK_R).x, -_post(S.PP_FLANK_L).x, 0.001)
	assert_almost_eq(_post(S.PP_FLANK_R).z, _post(S.PP_FLANK_L).z, 0.001)
	# Top to bottom toward their net (-z), every post inside their zone.
	assert_lt(top.z, -GameRules.BLUE_LINE_Z, "the top is inside their line")
	assert_lt(_post(S.PP_FLANK_R).z, top.z, "the flanks are below the top")
	assert_lt(bumper.z, _post(S.PP_FLANK_R).z, "the bumper is below the flanks' height")
	assert_lt(low.z, bumper.z, "the net front is the low one")
	assert_gt(low.z, -GameRules.GOAL_LINE_Z, "and in front of their goal line")


func test_a_man_up_the_five_take_the_five_posts() -> void:
	var a: Dictionary = _assign(_clump())
	assert_eq(a.size(), 5)
	for slot: int in [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R, S.PP_BUMPER, S.NET_FRONT]:
		assert_ne(_slot_of(a, slot), -1, "%s is manned" % S.keys()[slot])


func test_a_defenseman_is_on_top_and_the_other_on_a_flank() -> void:
	var a: Dictionary = _assign(_clump())
	assert_true(_is_d(_slot_of(a, S.PP_POINT)), "a D quarterbacks the top")
	var flank_d: int = int(_is_d(_slot_of(a, S.PP_FLANK_L))) \
			+ int(_is_d(_slot_of(a, S.PP_FLANK_R)))
	assert_eq(flank_d, 1, "exactly one flank is the other D's")
	assert_false(_is_d(_slot_of(a, S.PP_BUMPER)), "the bumper is a forward")
	assert_false(_is_d(_slot_of(a, S.NET_FRONT)), "the net front is a forward")


func test_each_flank_man_is_on_his_off_wing() -> void:
	# Everyone shoots left but the left wing (2). The D on top is 4 (nearer the
	# post by the peer-id tie), so 5 is the flank D: a left shot, the
	# attackers' right (+x). The other flank wants a right shot: peer 2.
	var a: Dictionary = _assign(_clump(), [2])
	assert_eq(_slot_of(a, S.PP_FLANK_R), 5, "the left-shot D takes the right flank")
	assert_eq(_slot_of(a, S.PP_FLANK_L), 2, "the right-shot forward takes the left flank")


func test_the_off_wing_outranks_the_shorter_skate() -> void:
	# The right-shot winger stands on the RIGHT flank's post and a left shot on
	# the left's: each still goes to his off wing.
	var ours: Dictionary = _clump()
	ours[2] = _post(S.PP_FLANK_R)
	ours[5] = _post(S.PP_FLANK_L)
	var a: Dictionary = _assign(ours, [2])
	assert_eq(_slot_of(a, S.PP_FLANK_L), 2)
	assert_eq(_slot_of(a, S.PP_FLANK_R), 5)


func test_two_flank_men_of_one_hand_take_the_nearer_flanks() -> void:
	# All five shoot left: only one flank can be an off wing, so of the ways
	# that put a man on it the shortest skate wins. The D by the left post
	# stays there and the forward on the right post is the off-wing man.
	var ours: Dictionary = _clump()
	ours[5] = _post(S.PP_FLANK_L)
	ours[3] = _post(S.PP_FLANK_R)
	var a: Dictionary = _assign(ours)
	assert_eq(_slot_of(a, S.PP_FLANK_L), 5)
	assert_eq(_slot_of(a, S.PP_FLANK_R), 3)


func test_the_carriers_post_is_left_to_him() -> void:
	var ours: Dictionary = _clump()
	ours[2] = _post(S.PP_FLANK_L)
	var a: Dictionary = _assign(ours, [], 2)
	assert_eq(a[2], S.CARRIER)
	assert_eq(_slot_of(a, S.PP_FLANK_L), -1, "nobody is sent onto the carrier's post")
	for slot: int in [S.PP_POINT, S.PP_FLANK_R, S.PP_BUMPER, S.NET_FRONT]:
		assert_ne(_slot_of(a, slot), -1, "%s is manned" % S.keys()[slot])
	assert_true(_is_d(_slot_of(a, S.PP_FLANK_R)), "the one flank left is the spare D's")


func test_a_forward_carrying_on_top_puts_both_defensemen_on_the_flanks() -> void:
	var ours: Dictionary = _clump()
	ours[1] = _post(S.PP_POINT)
	var a: Dictionary = _assign(ours, [4], 1)
	assert_eq(_slot_of(a, S.PP_POINT), -1)
	assert_eq(_slot_of(a, S.PP_FLANK_L), 4, "the right-shot D on the left flank")
	assert_eq(_slot_of(a, S.PP_FLANK_R), 5, "the left-shot D on the right")


func test_a_carrier_between_two_posts_keeps_the_one_he_had() -> void:
	# Halfway from the left flank to the top, a touch nearer the top: last tick
	# the flank was the unmanned post, so it still is.
	var ours: Dictionary = _clump()
	var mid: Vector3 = _post(S.PP_FLANK_L).lerp(_post(S.PP_POINT), 0.52)
	ours[2] = mid
	var prev: Dictionary = {2: S.CARRIER, 4: S.PP_POINT, 5: S.PP_FLANK_R,
			1: S.PP_BUMPER, 3: S.NET_FRONT}
	var a: Dictionary = _assign(ours, [], 2, prev)
	assert_eq(_slot_of(a, S.PP_FLANK_L), -1)
	assert_ne(_slot_of(a, S.PP_POINT), -1)


func test_four_bodies_give_up_the_bumper() -> void:
	var ours: Dictionary = _clump()
	ours.erase(3)
	var a: Dictionary = _assign(ours)
	assert_eq(_slot_of(a, S.PP_BUMPER), -1)
	for slot: int in [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R, S.NET_FRONT]:
		assert_ne(_slot_of(a, slot), -1, "%s is manned" % S.keys()[slot])


func test_at_even_strength_the_offense_is_the_ordinary_one() -> void:
	var a: Dictionary = _assign(_clump(), [], -1, {}, false)
	assert_ne(_slot_of(a, S.POINT_STRONG), -1)
	assert_ne(_slot_of(a, S.POINT_WEAK), -1)
	assert_eq(_slot_of(a, S.PP_POINT), -1)


func test_a_man_up_outside_their_zone_is_the_ordinary_shape() -> void:
	var a: Dictionary = _assign(_clump(), [], -1, {}, true,
			AIPossessionState.State.TRANS_OFFENSE)
	for slot: int in [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R, S.PP_BUMPER]:
		assert_eq(_slot_of(a, slot), -1)


# ── A man down with the puck (AIRolePosts5.kill_possession_specs) ───────────────────────

func _assign_down(ours: Dictionary, carrier_pid: int, state: int,
		numbers_up: bool = false) -> Dictionary:
	var snap := WorldSnapshot.new()
	var team_map: Dictionary = {}
	for pid: int in ours:
		var s := SkaterNetworkState.new()
		s.position = ours[pid]
		snap.skater_states[pid] = s
		team_map[pid] = TEAM_ID
	var puck := PuckNetworkState.new()
	puck.carrier_peer_id = carrier_pid
	puck.position = ours[carrier_pid]
	snap.puck_state = puck
	return AIRoleSlots5.assign(snap, TEAM_ID, OUR_NET_Z, state, team_map, {}, 1.0,
			{}, {1: 0, 2: 1, 3: 2, 4: 3, 5: 4}, 0, {}, false, true, numbers_up)


func test_a_man_down_a_pair_holds_our_line_behind_our_puck() -> void:
	var a: Dictionary = _assign_down({1: Vector3(0, 0, 2), 2: Vector3(-4, 0, 4),
			4: Vector3(-3, 0, 8), 5: Vector3(3, 0, 8)}, 1,
			AIPossessionState.State.TRANS_OFFENSE)
	assert_eq(a[1], S.CARRIER)
	assert_true(_is_d(_slot_of(a, S.DBACK_L)) and _is_d(_slot_of(a, S.DBACK_R)),
			"both defensemen stay on our line")
	assert_eq(a[2], S.SUPPORT, "the other forward supports from behind the puck")


func test_a_man_down_a_forward_fills_for_a_defenseman_who_carries() -> void:
	var a: Dictionary = _assign_down({1: Vector3(0, 0, 6), 2: Vector3(-4, 0, 4),
			4: Vector3(-3, 0, 2), 5: Vector3(3, 0, 8)}, 4,
			AIPossessionState.State.TRANS_OFFENSE)
	assert_eq(a[4], S.CARRIER)
	assert_ne(_slot_of(a, S.DBACK_L), -1)
	assert_ne(_slot_of(a, S.DBACK_R), -1)


func test_a_man_down_with_a_break_one_forward_goes_with_the_carrier() -> void:
	var a: Dictionary = _assign_down({1: Vector3(0, 0, 2), 2: Vector3(-4, 0, 4),
			4: Vector3(-3, 0, 8), 5: Vector3(3, 0, 8)}, 1,
			AIPossessionState.State.TRANS_OFFENSE, true)
	assert_eq(a[2], S.LANE_L)
	assert_true(_is_d(_slot_of(a, S.DBACK_L)) and _is_d(_slot_of(a, S.DBACK_R)),
			"the defensemen still stay")


func test_a_man_down_breaking_out_nobody_stretches() -> void:
	var a: Dictionary = _assign_down({1: Vector3(0, 0, 20), 2: Vector3(-4, 0, 18),
			3: Vector3(4, 0, 16), 4: Vector3(-3, 0, 24)}, 4,
			AIPossessionState.State.BREAKOUT)
	assert_eq(_slot_of(a, S.BREAKOUT_STRETCH), -1)
