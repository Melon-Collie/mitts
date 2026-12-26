class_name AIZoneCoverage

# D-zone coverage geometry: the 5v5 DZONE roles' areas and anchors
# (AIRoleZoneDefense, and TeamBrain's zone eligibility), the defensive home
# posts station retreats floor at, and the house gate (HOUSE_TOP_DEPTH_M) the
# transition reads race to. Design: docs/5v5-ai-plan.md §3/§5; the numbers are
# the researched NHL hybrid ("man-on-man below the dots, zone above") mapped
# onto this rink.
#
# Model: five puck-relative RESPONSIBILITY AREAS (strong/weak D low, C in
# the slot, strong/weak W high), each with a breathing rest anchor — the
# structure collapses toward the house as the puck goes below the goal line
# and extends toward the points as it goes high. A defender may only be handed
# a man standing in his area, and releases him at the area boundary — the
# neighbour whose ice he enters inherits him. Exactly one role owns pressure on
# the puck at any time (pressure_owner).
#
# All coordinates are world-space; "depth" is metres from the defended goal
# line INTO the zone (negative = behind the goal line). The strong side is
# the brain's hysteretic strong_x sign; lateral positions use u = s·x so
# the geometry mirrors automatically.

# ── The house (researched scoring-chance polygon: posts → dots → circle tops)
const HOUSE_TOP_DEPTH_M: float = 10.7      # tops of the circles

# ── Area boundaries (depths off the goal line, lateral half-widths) ─────────
const LOW_ZONE_DEPTH_M: float = 8.0        # below this = the low battle ice
const NET_FRONT_HALF_WIDTH_M: float = 2.6  # net-front box lateral half-width
const NET_FRONT_DEPTH_M: float = 4.5       # net-front box depth
const SLOT_HALF_WIDTH_M: float = 4.3       # the slot corridor (circle gap)
const SLOT_TOP_DEPTH_M: float = 9.5        # ZONE_C's ceiling
# Boundary hysteresis for the soft-lock: an incumbent man is held this far
# past his area's edge before release, so a man skating the seam doesn't
# flicker between two defenders every tick.
const AREA_RELEASE_MARGIN_M: float = 1.0

# ── Breathing anchors ────────────────────────────────────────────────────────
# Rest posts per role at the neutral pose (puck mid-depth), and the collapse/
# extend poses the anchors interpolate toward as the puck depth moves.
const D_STRONG_REST_U_M: float = 2.0       # low-slot strong edge
const D_STRONG_REST_DEPTH_M: float = 3.0
const D_WEAK_REST_U_M: float = -0.8        # net-front, weak shade
const D_WEAK_REST_DEPTH_M: float = 2.0
const C_REST_U_M: float = 1.5              # mid-slot, strong shade
const C_REST_DEPTH_LOW_M: float = 4.5      # collapsed (puck below goal line)
const C_REST_DEPTH_HIGH_M: float = 6.5     # extended (puck at the point)
const W_STRONG_WALL_U_M: float = 8.5       # wall lane (neutral)
const W_STRONG_WALL_DEPTH_M: float = 9.5
const W_STRONG_SINK_U_M: float = 6.7       # collapsed: top of the strong circle
const W_STRONG_SINK_DEPTH_M: float = 10.7
const W_WEAK_SAG_U_M: float = -3.0         # collapsed: high-slot sag
const W_WEAK_SAG_DEPTH_M: float = 8.5
const W_WEAK_POINT_U_M: float = -4.5       # extended: loose on the weak point
const W_WEAK_POINT_DEPTH_M: float = 11.0
# Puck depths that bracket the collapse ↔ extend interpolation: fully
# collapsed when the puck is below the goal line, fully extended at the
# circle tops (the point threat).
const BREATHE_LOW_DEPTH_M: float = 0.0
const BREATHE_HIGH_DEPTH_M: float = HOUSE_TOP_DEPTH_M
# When the puck is at the point, the strong winger steps INTO the shot lane —
# this far up the puck→net line from the puck (block the lane, don't chase
# the body: the researched winger technique).
const SHOT_LANE_STEP_M: float = 3.0
const POINT_THREAT_DEPTH_M: float = 10.7   # puck deeper than this = "at the point"

