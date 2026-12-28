class_name AIRolePosts5

# The posts each 5v5 state sets, in election order: what AIRoleSlots5 races
# the bodies to. A state a team has a choice of systems for (AITeamTactics)
# picks its posts here.

# ── Election-target geometry (metres, world coords) ─────────────────────────
# These are the RACE TARGETS the assignment queries use — "who is best placed
# to take this job" — not the behavior anchors (role behaviors own their own
# positioning). Rough centers of each job's ice, from the researched shapes
# (plan §2 / appendix).
const _POINT_INSET_M: float = 1.0        # points: just inside the blue line
const _POINT_WEAK_X_M: float = 3.0       # weak point shades central
const _NET_FRONT_OFF_M: float = 2.5      # crease-edge screen depth
const _HIGH_SLOT_DEPTH_M: float = 9.5    # F3's between-the-dots float
const _F3_WALL_INSET_M: float = 4.0      # strong-side wall lane
const _F3_WALL_DEPTH_M: float = 12.0     # half-wall height in their zone
const _F2_NET_DEPTH_M: float = 6.0       # F2's read in front of their net
const _DP_STAND_BACK_M: float = 0.5      # D pair: NZ side of the line
const _DP_WEAK_X_M: float = 5.0          # weak-side point, inside the dots
const _ZONE_NET_FRONT_M: float = 2.0     # D-zone net-front box depth
const _ZONE_SLOT_DEPTH_M: float = 5.5    # ZONE_C's mid-slot post
const _ZONE_WALL_X_M: float = 8.5        # strong winger's wall lane
const _ZONE_WALL_DEPTH_M: float = 9.5
const _ZONE_WEAK_X_M: float = 4.0        # weak winger's high-slot sag
const _ZONE_WEAK_DEPTH_M: float = 10.0
const _BREAKOUT_SWING_DEPTH_M: float = 6.0   # C's low-swing race point
const _STRETCH_WALL_INSET_M: float = 4.0     # weak winger's mid-NZ post
const _DBACK_X_M: float = 5.0            # NZ back pair, inside the dots
const _FLANK_SPREAD_M: float = 6.0       # NEUTRAL flank race offsets
const _FLANK_TRAIL_M: float = 4.0


# Our puck a man down. Breaking out, the ordinary outlets less the stretch man;
# up the ice a pair holds our line (the neutral shape's, a forward filling for a
# D who carries) and the rest support from behind the puck. With a break
# (`numbers_up`) one forward goes with the carrier.
static func kill_possession_specs(state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, carrier_lane: int, numbers_up: bool) -> Array[AIRoleSlots5.SlotSpec]:
	var own_dir: float = signf(own_goal_z)
	if state == AIPossessionState.State.BREAKOUT:
		var out: Array[AIRoleSlots5.SlotSpec] = _breakout_post_specs(own_goal_z, own_dir, strong_x,
				GameRules.RINK_HALF_WIDTH, own_dir * GameRules.BLUE_LINE_Z, puck_pos)
		for i: int in out.size():
			if out[i].slot == AIRoleSlots.Slot.BREAKOUT_STRETCH:
				out.remove_at(i)
				break
		return out
	var our_blue_z: float = own_dir * GameRules.BLUE_LINE_Z
	var specs: Array[AIRoleSlots5.SlotSpec] = [
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DBACK_L, AIRoleSlots5.Group.D,
				Vector3(-_DBACK_X_M, 0.0, our_blue_z), side_home_d(-1.0, own_goal_z)),
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DBACK_R, AIRoleSlots5.Group.D,
				Vector3(_DBACK_X_M, 0.0, our_blue_z), side_home_d(1.0, own_goal_z)),
	]
	if not numbers_up:
		return specs
	if state == AIPossessionState.State.OZONE:
		specs.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NET_FRONT, AIRoleSlots5.Group.F,
				Vector3(0.0, 0.0, -own_dir * (GameRules.GOAL_LINE_Z - _NET_FRONT_OFF_M))))
	else:
		specs.append(AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.LANE_L, AIRoleSlots5.Group.F,
				Vector3(AIRoleRushLane.lane_x(AIRoleRushLane.filled_lane(carrier_lane, -1.0)),
						0.0, puck_pos.z)))
	return specs


