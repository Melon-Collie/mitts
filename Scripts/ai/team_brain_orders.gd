class_name TeamBrainOrders
extends RefCounted

# What a team's live ping orders (AIPingDirectives) do to TeamBrain's roles, and
# the defensive job each of its humans is shown (AIDefensiveDuty), which is read
# off those roles once the orders are in. The brain is handed in on every call
# rather than held: it holds this, and the two would never be freed.

# Where each body a GET_BACK reaches skates to; gone once he is back.
var called_back_to: Dictionary[int, Vector3] = {}
# Each HUMAN's defensive job, and a count that moves whenever it is read again.
# Every read makes a new Dictionary and the entries are never mutated, so a
# reader on another thread may keep the one it has.
var duties: Dictionary[int, AIDefensiveDuty] = {}
var duties_revision: int = 0
# Our body on their puck as of the last compute (_on_their_puck).
var _on_puck_peer: int = -1


# A ping as it comes in. A switch is about the men the two have right now.
func take(brain: TeamBrain, type: int, pinger_peer: int, target_peer: int,
		obeyer_peer: int) -> void:
	var trades: bool = type == PingRules.Type.SWITCH
	brain.ping_directives.add(type, pinger_peer, target_peer, obeyer_peer,
			PingRules.directive_duration_s(type),
			_man_of(brain, pinger_peer) if trades else -1,
			_man_of(brain, obeyer_peer) if trades else -1)


# The man `peer_id` has as things stand: their carrier for the body on him, else
# his man in the partition. -1 for none.
func _man_of(brain: TeamBrain, peer_id: int) -> int:
	if peer_id == _on_puck_peer and brain._held_by != -1 \
			and brain._team_id_by_peer.get(brain._held_by, brain.team_id) != brain.team_id:
		return brain._held_by
	return brain.threat_assignments.get(peer_id, -1)


# After the slot election and ahead of the threat partition, which matches round
# the men handed out here.
func apply(brain: TeamBrain, snapshot: WorldSnapshot, carrier: int) -> void:
	_override_roles(brain, snapshot, carrier)
	_read_called_back(brain, snapshot, carrier)


# Runs the live orders over the roles. One that puts another body on their
# carrier moves the 5v5 ownership of him too.
func _override_roles(brain: TeamBrain, snapshot: WorldSnapshot, carrier: int) -> void:
	if brain.ping_directives.is_empty():
		return
	var on_puck: int = _on_their_puck(brain, snapshot)
	var now_on: int = brain.ping_directives.apply_overrides(brain.slot_assignments, brain._ping_cover_pins,
			carrier, on_puck, _relief_for(brain, snapshot, on_puck))
	if now_on == on_puck or now_on == -1 or brain.team_size < 5:
		return
	var slot: int = brain.slot_assignments[now_on]
	if AIRoleSlots5.is_zone_slot(slot) or AIRoleSlots.is_back_line_d(slot):
		brain._pressure_owner_peer = now_on
		brain._pressure_slot_override = slot


# Our body on their puck: the one racing a loose one, else whoever's role owns
# its carrier. -1 while we are not defending.
func _on_their_puck(brain: TeamBrain, snapshot: WorldSnapshot) -> int:
	if snapshot == null or snapshot.puck_state == null:
		return -1
	if brain.state == AIPossessionState.State.FORECHECK:
		return AIRoleSlots.prev_holder(brain.slot_assignments, AIRoleSlots.Slot.F1_PRESSURE)
	if brain.state == AIPossessionState.State.TRANS_DEFENSE:
		return brain._pressure_owner_peer if brain._pressure_owner_peer != -1 \
				else AIRoleSlots.prev_holder(brain.slot_assignments, AIRoleSlots.Slot.BACK_STRONG)
	if brain.state != AIPossessionState.State.DZONE:
		return -1
	if snapshot.puck_state.carrier_peer_id == -1:
		var chaser: int = snapshot.closest_to_puck_by_team.get(brain.team_id, -1)
		if brain.slot_assignments.has(chaser):
			return chaser
	return AIRoleSlots.prev_holder(brain.slot_assignments, AIRoleSlots.Slot.PRESSURE if brain.team_size < 5
			else AIZoneCoverage.pressure_slot(brain, brain._strong_x, brain._own_goal_z,
					snapshot.puck_state.position))


# Who takes the puck over from `on_puck` when an order sends him to a man: the
# nearest other body of ours to it with no order of his own.
func _relief_for(brain: TeamBrain, snapshot: WorldSnapshot, on_puck: int) -> int:
	if on_puck == -1:
		return -1
	var best_pid: int = -1
	var best: float = INF
	for pid: int in brain.slot_assignments:
		var s: SkaterNetworkState = snapshot.skater_states.get(pid)
		if s == null or pid == on_puck or brain.ping_directives.is_under_order(pid):
			continue
		var d: float = AIRoleReads.xz_distance(s.position, snapshot.puck_state.position)
		if d < best or (d == best and pid < best_pid):
			best = d
			best_pid = pid
	return best_pid