# ── A man down: the wedge and one (docs/penalties-plan.md) ──────────────────
# Outnumbered, the coverage stops tiling the zone and protects the house. Three
# men hold a triangle in it, two at the base either side of the crease and one
# at its tip in the high slot, and each plays the puck and picks a man up only
# on his own third of the house. The fourth is the one: the whole perimeter is
# his to pressure, corner to point, and nobody else leaves the house for it.
# With three men there is no one, and the perimeter is given up. The roles are
# the 5v5 coverage's (ZONE_D_STRONG / ZONE_D_WEAK the base, ZONE_C the tip,
# ZONE_W_STRONG the one), so the election, the matching and the behaviour are
# unchanged: only the areas, the anchors and who owns the puck differ.
const WEDGE_BASE_U_M: float = D_STRONG_REST_U_M       # the base, either side
const WEDGE_BASE_DEPTH_M: float = D_STRONG_REST_DEPTH_M
const WEDGE_TIP_U_M: float = C_REST_U_M               # the tip shades to the puck
const WEDGE_TIP_DEPTH_LOW_M: float = C_REST_DEPTH_HIGH_M  # puck below the goal line
const WEDGE_TIP_DEPTH_HIGH_M: float = SLOT_TOP_DEPTH_M - 1.0  # puck at the point

# ── Defensive home posts (plan §5) ───────────────────────────────────────────
const D_HOME_U_M: float = 5.0              # a D's home post: dot lane at his blue line
const F_HOME_DEPTH_INTO_NZ_M: float = 4.0  # a forward's home post: high F3 ice


# Depth of `pos` off the defended goal line, into the zone (negative =
# behind the goal line). own_goal_z is the defended net's z (±GOAL_LINE_Z).
static func depth_of(own_goal_z: float, pos: Vector3) -> float:
	return GameRules.GOAL_LINE_Z - signf(own_goal_z) * pos.z


# Which zone role owns PRESSURE on a puck at `puck_pos` — exactly one owner
# per position, so the area split never double-commits (or zero-commits)
# on the carrier. Priority: the low battle beats the net-front box beats
# the slot beats the high halves. `man_down`: the wedge's split instead.
static func pressure_owner(strong_x: float, own_goal_z: float,
		puck_pos: Vector3, man_down: bool = false) -> int:
	var d: float = depth_of(own_goal_z, puck_pos)
	var u: float = strong_x * puck_pos.x
	if man_down:
		return _wedge_owner(d, u, puck_pos.x)
	# The box starts AT the goal line: behind the net is the battle D's ice.
	if d >= 0.0 and d < NET_FRONT_DEPTH_M \
			and absf(puck_pos.x) <= NET_FRONT_HALF_WIDTH_M:
		return AIRoleSlots.Slot.ZONE_D_WEAK
	if d < LOW_ZONE_DEPTH_M:
		# The low perimeter — corners, boards, behind the net — is the
		# puck-side D's battle regardless of which half it's on (the strong
		# side flips with the brain's hysteresis as the puck crosses).
		return AIRoleSlots.Slot.ZONE_D_STRONG
	if d < SLOT_TOP_DEPTH_M and absf(puck_pos.x) <= SLOT_HALF_WIDTH_M:
		return AIRoleSlots.Slot.ZONE_C
	if u >= 0.0:
		return AIRoleSlots.Slot.ZONE_W_STRONG
	return AIRoleSlots.Slot.ZONE_W_WEAK


# Whether `pos` is ice zone coverage picks a man up on: our zone, out to a cover
# envelope past our blue line (AIRushRead.cover_envelope_m). Escorting a man
# still up the ice walks the coverage away from the puck.
static func in_coverage_ice(own_goal_z: float, pos: Vector3) -> bool:
	return signf(own_goal_z) * pos.z >= GameRules.BLUE_LINE_Z - AIRushRead.cover_envelope_m()


# The zone role on the puck: the brain's carrier owner while a carrier comes at
# our net at pace (TeamStrategyView.pressure_slot_override), else the area that
# holds the puck (pressure_owner). `view` may be null (no brain).
static func pressure_slot(view: TeamStrategyView, strong_x: float, own_goal_z: float,
		puck_pos: Vector3) -> int:
	var owner: int = view.pressure_slot_override() if view != null \
			else AIRoleSlots.Slot.NONE
	if owner != AIRoleSlots.Slot.NONE:
		return owner
	return pressure_owner(strong_x, own_goal_z, puck_pos,
			view != null and view.man_down())


# Whether the puck is loose and a teammate of `team_id` other than `peer_id` is
# elected to race it (WorldSnapshot.closest_to_puck_by_team): then he is on the
# puck, and the area that holds it has a man to cover rather than a puck.
static func chased_by_another(snapshot: WorldSnapshot, team_id: int, peer_id: int) -> bool:
	if snapshot == null or snapshot.puck_state == null \
			or snapshot.puck_state.carrier_peer_id != -1:
		return false
	var chaser: int = snapshot.closest_to_puck_by_team.get(team_id, -1)
	return chaser != -1 and chaser != peer_id