# ── Per-state slot specs (priority-ordered) ──────────────────────────────────

static func specs_for_state(state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, carrier_lane: int,
		tactics: AITeamTactics = AITeamTactics.standard,
		nz_shape_stands: bool = false) -> Array[AIRoleSlots5.SlotSpec]:
	var own_dir: float = signf(own_goal_z)
	var our_net := Vector3(0.0, 0.0, own_goal_z)
	var half_w: float = GameRules.RINK_HALF_WIDTH
	# Depth helpers: their zone grows along -own_dir, ours along +own_dir.
	var opp_goal_z: float = -own_dir * GameRules.GOAL_LINE_Z
	var opp_blue_z: float = -own_dir * GameRules.BLUE_LINE_Z
	var our_blue_z: float = own_dir * GameRules.BLUE_LINE_Z

	match state:
		AIPossessionState.State.OZONE:
			var point_strong := AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.POINT_STRONG, AIRoleSlots5.Group.D,
					Vector3(strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
							opp_blue_z - own_dir * _POINT_INSET_M),
					side_home_d(strong_x, own_goal_z))
			point_strong.lateral_race = true
			var point_weak := AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.POINT_WEAK, AIRoleSlots5.Group.D,
					Vector3(-strong_x * _POINT_WEAK_X_M, 0.0,
							opp_blue_z - own_dir * _POINT_INSET_M),
					side_home_d(-strong_x, own_goal_z))
			point_weak.lateral_race = true
			return [
				point_strong,
				point_weak,
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NET_FRONT, AIRoleSlots5.Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _NET_FRONT_OFF_M)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.HIGH_SLOT, AIRoleSlots5.Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _HIGH_SLOT_DEPTH_M),
						0),  # the C's rest job — F3 duty splits off the pivot
			]

		AIPossessionState.State.FORECHECK:
			# The line pair races the lateral trip, like the points: a strong D
			# pinching down his wall is still the strong-side D.
			var dp_strong := AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DP_STRONG, AIRoleSlots5.Group.D,
					Vector3(strong_x * GameRules.END_ZONE_FACEOFF_DOT_X, 0.0,
							opp_blue_z + own_dir * _DP_STAND_BACK_M),
					side_home_d(strong_x, own_goal_z))
			dp_strong.lateral_race = true
			var dp_weak := AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DP_WEAK, AIRoleSlots5.Group.D,
					Vector3(-strong_x * _DP_WEAK_X_M, 0.0,
							opp_blue_z + own_dir * _DP_STAND_BACK_M),
					side_home_d(-strong_x, own_goal_z))
			dp_weak.lateral_race = true
			var f1 := AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.F1_PRESSURE, AIRoleSlots5.Group.F, puck_pos)
			if tactics.forecheck == AITeamTactics.Forecheck.TWO_ONE_TWO:
				return [
					f1,
					dp_strong,
					dp_weak,
					# The high man first: two down low with nobody behind them is
					# the forecheck's one way to be beaten clean.
					AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.F3_SLOT, AIRoleSlots5.Group.F,
							Vector3(0.0, 0.0, opp_goal_z + own_dir
									* AIRoleForecheck.F3_SLOT_DEPTH_OFF_GOAL_M), 0),
					AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.F2_DEEP, AIRoleSlots5.Group.F,
							Vector3(-strong_x * AIRoleForecheck.F2_DEEP_X_M, 0.0, opp_goal_z
									+ own_dir * AIRoleForecheck.F2_DEEP_DEPTH_OFF_GOAL_M)),
				]
			return [
				f1,
				dp_strong,
				dp_weak,
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.F2_NET, AIRoleSlots5.Group.F,
						Vector3(0.0, 0.0, opp_goal_z + own_dir * _F2_NET_DEPTH_M), 0),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.F3_WALL, AIRoleSlots5.Group.F,
						Vector3(strong_x * (half_w - _F3_WALL_INSET_M), 0.0,
								opp_goal_z + own_dir * _F3_WALL_DEPTH_M),
						side_home_f(strong_x, own_goal_z)),
			]

		AIPossessionState.State.DZONE:
			if tactics.d_zone == AITeamTactics.DZone.BOX_PLUS_ONE:
				return _box_specs(own_goal_z, strong_x, puck_pos)
			return [
				# Puck-side D takes the battle (race to the puck, D-scoped);
				# far D fronts the net.
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots5.Group.D, puck_pos,
						side_home_d(strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.ZONE_D_WEAK, AIRoleSlots5.Group.D,
						Vector3(-strong_x * 1.0, 0.0,
								own_goal_z - own_dir * _ZONE_NET_FRONT_M),
						side_home_d(-strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.ZONE_C, AIRoleSlots5.Group.F,
						Vector3(strong_x * 1.5, 0.0,
								own_goal_z - own_dir * _ZONE_SLOT_DEPTH_M),
						0),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.ZONE_W_STRONG, AIRoleSlots5.Group.F,
						Vector3(strong_x * _ZONE_WALL_X_M, 0.0,
								own_goal_z - own_dir * _ZONE_WALL_DEPTH_M),
						side_home_f(strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.ZONE_W_WEAK, AIRoleSlots5.Group.F,
						Vector3(-strong_x * _ZONE_WEAK_X_M, 0.0,
								own_goal_z - own_dir * _ZONE_WEAK_DEPTH_M),
						side_home_f(-strong_x, own_goal_z)),
			]

		AIPossessionState.State.BREAKOUT:
			return _breakout_post_specs(own_goal_z, own_dir, strong_x,
					half_w, our_blue_z, puck_pos)

		AIPossessionState.State.TRANS_DEFENSE:
			if nz_shape_stands:
				return AINeutralZoneShape.specs(tactics, own_goal_z, strong_x, puck_pos)
			# The 1-1-3, filled from the back: our line's three posts elect first,
			# each with its deadline (_apply_back_line_deadlines), so a body that
			# can get there in time holds it whatever his position, and the
			# forwards left over are the two "1"s up the ice: the high man the
			# soonest of them to the puck, so a man short the middle is the post
			# that goes unfilled.
			return [
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots5.Group.D,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								strong_x * AIRoleSlots.BACK_LANE_X_M),
						side_home_d(strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BACK_MID, AIRoleSlots5.Group.D,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								-strong_x * AIRoleNeutralZone.BACK_MID_SHADE_M),
						side_home_d(-strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BACK_WEAK, AIRoleSlots5.Group.F,
						AIRoleSlots.back_post(own_goal_z, puck_pos,
								-strong_x * AIRoleSlots.BACK_LANE_X_M),
						side_home_f(-strong_x, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NZ_F1, AIRoleSlots5.Group.F, puck_pos),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.NZ_MID, AIRoleSlots5.Group.F,
						Vector3(AIRoleNeutralZone.mid_x(puck_pos.x), 0.0, 0.0), 0),
			]

		AIPossessionState.State.TRANS_OFFENSE:
			return [
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DVALVE, AIRoleSlots5.Group.D, our_net),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.LANE_L, AIRoleSlots5.Group.F,
						Vector3(AIRoleRushLane.lane_x(
								AIRoleRushLane.filled_lane(carrier_lane, -1.0)), 0.0, puck_pos.z),
						side_home_f(-1.0, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.LANE_R, AIRoleSlots5.Group.F,
						Vector3(AIRoleRushLane.lane_x(
								AIRoleRushLane.filled_lane(carrier_lane, 1.0)), 0.0, puck_pos.z),
						side_home_f(1.0, own_goal_z)),
				# The trailer cross-fills by construction: it's the leftover
				# F when a D carries, the activating D when a forward does.
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.TRAILER, AIRoleSlots5.Group.ANY,
						Vector3(0.0, 0.0, puck_pos.z + own_dir * 6.0)),
			]

		AIPossessionState.State.NEUTRAL:
			return [
				# A loose puck is everyone's puck — the retrieval race is
				# global (ANY), so a D nearest a faceoff scrum still takes it.
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.CHASE, AIRoleSlots5.Group.ANY, puck_pos),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DBACK_L, AIRoleSlots5.Group.D,
						Vector3(-_DBACK_X_M, 0.0, our_blue_z), side_home_d(-1.0, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.DBACK_R, AIRoleSlots5.Group.D,
						Vector3(_DBACK_X_M, 0.0, our_blue_z), side_home_d(1.0, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.FLANK_L, AIRoleSlots5.Group.F,
						Vector3(puck_pos.x - _FLANK_SPREAD_M, 0.0,
								puck_pos.z + own_dir * _FLANK_TRAIL_M),
						side_home_f(-1.0, own_goal_z)),
				AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.FLANK_R, AIRoleSlots5.Group.F,
						Vector3(puck_pos.x + _FLANK_SPREAD_M, 0.0,
								puck_pos.z + own_dir * _FLANK_TRAIL_M),
						side_home_f(1.0, own_goal_z)),
			]

	var empty: Array[AIRoleSlots5.SlotSpec] = []
	return empty


