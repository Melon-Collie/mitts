extends GutTest

# Every system a team can pick for a phase works with every other phase's
# (AITeamTactics), read off a real 5v5 TeamBrain. Peers 1-5 are ours (C, LW, RW,
# LD, RD; team 0, defending +z), 11-15 theirs.

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const S := AIRoleSlots.Slot
const T := preload("res://Scripts/domain/ai/team_tactics.gd")
const TEAM_BY_PEER: Dictionary = {1: 0, 2: 0, 3: 0, 4: 0, 5: 0, 11: 1, 12: 1, 13: 1, 14: 1, 15: 1}
const SEATS: Dictionary = {1: 0, 2: 1, 3: 2, 4: 3, 5: 4, 11: 0, 12: 1, 13: 2, 14: 3, 15: 4}

var _at: Dictionary[int, Vector3] = {}
var _vel: Dictionary[int, Vector3] = {}


func before_each() -> void:
	_vel = {}
	_at = {
		1: Vector3(0, 0, 8), 2: Vector3(-7, 0, 6), 3: Vector3(7, 0, 6),
		4: Vector3(-4, 0, 14), 5: Vector3(4, 0, 14),
	}


func _tactics(nz: int, forecheck: int, d_zone: int, pp: int) -> AITeamTactics:
	var t := AITeamTactics.new()
	t.neutral_zone = nz
	t.forecheck = forecheck
	t.d_zone = d_zone
	t.power_play = pp
	return t


func _every_combination() -> Array[AITeamTactics]:
	var out: Array[AITeamTactics] = []
	for nz: int in T.NeutralZone.values():
		for fc: int in T.Forecheck.values():
			for dz: int in T.DZone.values():
				for pp: int in T.PowerPlay.values():
					out.append(_tactics(nz, fc, dz, pp))
	return out


# A brain playing `t` against theirs standing round `carrier_at`, peer 11 on it.
func _brain(t: AITeamTactics, carrier_at: Vector3, without: Array[int] = []) -> TeamBrain:
	_at[11] = carrier_at
	for i: int in 4:
		_at[12 + i] = carrier_at + Vector3(-6.0 + 4.0 * i, 0.0, -3.0)
	return _brain_as_placed(t, 11, without)


func _brain_as_placed(t: AITeamTactics, carrier: int, without: Array[int] = []) -> TeamBrain:
	var brain := TeamBrain.new(0, TEAM_BY_PEER.duplicate(), {}, 5, SEATS)
	brain.set_tactics(t)
	brain.force_retick()
	brain.tick(0.001, _snapshot(carrier, without))
	return brain


func _snapshot(carrier: int, without: Array[int] = []) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	for pid: int in _at:
		if without.has(pid):
			continue
		var s := SkaterNetworkState.new()
		s.position = _at[pid]
		s.velocity = _vel.get(pid, Vector3.ZERO)
		snap.skater_states[pid] = s
	snap.puck_state = PuckNetworkState.new()
	snap.puck_state.carrier_peer_id = carrier
	snap.puck_state.position = _at[carrier]
	snap.puck_state.velocity = _vel.get(carrier, Vector3.ZERO)
	return snap


func _holder(brain: TeamBrain, slot: int) -> int:
	var pid: Variant = brain.slot_assignments.find_key(slot)
	return pid if pid != null else -1


func _slots(brain: TeamBrain) -> Array:
	var out: Array = brain.slot_assignments.values()
	out.sort()
	return out


func _sorted(slots: Array) -> Array:
	slots.sort()
	return slots


# ── Any phase's system with any other's ──────────────────────────────────────

func test_every_combination_seats_everyone_wherever_the_puck_is() -> void:
	for t: AITeamTactics in _every_combination():
		for z: float in [-28.0, -20.0, -10.0, 0.0, 10.0, 20.0, 28.0]:
			var brain: TeamBrain = _brain(t, Vector3(6.0, 0.0, z))
			var label: String = "%s, puck at z %.0f" % [t.to_dict(), z]
			var held: Dictionary = {}
			for pid: int in [1, 2, 3, 4, 5]:
				held[brain.get_slot(pid)] = true
			assert_eq(held.size(), 5, "five jobs, five men: %s" % label)
			assert_false(held.has(S.NONE), "nobody without one: %s" % label)