# Whether no holder of a zone area the man stands in (`slots`: peer → slot) has
# him: none is nearer our net than he is, to take the ice between, nor within a
# cover envelope of him. `incumbent`: for the defender on him already, who keeps
# him until a holder is goal-side of him by the release margin, however near
# one comes from behind. A man down the one's area is left out: it is the
# perimeter the wedge has given up.
static func behind_every_holder(snapshot: WorldSnapshot, slots: Dictionary,
		strong_x: float, own_goal_z: float, man_pos: Vector3, incumbent: bool,
		man_down: bool) -> bool:
	var goal_side_m: float = _net_distance(own_goal_z, man_pos) \
			- (AREA_RELEASE_MARGIN_M if incumbent else 0.0)
	var owned_within_m: float = 0.0 if incumbent else AIRushRead.cover_envelope_m()
	var in_an_area: bool = false
	for pid: int in slots:
		var slot: int = slots[pid]
		if man_down and slot == AIRoleSlots.Slot.ZONE_W_STRONG:
			continue
		if not snapshot.skater_states.has(pid) \
				or not in_area(slot, strong_x, own_goal_z, man_pos, 0.0, man_down):
			continue
		var holder: Vector3 = snapshot.skater_states[pid].position
		if _net_distance(own_goal_z, holder) < goal_side_m \
				or Vector2(holder.x - man_pos.x, holder.z - man_pos.z).length() < owned_within_m:
			return false
		in_an_area = true
	return in_an_area


# The zone body already on an opposing carrier: of `peers` goal-side of him
# down his line to our net and inside a cover envelope of him, the nearest, a
# tie to the lower peer id. `prev_owner` keeps him out to the release margin.
# -1 with no opposing carrier, with nobody on him, or when the holder of the
# area the puck is in (`slots`: peer → slot) is on him: the area rule stands.
static func on_carrier(snapshot: WorldSnapshot, team_id: int, team_id_by_peer: Dictionary,
		strong_x: float, own_goal_z: float, slots: Dictionary, peers: Array,
		prev_owner: int) -> int:
	if snapshot == null or snapshot.puck_state == null:
		return -1
	var carrier: int = snapshot.puck_state.carrier_peer_id
	var cs: SkaterNetworkState = snapshot.skater_states.get(carrier)
	if cs == null or team_id_by_peer.get(carrier, team_id) == team_id:
		return -1
	var area_slot: int = pressure_owner(strong_x, own_goal_z, snapshot.puck_state.position)
	var to_net := Vector2(-cs.position.x, own_goal_z - cs.position.z).normalized()
	var best_pid: int = -1
	var best: float = INF
	for pid: int in peers:
		var s: SkaterNetworkState = snapshot.skater_states.get(pid)
		if s == null:
			continue
		var rel := Vector2(s.position.x - cs.position.x, s.position.z - cs.position.z)
		var dist: float = rel.length()
		var within: float = AIRushRead.cover_envelope_m() \
				+ (AREA_RELEASE_MARGIN_M if pid == prev_owner else 0.0)
		if rel.dot(to_net) <= 0.0 or dist >= within:
			continue
		if slots.get(pid, AIRoleSlots.Slot.NONE) == area_slot:
			return -1
		if pid == prev_owner:
			dist = 0.0
		if dist < best or (dist == best and pid < best_pid):
			best = dist
			best_pid = pid
	return best_pid


static func _net_distance(own_goal_z: float, pos: Vector3) -> float:
	return Vector2(pos.x, pos.z - own_goal_z).length()