# Where `slot` is raced to in `state` (the election's own target), INF for a slot
# the state does not elect.
static func post_of(slot: int, state: int, own_goal_z: float, strong_x: float,
		puck_pos: Vector3, tactics: AITeamTactics = AITeamTactics.standard,
		nz_shape_stands: bool = false) -> Vector3:
	for spec: AIRoleSlots5.SlotSpec in specs_for_state(state, own_goal_z, strong_x, puck_pos, 0,
			tactics, nz_shape_stands):
		if spec.slot == slot:
			return spec.target
	return Vector3.INF


# The box and one: the D pair the base, the centre the one on the puck, the
# wingers the top.
static func _box_specs(own_goal_z: float, strong_x: float, puck_pos: Vector3) -> Array[AIRoleSlots5.SlotSpec]:
	var out: Array[AIRoleSlots5.SlotSpec] = []
	for corner: Array in [
			[AIRoleSlots.Slot.ZONE_D_STRONG, AIRoleSlots5.Group.D, side_home_d(strong_x, own_goal_z)],
			[AIRoleSlots.Slot.ZONE_D_WEAK, AIRoleSlots5.Group.D, side_home_d(-strong_x, own_goal_z)],
			[AIRoleSlots.Slot.ZONE_C, AIRoleSlots5.Group.F, 0],
			[AIRoleSlots.Slot.ZONE_W_STRONG, AIRoleSlots5.Group.F, side_home_f(strong_x, own_goal_z)],
			[AIRoleSlots.Slot.ZONE_W_WEAK, AIRoleSlots5.Group.F, side_home_f(-strong_x, own_goal_z)]]:
		out.append(AIRoleSlots5.SlotSpec.make(corner[0], corner[1], AIZoneCoverage.anchor_of(corner[0],
				strong_x, own_goal_z, puck_pos, AIZoneCoverage.Shape.BOX), corner[2]))
	return out