func test_every_job_has_a_place_to_send_a_human() -> void:
	for t: AITeamTactics in _every_combination():
		for z: float in [-20.0, -6.0, 6.0, 20.0]:
			var brain: TeamBrain = _brain(t, Vector3(6.0, 0.0, z))
			for pid: int in brain.slot_assignments:
				assert_true(AIDefensiveDuty.post_of(brain.get_slot(pid), brain.state, OUR_NET_Z,
						brain.strong_x(), _at[11], 5, brain).is_finite(),
						"%s, puck at z %.0f" % [t.to_dict(), z])


# What a phase does is its own system's alone: the other three move nothing.
func test_a_phase_is_played_the_same_whatever_the_others_are() -> void:
	for z: float in [-10.0, 20.0]:
		var jobs_by_system: Dictionary = {}
		for t: AITeamTactics in _every_combination():
			var brain: TeamBrain = _brain(t, Vector3(6.0, 0.0, z))
			var system: int = t.neutral_zone
			if brain.state == AIPossessionState.State.FORECHECK:
				system = t.forecheck
			elif brain.state == AIPossessionState.State.DZONE:
				system = t.d_zone
			var key: Array = [brain.state, system]
			if not jobs_by_system.has(key):
				jobs_by_system[key] = brain.slot_assignments.duplicate()
			assert_eq(brain.slot_assignments, jobs_by_system[key], "%s" % [t.to_dict()])


func test_a_man_down_every_team_kills_the_same_way() -> void:
	for z: float in [-10.0, 20.0]:
		var usual: TeamBrain = _brain(AITeamTactics.standard, Vector3(6.0, 0.0, z), [3])
		for t: AITeamTactics in _every_combination():
			var brain: TeamBrain = _brain(t, Vector3(6.0, 0.0, z), [3])
			assert_eq(brain.slot_assignments, usual.slot_assignments, "%s" % [t.to_dict()])
			assert_eq(brain.coverage_shape(), AIZoneCoverage.Shape.WEDGE)


func test_the_view_carries_the_tactics() -> void:
	var t: AITeamTactics = _tactics(T.NeutralZone.ONE_THREE_ONE, 0, T.DZone.BOX_PLUS_ONE, 0)
	var brain: TeamBrain = _brain(t, Vector3(3.0, 0.0, -14.0))
	brain.build_view()
	assert_same(brain.get_view().tactics(), t)
	assert_eq(brain.get_view().nz_shape_stands(), brain.nz_shape_stands())
	assert_eq(brain.get_view().coverage_shape(), AIZoneCoverage.Shape.BOX)


# ── The neutral zone ─────────────────────────────────────────────────────────

func _set_neutral_zone(system: int) -> TeamBrain:
	_at.merge({1: Vector3(0, 0, -5), 2: Vector3(-8, 0, 3), 3: Vector3(8, 0, 3),
			4: Vector3(-4, 0, 8), 5: Vector3(4, 0, 8)}, true)
	return _brain(_tactics(system, 0, 0, 0), Vector3(3.0, 0.0, -14.0))


func test_the_one_two_two_keeps_a_pair_back_behind_two() -> void:
	var brain: TeamBrain = _set_neutral_zone(T.NeutralZone.ONE_TWO_TWO)
	assert_true(brain.nz_shape_stands())
	assert_eq(_slots(brain), _sorted(
			[S.BACK_STRONG, S.BACK_MID, S.NZ_F1, S.NZ_WALL_L, S.NZ_WALL_R]))
	assert_true(_holder(brain, S.BACK_STRONG) in [4, 5] and _holder(brain, S.BACK_MID) in [4, 5])


func test_the_one_three_one_puts_a_defenseman_in_the_middle_of_the_three() -> void:
	var brain: TeamBrain = _set_neutral_zone(T.NeutralZone.ONE_THREE_ONE)
	assert_true(brain.nz_shape_stands())
	assert_eq(_slots(brain), _sorted(
			[S.BACK_MID, S.NZ_MID, S.NZ_F1, S.NZ_WALL_L, S.NZ_WALL_R]))
	assert_true(_holder(brain, S.BACK_MID) in [4, 5] and _holder(brain, S.NZ_MID) in [4, 5])