# Whether `pos` is inside `slot`'s responsibility area, expanded by `margin`
# metres (pass AREA_RELEASE_MARGIN_M for the incumbent-man hysteresis).
# Areas deliberately overlap a little at the seams — a man on a boundary is
# briefly double-covered while he's passed off, which is the real handshake.
# `man_down`: the wedge's areas instead.
static func in_area(slot: int, strong_x: float, own_goal_z: float,
		pos: Vector3, margin: float = 0.0, man_down: bool = false) -> bool:
	var d: float = depth_of(own_goal_z, pos)
	var u: float = strong_x * pos.x
	if man_down:
		return _in_wedge_area(slot, d, u, pos.x, margin)
	match slot:
		AIRoleSlots.Slot.ZONE_D_STRONG:
			# The whole low perimeter — corners, boards, behind the net, on
			# BOTH halves (the strong sign flips with the puck; whoever the
			# battle D is owns the low battle ice wherever it sits).
			return d < LOW_ZONE_DEPTH_M + margin
		AIRoleSlots.Slot.ZONE_D_WEAK:
			# The net-front box (in front of the goal line).
			return d >= -margin and d < NET_FRONT_DEPTH_M + margin \
					and absf(pos.x) <= NET_FRONT_HALF_WIDTH_M + margin
		AIRoleSlots.Slot.ZONE_C:
			# The slot corridor between the circles.
			return d >= NET_FRONT_DEPTH_M - margin and d < SLOT_TOP_DEPTH_M + margin \
					and absf(pos.x) <= SLOT_HALF_WIDTH_M + margin
		AIRoleSlots.Slot.ZONE_W_STRONG:
			# Strong half high (wall + point coverage). Closed at the center
			# seam (>=) so the halves overlap there — the handshake ice.
			return d >= LOW_ZONE_DEPTH_M - margin and u >= -margin
		AIRoleSlots.Slot.ZONE_W_WEAK:
			# Weak half from the house up (the whole weak side above the box).
			return d >= NET_FRONT_DEPTH_M - margin and u <= margin
		_:
			return false


# With a man left to nobody in `assigned`, adds to `eligible_men` what each zone
# defender left with nobody can help with: the men out to a cover envelope past
# his own ice (`AREA_RELEASE_MARGIN_M` more for the man he had in `prev`), whom
# he has under his stick from its edge. They include men already held, so a held
# man can be handed to him and his defender sent to the open one. False when
# nothing was added. For five a side; a man down the wedge stays home.
static func widen_for_the_free(eligible_men: Dictionary, assigned: Dictionary,
		zone_slot_by_def: Dictionary, man_pos: Dictionary, prev: Dictionary,
		strong_x: float, own_goal_z: float) -> bool:
	if assigned.size() >= man_pos.size():
		return false
	var widened: bool = false
	for def_pid: int in zone_slot_by_def:
		if assigned.has(def_pid):
			continue
		var allowed: Dictionary = eligible_men[def_pid]
		for man: int in man_pos:
			var margin: float = AIRushRead.cover_envelope_m()
			if prev.get(def_pid, -1) == man:
				margin += AREA_RELEASE_MARGIN_M
			if not allowed.has(man) and in_area(zone_slot_by_def[def_pid], strong_x,
					own_goal_z, man_pos[man], margin):
				allowed[man] = true
				widened = true
	return widened


# The role's breathing rest anchor for the current puck position. Anchors
# interpolate between the collapsed pose (puck below the goal line) and the
# extended pose (puck at the point) on the puck's depth, so the structure
# slides continuously instead of teleporting between stances.
static func anchor_of(slot: int, strong_x: float, own_goal_z: float,
		puck_pos: Vector3, man_down: bool = false) -> Vector3:
	var d_p: float = depth_of(own_goal_z, puck_pos)
	# 0 = fully collapsed (puck at/below the goal line), 1 = fully extended.
	var t: float = clampf((d_p - BREATHE_LOW_DEPTH_M)
			/ (BREATHE_HIGH_DEPTH_M - BREATHE_LOW_DEPTH_M), 0.0, 1.0)
	if man_down:
		match slot:
			AIRoleSlots.Slot.ZONE_D_STRONG:
				return _at(strong_x, own_goal_z, WEDGE_BASE_U_M, WEDGE_BASE_DEPTH_M)
			AIRoleSlots.Slot.ZONE_D_WEAK:
				return _at(strong_x, own_goal_z, -WEDGE_BASE_U_M, WEDGE_BASE_DEPTH_M)
			AIRoleSlots.Slot.ZONE_C:
				return _at(strong_x, own_goal_z, WEDGE_TIP_U_M,
						lerpf(WEDGE_TIP_DEPTH_LOW_M, WEDGE_TIP_DEPTH_HIGH_M, t))
			AIRoleSlots.Slot.ZONE_W_STRONG:
				# With the puck in the house he has nothing to chase: the top
				# of it, on the puck's side.
				return _at(strong_x, own_goal_z, W_STRONG_SINK_U_M, W_STRONG_SINK_DEPTH_M)
	match slot:
		AIRoleSlots.Slot.ZONE_D_STRONG:
			return _at(strong_x, own_goal_z, D_STRONG_REST_U_M, D_STRONG_REST_DEPTH_M)
		AIRoleSlots.Slot.ZONE_D_WEAK:
			return _at(strong_x, own_goal_z, D_WEAK_REST_U_M, D_WEAK_REST_DEPTH_M)
		AIRoleSlots.Slot.ZONE_C:
			return _at(strong_x, own_goal_z, C_REST_U_M,
					lerpf(C_REST_DEPTH_LOW_M, C_REST_DEPTH_HIGH_M, t))
		AIRoleSlots.Slot.ZONE_W_STRONG:
			# Point threat: step into the shot lane (a fraction up the
			# puck→net line) rather than body-chasing the point man.
			if d_p > POINT_THREAT_DEPTH_M:
				var our_net := Vector3(0.0, 0.0, own_goal_z)
				var to_net: Vector3 = our_net - puck_pos
				var lane_len: float = to_net.length()
				if lane_len > 0.001:
					return puck_pos + to_net * (SHOT_LANE_STEP_M / lane_len)
			# Otherwise breathe between the circle-top sink and the wall lane.
			return _at(strong_x, own_goal_z,
					lerpf(W_STRONG_SINK_U_M, W_STRONG_WALL_U_M, t),
					lerpf(W_STRONG_SINK_DEPTH_M, W_STRONG_WALL_DEPTH_M, t))
		AIRoleSlots.Slot.ZONE_W_WEAK:
			return _at(strong_x, own_goal_z,
					lerpf(W_WEAK_SAG_U_M, W_WEAK_POINT_U_M, t),
					lerpf(W_WEAK_SAG_DEPTH_M, W_WEAK_POINT_DEPTH_M, t))
		_:
			return Vector3(0.0, 0.0, own_goal_z)