# The four breakout post specs: the outlets a carrier breaking out reads for.
static func _breakout_post_specs(own_goal_z: float, own_dir: float,
		strong_x: float, half_w: float, our_blue_z: float,
		puck_pos: Vector3) -> Array[AIRoleSlots5.SlotSpec]:
	return [
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_D2, AIRoleSlots5.Group.D,
				AIRoleBreakout.weak_search_center(puck_pos, -strong_x)),
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_STRONG, AIRoleSlots5.Group.F,
				Vector3(strong_x * (half_w - 2.0), 0.0, our_blue_z),
				side_home_f(strong_x, own_goal_z)),
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_C, AIRoleSlots5.Group.F,
				Vector3(0.0, 0.0, own_goal_z - own_dir * _BREAKOUT_SWING_DEPTH_M),
				0),
		AIRoleSlots5.SlotSpec.make(AIRoleSlots.Slot.BREAKOUT_STRETCH, AIRoleSlots5.Group.F,
				Vector3(-strong_x * (half_w - _STRETCH_WALL_INSET_M), 0.0, 0.0),
				side_home_f(-strong_x, own_goal_z)),
	]


# Home identity for a side-signed D slot: the lobby D (LD 3 / RD 4) whose home
# side (PlayerRules.home_side_x) is the slot's world-X side.
static func side_home_d(side_x: float, own_goal_z: float) -> int:
	return 3 if side_x * PlayerRules.home_side_x(3, own_goal_z) > 0.0 else 4


# Same for the side-signed F wall slots: LW (1) / RW (2).
static func side_home_f(side_x: float, own_goal_z: float) -> int:
	return 1 if side_x * PlayerRules.home_side_x(1, own_goal_z) > 0.0 else 2