func test_the_layer_drops_into_the_rush_defence_as_the_puck_comes() -> void:
	for system: int in [T.NeutralZone.ONE_TWO_TWO, T.NeutralZone.ONE_THREE_ONE]:
		_vel = {11: Vector3(0.0, 0.0, 8.0)}
		var brain: TeamBrain = _brain(_tactics(system, 0, 0, 0), Vector3(3.0, 0.0, 1.0))
		assert_eq(brain.state, AIPossessionState.State.TRANS_DEFENSE)
		assert_false(brain.nz_shape_stands())
		assert_ne(_holder(brain, S.BACK_WEAK), -1, "three back against a rush")


func test_a_layer_caught_up_the_ice_is_no_layer() -> void:
	_at.merge({1: Vector3(0, 0, -20), 2: Vector3(-8, 0, -20), 3: Vector3(8, 0, -20)}, true)
	assert_false(_brain(_tactics(T.NeutralZone.ONE_THREE_ONE, 0, 0, 0),
			Vector3(3.0, 0.0, -12.0)).nz_shape_stands())


# ── The forecheck ────────────────────────────────────────────────────────────

func test_the_two_one_two_sends_two_with_one_high_behind_them() -> void:
	_at.merge({1: Vector3(8, 0, -23.5), 2: Vector3(-5, 0, -20), 3: Vector3(1, 0, -14),
			4: Vector3(-5, 0, -8), 5: Vector3(6, 0, -8)}, true)
	for pid: int in [12, 13, 14, 15]:
		_at[pid] = Vector3(2.0 * (pid - 13), 0.0, -21.0)
	_at[11] = Vector3(9.0, 0.0, -25.0)
	var brain: TeamBrain = _brain_as_placed(_tactics(0, T.Forecheck.TWO_ONE_TWO, 0, 0), 11)
	assert_eq(brain.state, AIPossessionState.State.FORECHECK)
	assert_eq(_slots(brain), _sorted(
			[S.F1_PRESSURE, S.F2_DEEP, S.F3_SLOT, S.DP_STRONG, S.DP_WEAK]))
	assert_eq(_holder(brain, S.F1_PRESSURE), 1)
	assert_eq(_holder(brain, S.F2_DEEP), 2)
	assert_eq(_holder(brain, S.F3_SLOT), 3)


# ── Our zone ─────────────────────────────────────────────────────────────────

# Theirs set in our zone: the carrier in the strong corner (or at `carrier_at`),
# one at the net, one in the slot, two points.
func _set_in_our_zone(system: int, carrier_at: Vector3) -> TeamBrain:
	_at = {
		1: Vector3(3, 0, 21), 2: Vector3(-4, 0, 17), 3: Vector3(5, 0, 17),
		4: Vector3(-2, 0, 24), 5: Vector3(4, 0, 24),
		11: carrier_at, 12: Vector3(-1, 0, 24), 13: Vector3(0, 0, 19),
		14: Vector3(-7, 0, 10), 15: Vector3(7, 0, 10),
	}
	return _brain_as_placed(_tactics(0, 0, system, 0), 11)


func test_man_to_man_everybody_has_one_with_the_puck_low() -> void:
	for at: Vector3 in [Vector3(10.0, 0.0, 24.0), Vector3(1.0, 0.0, 28.0)]:
		var brain: TeamBrain = _set_in_our_zone(T.DZone.MAN_TO_MAN, at)
		assert_eq(brain.threat_assignments.size(), 4, "all but the man on the puck: %s" % at)
		assert_ne(brain.pressure_slot_override(), S.NONE, "who has the carrier")
		for pid: int in [1, 2, 3, 4, 5]:
			assert_false(brain.has_the_net(pid), "nobody stands in front instead")


func test_the_hybrid_keeps_a_man_at_the_net_with_the_puck_low() -> void:
	var brain: TeamBrain = _set_in_our_zone(T.DZone.HYBRID, Vector3(10.0, 0.0, 24.0))
	assert_lt(brain.threat_assignments.size(), 4, "the wingers' ice is theirs, not a man")


func _box(carrier_at: Vector3) -> TeamBrain:
	return _set_in_our_zone(T.DZone.BOX_PLUS_ONE, carrier_at)


func _on_puck(brain: TeamBrain) -> int:
	return AIZoneCoverage.pressure_slot(brain, brain.strong_x(), OUR_NET_Z, _at[11])