# GET_BACK: everyone it reaches who is still up the ice of our line's post skates
# to it, in his own lane. Called back as a team into a defending shape, the
# shape's own roles are the way back.
func _read_called_back(brain: TeamBrain, snapshot: WorldSnapshot, carrier: int) -> void:
	called_back_to.clear()
	if brain.ping_directives.is_empty() or snapshot == null or snapshot.puck_state == null:
		return
	if brain.ping_directives.team_called_back() and (brain.state == AIPossessionState.State.DZONE
			or brain.state == AIPossessionState.State.TRANS_DEFENSE):
		return
	var own_dir: float = signf(brain._own_goal_z)
	for pid: int in brain.slot_assignments:
		if pid == carrier or not brain.ping_directives.is_called_back(pid) \
				or not snapshot.skater_states.has(pid):
			continue
		var post: Vector3 = AIRoleSlots.back_post(brain._own_goal_z, snapshot.puck_state.position,
				PlayerRules.home_side_x(brain.position_of(pid), own_dir) * AIRoleSlots.BACK_LANE_X_M)
		var up_ice_m: float = own_dir * (post.z - snapshot.skater_states[pid].position.z)
		if up_ice_m > AIZoneCoverage.AREA_RELEASE_MARGIN_M:
			called_back_to[pid] = post


func read_duties(brain: TeamBrain, snapshot: WorldSnapshot) -> void:
	duties = {}
	duties_revision += 1
	var defending: bool = brain.state == AIPossessionState.State.DZONE \
			or brain.state == AIPossessionState.State.TRANS_DEFENSE \
			or brain.state == AIPossessionState.State.FORECHECK
	if snapshot == null or snapshot.puck_state == null:
		return
	# The shape can lag a turnover by a tick; nobody defends his own carrier.
	defending = defending and _has_opponents(brain, snapshot) and brain._team_id_by_peer.get(
			snapshot.puck_state.carrier_peer_id, -1) != brain.team_id
	_on_puck_peer = _on_their_puck(brain, snapshot) if defending else -1
	for pid: int in brain.slot_assignments:
		if brain._bot_peers.has(pid) or not snapshot.skater_states.has(pid):
			continue
		if called_back_to.has(pid):
			duties[pid] = AIDefensiveDuty.at_post(called_back_to[pid])
		elif defending:
			duties[pid] = _duty_of(brain, pid, snapshot)


func _has_opponents(brain: TeamBrain, snapshot: WorldSnapshot) -> bool:
	for pid: int in snapshot.skater_states:
		if brain._team_id_by_peer.get(pid, brain.team_id) != brain.team_id:
			return true
	return false


func _duty_of(brain: TeamBrain, pid: int, snapshot: WorldSnapshot) -> AIDefensiveDuty:
	var slot: int = brain.slot_assignments[pid]
	var puck: PuckNetworkState = snapshot.puck_state
	var post: Vector3 = AIDefensiveDuty.post_of(slot, brain.state, brain._own_goal_z, brain._strong_x,
			puck.position, brain.team_size, brain._edge < 0)
	var man: int = brain.threat_assignments.get(pid, -1)
	if pid == _on_puck_peer or (AIRoleSlots.pressures_puck(slot)
			and not AIRoleSlots.is_back_line_d(slot)):
		if puck.carrier_peer_id == -1:
			return AIDefensiveDuty.on_puck()
		man = puck.carrier_peer_id
	# The back line holds our blue line until its man comes to it.
	var man_state: SkaterNetworkState = snapshot.skater_states.get(man)
	var waits: bool = brain.state == AIPossessionState.State.TRANS_DEFENSE \
			and slot != AIRoleSlots.Slot.NZ_F1 and slot != AIRoleSlots.Slot.PRESSURE \
			and not brain._ping_cover_pins.has(pid)
	if man_state != null and not (waits and post.is_finite()
			and signf(brain._own_goal_z) * (post.z - man_state.position.z) > AIRushRead.cover_envelope_m()):
		return AIDefensiveDuty.on_man(man)
	return AIDefensiveDuty.at_post(post) if post.is_finite() else AIDefensiveDuty.new()


# What the bots read of the orders until the next compute.
func freeze_into(view: TeamBrainView, brain: TeamBrain) -> void:
	view.ping_chase_peer_val = brain.ping_chase_peer()
	view.ping_move_by_peer.clear()
	view.ping_shoot_by_peer.clear()
	view.ping_dump_by_peer.clear()
	view.ping_pass_by_peer.clear()
	for pid: int in brain.slot_assignments:
		view.ping_move_by_peer[pid] = brain.ping_move_target(pid)
		view.ping_shoot_by_peer[pid] = brain.ping_shoot(pid)
		view.ping_dump_by_peer[pid] = brain.ping_dump(pid)
		view.ping_pass_by_peer[pid] = brain.ping_pass_target(pid)