# A player's defensive home post (plan §5), the floor station retreats fall
# back to. A defenseman's post is the dot lane at his own blue line; a
# forward's is the high (F3) ice just up-ice of it. `side_sign` is the player's
# home side as a world-X sign (PlayerRules.home_side_x; 0 = C/unknown → middle).
static func defensive_anchor(is_defense: bool, side_sign: float,
		own_goal_z: float) -> Vector3:
	var own_dir: float = signf(own_goal_z)
	if is_defense:
		return Vector3(side_sign * D_HOME_U_M, 0.0, own_dir * GameRules.BLUE_LINE_Z)
	return Vector3(side_sign * D_HOME_U_M, 0.0,
			own_dir * (GameRules.BLUE_LINE_Z - F_HOME_DEPTH_INTO_NZ_M))


# Whether depth `d` and world x are inside the house the wedge protects: in
# front of the goal line, under the slot's top, between the circles.
static func _in_house(d: float, x: float, margin: float) -> bool:
	return d >= -margin and d < SLOT_TOP_DEPTH_M + margin \
			and absf(x) <= SLOT_HALF_WIDTH_M + margin


# The wedge's owner of a puck at depth `d`, strong-signed lateral `u`, world
# `x`: the base man on its side low in the house, the tip above them, and the
# one everywhere outside it.
static func _wedge_owner(d: float, u: float, x: float) -> int:
	if not _in_house(d, x, 0.0):
		return AIRoleSlots.Slot.ZONE_W_STRONG
	if d >= NET_FRONT_DEPTH_M:
		return AIRoleSlots.Slot.ZONE_C
	return AIRoleSlots.Slot.ZONE_D_STRONG if u >= 0.0 else AIRoleSlots.Slot.ZONE_D_WEAK


static func _in_wedge_area(slot: int, d: float, u: float, x: float, margin: float) -> bool:
	match slot:
		AIRoleSlots.Slot.ZONE_D_STRONG:
			return _in_house(d, x, margin) and d < NET_FRONT_DEPTH_M + margin and u >= -margin
		AIRoleSlots.Slot.ZONE_D_WEAK:
			return _in_house(d, x, margin) and d < NET_FRONT_DEPTH_M + margin and u <= margin
		AIRoleSlots.Slot.ZONE_C:
			return _in_house(d, x, margin) and d >= NET_FRONT_DEPTH_M - margin
		AIRoleSlots.Slot.ZONE_W_STRONG:
			# Everything the house is not, and its rim: the handshake ice.
			return not _in_house(d, x, -margin)
		_:
			return false


# World point at lateral u (strong-signed) and depth d in the defended zone.
static func _at(strong_x: float, own_goal_z: float, u: float, d: float) -> Vector3:
	var own_dir: float = signf(own_goal_z)
	return Vector3(strong_x * u, 0.0, own_dir * (GameRules.GOAL_LINE_Z - d))