func _post(brain: TeamBrain, slot: int) -> Vector3:
	return AIZoneBox.post(slot, _on_puck(brain), brain.strong_x(), OUR_NET_Z, _at[11])


func test_the_box_sends_its_nearest_corner_and_the_centre_fills_it() -> void:
	for place: Array in [[Vector3(11.0, 0.0, 24.0), S.ZONE_D_STRONG, 5],
			[Vector3(2.0, 0.0, 28.0), S.ZONE_D_STRONG, 5],
			[Vector3(12.0, 0.0, 17.0), S.ZONE_W_STRONG, 3],
			[Vector3(7.0, 0.0, 10.0), S.ZONE_W_STRONG, 3]]:
		var brain: TeamBrain = _box(Vector3(11.0, 0.0, 24.0))
		_at[11] = place[0]
		brain.force_retick()
		brain.tick(0.2, _snapshot(11))
		assert_eq(_on_puck(brain), place[1], "on a puck at %s" % place[0])
		assert_eq(_holder(brain, place[1]), place[2])
		assert_eq(_holder(brain, S.ZONE_C), 1)
		assert_eq(_post(brain, S.ZONE_C), AIZoneCoverage.anchor_of(place[1], brain.strong_x(),
				OUR_NET_Z, _at[11], AIZoneCoverage.Shape.BOX), "the centre has the corner he left")


func test_the_box_mirrors_when_the_puck_is_reversed() -> void:
	var brain: TeamBrain = _box(Vector3(11.0, 0.0, 24.0))
	_at.merge({1: Vector3(2, 0, 24), 5: Vector3(9, 0, 24), 11: Vector3(-11, 0, 24)}, true)
	brain.force_retick()
	brain.tick(0.2, _snapshot(11))
	assert_eq(_on_puck(brain), S.ZONE_D_STRONG)
	assert_eq(_holder(brain, S.ZONE_D_STRONG), 4, "the other defenseman goes")
	assert_eq(_holder(brain, S.ZONE_D_WEAK), 5, "and the first has the net front")
	assert_lt(_post(brain, S.ZONE_C).x, 0.0, "the centre slides across")


func test_the_centre_takes_the_puck_when_he_is_the_sooner_there() -> void:
	_box(Vector3(11.0, 0.0, 24.0))
	_at[1] = Vector3(8, 0, 20)
	_at[5] = Vector3(1, 0, 24)
	var brain: TeamBrain = _brain_as_placed(_tactics(0, 0, T.DZone.BOX_PLUS_ONE, 0), 11)
	assert_eq(_on_puck(brain), S.ZONE_C)
	assert_almost_eq(_post(brain, S.ZONE_D_STRONG).x, AIZoneCoverage.BOX_BASE_U_M, 0.01,
			"and the corner stays home")


func test_the_defenseman_has_the_carrier_until_the_winger_does() -> void:
	_box(Vector3(12.0, 0.0, 18.0))
	_at[5] = Vector3(11, 0, 19)
	_at[3] = Vector3(4, 0, 14)
	var system: AITeamTactics = _tactics(0, 0, T.DZone.BOX_PLUS_ONE, 0)
	var brain: TeamBrain = _brain_as_placed(system, 11)
	assert_eq(_on_puck(brain), _holder_slot(brain, 5), "above the hash marks, still his")
	_at[3] = Vector3(11.5, 0, 18.7)
	brain.force_retick()
	brain.tick(0.2, _snapshot(11))
	assert_eq(_on_puck(brain), _holder_slot(brain, 3), "the winger is on him")


func _holder_slot(brain: TeamBrain, pid: int) -> int:
	return brain.slot_assignments[pid]


func test_a_man_in_a_vacated_corner_is_the_centres() -> void:
	_box(Vector3(11.0, 0.0, 24.0))
	_at.merge({5: Vector3(9, 0, 24), 1: Vector3(2.5, 0, 23), 12: Vector3(3, 0, 22.5)}, true)
	var brain: TeamBrain = _brain_as_placed(_tactics(0, 0, T.DZone.BOX_PLUS_ONE, 0), 11)
	assert_eq(brain.threat_assignments.get(1, -1), 12)


