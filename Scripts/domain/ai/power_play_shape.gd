class_name AIPowerPlayShape

# The shape a 5v5 team with more skaters on the ice sets in their zone, a 1-3-1
# or an umbrella (AITeamTactics.PowerPlay): its posts, which of them a carrier of ours is standing on, and who takes the two
# flanks. AIRoleSlots5 runs the rest of the election; AIRolePowerPlay stands
# each man on his post.

# Posts, as depth off the attacked goal line and lateral offset. The flank is
# the top of the circle a stride outside the dot lane, where a feed across the
# slot arrives square to a one-timer; the bumper is between the hash marks.
const FLANK_X_M: float = 8.5
const FLANK_DEPTH_M: float = 9.0
const BUMPER_DEPTH_M: float = 7.0
const NET_FRONT_DEPTH_M: float = 2.5
# The umbrella's flanks: above the circle, a one-timer's range from the top man
# and level enough with him to walk the puck across the three of them. Its
# bumper is a second low man, off the far post from the puck.
const UMBRELLA_FLANK_X_M: float = 8.5
const UMBRELLA_FLANK_DEPTH_M: float = 12.5
const UMBRELLA_LOW_DEPTH_M: float = 5.0
const _NOBODY: Array[int] = [-1]

# An instrument's switch (test_ozone_possession_5v5.gd): the ordinary offense a
# man up, to measure the shape against. False in play.
static var off_for_measurement: bool = false


# `slot`'s post for the team defending `own_goal_z`; Vector3.INF for a slot the
# shape has no post for.
static func post(slot: int, own_goal_z: float,
		system: int = AITeamTactics.PowerPlay.ONE_THREE_ONE) -> Vector3:
	var umbrella: bool = system == AITeamTactics.PowerPlay.UMBRELLA
	var flank_x: float = UMBRELLA_FLANK_X_M if umbrella else FLANK_X_M
	var flank_depth: float = UMBRELLA_FLANK_DEPTH_M if umbrella else FLANK_DEPTH_M
	var own_dir: float = signf(own_goal_z)
	var opp_goal_z: float = -own_dir * GameRules.GOAL_LINE_Z
	match slot:
		AIRoleSlots.Slot.PP_POINT:
			return Vector3(0.0, 0.0,
					-own_dir * (GameRules.BLUE_LINE_Z + AIRoleDefenseman.POINT_INSET_M))
		AIRoleSlots.Slot.PP_FLANK_L:
			return Vector3(-flank_x, 0.0, opp_goal_z + own_dir * flank_depth)
		AIRoleSlots.Slot.PP_FLANK_R:
			return Vector3(flank_x, 0.0, opp_goal_z + own_dir * flank_depth)
		AIRoleSlots.Slot.PP_BUMPER:
			return Vector3(0.0, 0.0, opp_goal_z + own_dir
					* (UMBRELLA_LOW_DEPTH_M if umbrella else BUMPER_DEPTH_M))
		AIRoleSlots.Slot.NET_FRONT:
			return Vector3(0.0, 0.0, opp_goal_z + own_dir * NET_FRONT_DEPTH_M)
		_:
			return Vector3.INF


# The five posts in election order. With fewer than five bodies (`bodies`) the
# bumper is the post given up: the other four are the shape's width and depth.
static func specs(own_goal_z: float, bodies: int,
		system: int = AITeamTactics.PowerPlay.ONE_THREE_ONE) -> Array[AIRoleSlots5.SlotSpec]:
	var out: Array[AIRoleSlots5.SlotSpec] = [
		_spec(AIRoleSlots.Slot.PP_POINT, AIRoleSlots5.Group.D, own_goal_z, system),
		_spec(AIRoleSlots.Slot.PP_FLANK_L, AIRoleSlots5.Group.ANY, own_goal_z, system),
		_spec(AIRoleSlots.Slot.PP_FLANK_R, AIRoleSlots5.Group.ANY, own_goal_z, system),
		_spec(AIRoleSlots.Slot.NET_FRONT, AIRoleSlots5.Group.F, own_goal_z, system),
	]
	if bodies >= 5:
		var bumper: AIRoleSlots5.SlotSpec = _spec(
				AIRoleSlots.Slot.PP_BUMPER, AIRoleSlots5.Group.F, own_goal_z, system)
		bumper.home_slot = 0
		out.append(bumper)
	return out


static func _spec(slot: int, group: int, own_goal_z: float,
		system: int) -> AIRoleSlots5.SlotSpec:
	return AIRoleSlots5.SlotSpec.make(slot, group, post(slot, own_goal_z, system))


