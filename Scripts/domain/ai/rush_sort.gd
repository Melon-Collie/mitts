class_name AIRushSort

# Who has whom off the puck while 5v5 defends a rush (TRANS_DEFENSE), as one
# list of picks (Scripts/domain/ai/CLAUDE.md, "The rush is sorted once").
# TeamBrain runs `sort` each brain tick and publishes it; the roles read their
# man back through `my_man`.

# The men still to be picked and their time to our net, and the picks so far.
class Picks:
	var men: Array[int] = []
	var eta_s: Array[float] = []
	var lead_x: Array[float] = []
	var by_defender: Dictionary[int, int] = {}
	var prev: Dictionary = {}

	# Hands `defender` the man soonest to our net whose lead is between `from_x`
	# and `to_x`. The man he had last tick is his a little past the edge of his
	# lane, and against one only a little sooner; a dead heat is the lower peer id's.
	func take(defender: int, from_x: float, to_x: float) -> void:
		if defender == -1 or by_defender.has(defender):
			return
		var best: int = -1
		var best_s: float = INF
		for i: int in men.size():
			var held: bool = prev.get(defender, -1) == men[i]
			var margin: float = AIZoneCoverage.AREA_RELEASE_MARGIN_M if held else 0.0
			if lead_x[i] < from_x - margin or lead_x[i] > to_x + margin:
				continue
			var s: float = eta_s[i] - (AIRoleSlots.HYSTERESIS_PENALTY_S if held else 0.0)
			if s < best_s or (s == best_s and best != -1 and men[i] < men[best]):
				best_s = s
				best = i
		if best == -1:
			return
		by_defender[defender] = men[best]
		men.remove_at(best)
		eta_s.remove_at(best)
		lead_x.remove_at(best)


# Defender peer → his man. `slots` is the brain's peer → role, `carrier_slot` the
# role on the carrier, `pins` a ping's own pairs. The carrier is spoken for, and
# with the puck in flight so is the passer (`released_by`): whoever had him has
# him still.
static func sort(slots: Dictionary[int, int], carrier_slot: int, read: AIRushRead,
		strong_x: float, released_by: int, pins: Dictionary, prev: Dictionary) -> Dictionary[int, int]:
	var picks := Picks.new()
	picks.prev = prev
	var spoken_for: int = read.carrier_peer if read.carrier_peer != -1 else released_by
	for i: int in read.attackers.size():
		if read.attackers[i] != spoken_for and pins.find_key(read.attackers[i]) == null:
			picks.men.append(read.attackers[i])
			picks.eta_s.append(read.attacker_eta_s[i])
			picks.lead_x.append(read.attacker_leads[i].x * strong_x)
	if picks.men.is_empty():
		return picks.by_defender

	# Lanes in x toward the strong side.
	var band: float = AIRoleRushD.D2_MID_LANE_HALF_WIDTH_M
	var middle_slot: int = AIBackLineStands.middle_slot(carrier_slot, read)
	var middle_d: int = _home(slots, middle_slot, read)
	var weak: int = _home(slots, AIRoleSlots.Slot.BACK_WEAK, read)
	picks.take(middle_d, -band, band)
	if middle_slot == AIRoleSlots.Slot.NONE:
		# BACK_MID is on a carrier in the middle: his partner has the strong lane.
		picks.take(_home(slots, AIRoleSlots.Slot.BACK_STRONG, read), 0.0, INF)
	# With no D home in the middle, the net is the weak side's before the wall is.
	picks.take(weak, -INF, 0.0 if middle_d != -1 else band)
	# A shape with a layer up the ice has no BACK_WEAK: what gets behind it is the
	# pair's, one lane each, and what is still ahead of it the layer's.
	var wall_strong: int = _home(slots, AIRoleSlots.Slot.NZ_WALL_R if strong_x > 0.0
			else AIRoleSlots.Slot.NZ_WALL_L, read)
	var wall_weak: int = _home(slots, AIRoleSlots.Slot.NZ_WALL_L if strong_x > 0.0
			else AIRoleSlots.Slot.NZ_WALL_R, read)
	if wall_strong != -1 or wall_weak != -1:
		picks.take(middle_d, -INF, band)
		picks.take(wall_strong, 0.0, INF)
		picks.take(wall_weak, -INF, 0.0)
	picks.take(_home(slots, AIRoleSlots.Slot.NZ_MID, read), -INF, INF)
	# Nobody in his lane: a second man through the middle.
	picks.take(weak, -INF, band)
	return picks.by_defender


# The holder of `slot`, -1 with none or while he is still on his way back: a
# body behind the rush has no man, only the trip home.
static func _home(slots: Dictionary[int, int], slot: int, read: AIRushRead) -> int:
	if slot == AIRoleSlots.Slot.NONE:
		return -1
	for pid: int in slots:
		if slots[pid] == slot:
			return pid if read.recovery_by_peer.get(pid, AIRushRead.Recovery.INSIDE) \
					== AIRushRead.Recovery.INSIDE else -1
	return -1


# The man the sort gave this body, once he is in its ice (in_my_ice); else -1,
# the role's cue to hold its post.
static func my_man(ctx: RoleContext, pickup_m: float) -> int:
	var i: int = ctx.rush_read.attackers.find(ctx.assigned_threat_peer)
	return ctx.assigned_threat_peer if i != -1 and in_my_ice(ctx, i, pickup_m) else -1


# Whether the attacker at `i` of the rush read is this body's to pick up: within
# `pickup_m` of our net, or as much further as he would gain on it while it
# builds to his pace. Picked up only on arrival, a man at pace is past a body
# still skating its post's.
static func in_my_ice(ctx: RoleContext, i: int, pickup_m: float) -> bool:
	var pid: int = ctx.rush_read.attackers[i]
	var man: SkaterNetworkState = ctx.snapshot.skater_states.get(pid)
	if man == null:
		return false
	var lead: Vector3 = ctx.rush_read.attacker_leads[i]
	var to_net := Vector3(ctx.defending_goal_pos.x - lead.x, 0.0,
			ctx.defending_goal_pos.z - lead.z)
	var dist: float = maxf(to_net.length(), 0.001)
	return dist <= pickup_m + AIRoleRushD.head_start_on_me(ctx, to_net / dist, man.velocity,
			dist, pid, AIRoleRushD.RETREAT_FINISH_M)


# Covers `man_pid`; false with nobody to cover. One picked up early for his pace,
# still outside `pickup_m`, is met from my own lane, and in 5v5 no further up the
# ice than our line (or `post`, for a layer above it): past it I have left the
# line for a trailer.
static func cover_man(ctx: RoleContext, d: RoleDecision, man_pid: int, post: Vector3,
		pickup_m: float) -> bool:
	if not AIDefensiveVerbs.cover_threat(ctx, d, man_pid,
			AIRoleReads.resolve_defensive_play_ref(ctx)):
		return false
	if AIRoleReads.xz_distance(ctx.rush_read.attacker_leads[
			ctx.rush_read.attackers.find(man_pid)], ctx.defending_goal_pos) <= pickup_m:
		return true
	d.target_position.x = post.x
	if ctx.team_size >= 5:
		var highest_m: float = maxf(AIRoleNeutralZone.line_depth_m(),
				AIRoleNeutralZone.depth_of(ctx, post))
		d.target_position.z = ctx.own_goal_dir * (GameRules.GOAL_LINE_Z
				- minf(AIRoleNeutralZone.depth_of(ctx, d.target_position), highest_m))
	return true