func test_a_corner_of_the_box_has_every_puck_and_the_centre_none() -> void:
	for x: float in range(-12, 13, 2):
		for depth: float in range(-3, 19):
			var p := Vector3(x, 0.0, OUR_NET_Z - depth)
			assert_true(AIZoneCoverage.pressure_owner(1.0, OUR_NET_Z, p, AIZoneCoverage.Shape.BOX)
					in [S.ZONE_D_STRONG, S.ZONE_D_WEAK, S.ZONE_W_STRONG, S.ZONE_W_WEAK], "%s" % p)


# ── The power play ───────────────────────────────────────────────────────────

func _up_post(slot: int, system: int) -> Vector3:
	return AIPowerPlayShape.post(slot, OUR_NET_Z, system)


func test_the_umbrella_is_three_high_and_two_low() -> void:
	var up: int = T.PowerPlay.UMBRELLA
	var their_line_z: float = -GameRules.BLUE_LINE_Z
	for slot: int in [S.PP_FLANK_L, S.PP_FLANK_R]:
		assert_gt(_up_post(slot, up).z, _up_post(slot, T.PowerPlay.ONE_THREE_ONE).z,
				"the flanks are higher than the 1-3-1's")
	for slot: int in [S.PP_POINT, S.PP_FLANK_L, S.PP_FLANK_R, S.PP_BUMPER, S.NET_FRONT]:
		assert_between(_up_post(slot, up).z, -GameRules.GOAL_LINE_Z, their_line_z)
	assert_lt(_up_post(S.PP_BUMPER, up).z, _up_post(S.PP_BUMPER, T.PowerPlay.ONE_THREE_ONE).z,
			"the fifth man is down at the net")


func test_a_man_up_the_team_sets_its_own_shape() -> void:
	_at = {
		1: Vector3(0, 0, -20), 2: Vector3(-8, 0, -14), 3: Vector3(8, 0, -14),
		4: Vector3(0, 0, -9), 5: Vector3(3, 0, -24),
		11: Vector3(-1, 0, -24), 12: Vector3(1, 0, -24), 13: Vector3(0, 0, -21),
		14: Vector3(2, 0, -14), 15: Vector3.ZERO,
	}
	for pp: int in T.PowerPlay.values():
		var brain: TeamBrain = _brain_as_placed(_tactics(0, 0, 0, pp), 3, [15])
		assert_true(brain.man_up())
		assert_eq(_slots(brain).filter(func(s: int) -> bool: return s != S.CARRIER).size(), 4)
		assert_ne(_holder(brain, S.PP_POINT), -1)


# ── The clubs' file ──────────────────────────────────────────────────────────

func test_the_file_names_every_club_and_only_systems_that_exist() -> void:
	var data: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string(TeamTacticsRegistry.RES_JSON_PATH))
	assert_true(TeamTacticsRegistry.accepts(data))
	var clubs: Array = TeamColorRegistry.get_all_slots().map(
			func(slot: int) -> String: return TeamColorRegistry.get_preset_name(slot))
	assert_eq(_sorted((data["teams"] as Dictionary).keys()), _sorted(clubs))
	for club: String in data["teams"]:
		assert_eq(AITeamTactics.from_dict(data["teams"][club]).to_dict(), data["teams"][club], club)


func test_no_two_clubs_play_the_same_four_systems() -> void:
	var seen: Dictionary = {}
	for slot: int in TeamColorRegistry.get_all_slots():
		seen[TeamTacticsRegistry.for_club(slot).to_dict()] = true
	assert_eq(seen.size(), TeamColorRegistry.get_all_slots().size())


func test_every_system_has_a_name_that_reads_back() -> void:
	for t: AITeamTactics in _every_combination():
		assert_eq(AITeamTactics.from_dict(t.to_dict()).to_dict(), t.to_dict())
	assert_eq(AITeamTactics.NAMES["neutral_zone"].size(), T.NeutralZone.size())
	assert_eq(AITeamTactics.NAMES["forecheck"].size(), T.Forecheck.size())
	assert_eq(AITeamTactics.NAMES["defensive_zone"].size(), T.DZone.size())
	assert_eq(AITeamTactics.NAMES["power_play"].size(), T.PowerPlay.size())


func test_a_phase_left_out_or_misspelt_is_played_the_default_way() -> void:
	assert_eq(AITeamTactics.from_dict({"neutral_zone": "left wing lock"}).to_dict(),
			AITeamTactics.standard.to_dict())
