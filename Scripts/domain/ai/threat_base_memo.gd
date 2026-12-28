class_name AIThreatBaseMemo

# What each opponent's shot is worth against our skaters where they stand,
# valued once a brain tick for every marker to read rather than once a marker.

var _defenders: Array[Vector3] = []
var _defender_vels: Array[Vector3] = []
var _defender_caps: Array[AISkaterCaps] = []
var _possession := AIPossessionValue.new()


# Refills `out` (opponent peer → value); empty while `slots` holds no marker.
func refresh(out: Dictionary[int, float], snapshot: WorldSnapshot, slots: Dictionary[int, int],
		team_id: int, team_id_by_peer: Dictionary, caps_by_peer: Dictionary,
		our_net: Vector3, our_goalie_pos: Vector3) -> void:
	out.clear()
	if snapshot == null or slots.find_key(AIRoleSlots.Slot.MARK) == null:
		return
	_defenders.clear()
	_defender_vels.clear()
	_defender_caps.clear()
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) == team_id:
			_defenders.append(snapshot.skater_states[pid].position)
			_defender_vels.append(snapshot.skater_states[pid].velocity)
			_defender_caps.append(caps_by_peer.get(pid))
	_possession.fill(our_net, _defenders, _defender_vels, _defender_caps)
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, -1) == team_id:
			continue
		var s: SkaterNetworkState = snapshot.skater_states[pid]
		out[pid] = _possession.threat_of_carrier(s.position, s.velocity, our_goalie_pos)