static func is_flank(slot: int) -> bool:
	return slot == AIRoleSlots.Slot.PP_FLANK_L or slot == AIRoleSlots.Slot.PP_FLANK_R


# The world-x side of the flank a shot of this hand one-times from: his off
# wing, so a feed across the slot arrives on his forehand. A left shot's is the
# attackers' right.
static func off_hand_side_x(is_left_handed: bool, own_goal_z: float) -> float:
	return signf(own_goal_z) if is_left_handed else -signf(own_goal_z)


# Takes the post our carrier stands on out of `posts`: the nearest, the one
# nobody else held last tick kept by AIRoleSlots.HYSTERESIS_PENALTY_M so a
# carrier between two posts does not send the men either side back and forth.
static func drop_the_carriers_post(posts: Array[AIRoleSlots5.SlotSpec], carrier_pid: int,
		carrier_pos: Vector3, prev_assignments: Dictionary) -> void:
	var nearest: int = -1
	var nearest_d: float = INF
	for i: int in posts.size():
		var d: float = Vector2(posts[i].target.x - carrier_pos.x,
				posts[i].target.z - carrier_pos.z).length()
		var holder: Variant = prev_assignments.find_key(posts[i].slot)
		if holder == null or holder == carrier_pid:
			d -= AIRoleSlots.HYSTERESIS_PENALTY_M
		if d < nearest_d:
			nearest_d = d
			nearest = i
	if nearest != -1:
		posts.remove_at(nearest)


# Seats the flanks among `posts` from the bodies not yet `assigned`. A free
# defenseman takes a flank ahead of any forward (the top is filled before this
# runs, so he is the one D the shape puts on a half wall); of the ways to seat
# them, the one with the most men on their off wing wins, then the soonest
# there. Handedness does not change, so the sides hold for the whole advantage.
static func seat_the_flanks(posts: Array[AIRoleSlots5.SlotSpec], snapshot: WorldSnapshot,
		teammates: Array[int], assigned: Dictionary, result: Dictionary[int, int],
		prev_assignments: Dictionary, caps_by_peer: Dictionary,
		position_by_peer: Dictionary, own_goal_z: float) -> void:
	var flanks: Array[AIRoleSlots5.SlotSpec] = []
	for spec: AIRoleSlots5.SlotSpec in posts:
		if is_flank(spec.slot):
			flanks.append(spec)
	var pool: Array[int] = [-1]
	var free_d: int = 0
	for pid: int in teammates:
		if assigned.has(pid):
			continue
		pool.append(pid)
		if PlayerRules.is_defense_slot(position_by_peer.get(pid, 0)):
			free_d += 1
	if flanks.is_empty() or pool.size() == 1:
		return
	var seats: int = mini(flanks.size(), pool.size() - 1)
	var need_d: int = mini(seats, free_d)
	var best: Array[int] = [-1, -1]
	var best_fit: int = -1
	var best_time: float = INF
	# One flank left: the second seat is always empty.
	var seconds: Array[int] = pool if flanks.size() > 1 else _NOBODY
	for a: int in pool:
		for b: int in seconds:
			if a == b or int(a != -1) + int(b != -1) != seats:
				continue
			var pair: Array[int] = [a, b]
			var d_used: int = 0
			var fit: int = 0
			var time: float = 0.0
			for i: int in flanks.size():
				var pid: int = pair[i]
				if pid == -1:
					continue
				if PlayerRules.is_defense_slot(position_by_peer.get(pid, 0)):
					d_used += 1
				var caps: AISkaterCaps = caps_by_peer.get(pid)
				var left: bool = caps.is_left_handed if caps != null else true
				if off_hand_side_x(left, own_goal_z) * flanks[i].target.x > 0.0:
					fit += 1
				var s: SkaterNetworkState = snapshot.skater_states[pid]
				time += AIArrival.time_to_arrive(s.position, flanks[i].target, s.velocity,
						caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S)
				if prev_assignments.get(pid, AIRoleSlots.Slot.NONE) != flanks[i].slot:
					time += AIRoleSlots.HYSTERESIS_PENALTY_S
			if d_used != need_d:
				continue
			if fit > best_fit or (fit == best_fit and time < best_time):
				best_fit = fit
				best_time = time
				best = pair
	for i: int in flanks.size():
		if best[i] != -1:
			result[best[i]] = flanks[i].slot
			assigned[best[i]] = true
