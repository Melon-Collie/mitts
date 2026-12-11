class_name AIOneTouchRead
extends RefCounted

# Whether a skater reaching a loose puck strikes it (the hit: the shoot button
# held without the puck) rather than catching it, and where he sends it.
# Everything here is something he sees: where the puck meets his stick, his own
# pace, and where the other team's skaters are and how fast they are coming.

# From a catch to the puck leaving his stick again under control: the press of
# the quickest release a bot has.
const RELEASE_S: float = AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S
# A strike at the net is taken below the tops of their circles.
const SHOOTING_RANGE_Z: float = AIShotBlockRead.SHOOTING_RANGE_Z
# How far up the ice a clear is aimed: a wall's point this far on is past a
# forechecker standing on the puck.
const CLEAR_UP_ICE_M: float = 8.0
# An opponent this far along a clear's line has not got it in his reach yet.
const CLEAR_LANE_M: float = 10.0


# When the blade (`reach` from the body) first meets the puck on their present
# paths, on the ice plane; INF when it does not.
static func meet_time(self_pos: Vector3, self_vel: Vector3, puck_pos: Vector3,
		puck_vel: Vector3, reach: float) -> float:
	var px: float = puck_pos.x - self_pos.x
	var pz: float = puck_pos.z - self_pos.z
	var vx: float = puck_vel.x - self_vel.x
	var vz: float = puck_vel.z - self_vel.z
	var c: float = px * px + pz * pz - reach * reach
	if c <= 0.0:
		return 0.0
	var a: float = vx * vx + vz * vz
	var b: float = px * vx + pz * vz
	if a < 1e-6 or b >= 0.0:
		return INF
	var disc: float = b * b - a * c
	if disc < 0.0:
		return INF
	return (-b - sqrt(disc)) / a


# When a puck inside or entering the reach leaves it again on their present
# paths; INF for one that stays (a puck at rest beside him) or never enters.
static func leave_time(self_pos: Vector3, self_vel: Vector3, puck_pos: Vector3,
		puck_vel: Vector3, reach: float) -> float:
	var px: float = puck_pos.x - self_pos.x
	var pz: float = puck_pos.z - self_pos.z
	var vx: float = puck_vel.x - self_vel.x
	var vz: float = puck_vel.z - self_vel.z
	var a: float = vx * vx + vz * vz
	if a < 1e-6:
		return INF
	var b: float = px * vx + pz * vz
	var disc: float = b * b - a * (px * px + pz * pz - reach * reach)
	if disc < 0.0:
		return INF
	return (-b + sqrt(disc)) / a


# An opponent's stick is on the puck before he could have caught it and moved
# it: the earliest of them reaches where he would be carrying it, `control_s`
# after the catch, sooner than he does.
static func no_time_to_catch(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, caps_by_peer: Dictionary, meet: Vector3,
		self_vel: Vector3, meet_s: float, control_s: float) -> bool:
	var held_at := Vector3(meet.x + self_vel.x * control_s, 0.0,
			meet.z + self_vel.z * control_s)
	var mine_s: float = meet_s + control_s
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, team_id) == team_id or snapshot.is_out_of_play(pid):
			continue
		var opp: SkaterNetworkState = snapshot.skater_states[pid]
		if opp.knockdown_timer > 0.0:
			continue
		var caps: AISkaterCaps = caps_by_peer.get(pid)
		var accel: float = caps.max_accel if caps != null \
				else GameRules.DEFAULT_SKATER_THRUST_M_S2
		if AIArrival.reach_eta(opp.position, held_at, opp.velocity,
				AILoosePuckChase.race_vmax(caps), accel,
				AILoosePuckChase.race_reach(caps)) < mine_s:
			return true
	return false


# Where the strike is sent from `meet`: at the middle of their net inside
# shooting range, else along the clearest of the lines up the ice (up either
# wall, and outside our own end straight ahead), the nearer wall on a tie. INF
# behind their goal line, where there is no ice up from it to send it to.
static func strike_target(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, meet: Vector3, own_goal_dir: float) -> Vector3:
	var attack: float = -own_goal_dir
	var depth: float = attack * meet.z
	if depth >= GameRules.GOAL_LINE_Z:
		return Vector3.INF
	if depth > SHOOTING_RANGE_Z:
		return Vector3(0.0, 0.0, attack * GameRules.GOAL_LINE_Z)
	var up_z: float = meet.z + attack * CLEAR_UP_ICE_M
	var near_side: float = 1.0 if meet.x >= 0.0 else -1.0
	var best := Vector3(near_side * GameRules.INNER_HALF_WIDTH, 0.0, up_z)
	var best_clear: float = lane_clearance(snapshot, team_id, team_id_by_peer, meet, best)
	var far := Vector3(-near_side * GameRules.INNER_HALF_WIDTH, 0.0, up_z)
	var far_clear: float = lane_clearance(snapshot, team_id, team_id_by_peer, meet, far)
	if far_clear > best_clear:
		best = far
		best_clear = far_clear
	if depth > -GameRules.BLUE_LINE_Z:
		var ahead := Vector3(meet.x, 0.0, up_z)
		if lane_clearance(snapshot, team_id, team_id_by_peer, meet, ahead) > best_clear:
			best = ahead
	return best


# How far the nearest opponent stands off the line from `from` toward `to`,
# over its first CLEAR_LANE_M; INF with nobody along it.
static func lane_clearance(snapshot: WorldSnapshot, team_id: int,
		team_id_by_peer: Dictionary, from: Vector3, to: Vector3) -> float:
	var dx: float = to.x - from.x
	var dz: float = to.z - from.z
	var length: float = sqrt(dx * dx + dz * dz)
	if length < 1e-4:
		return 0.0
	dx /= length
	dz /= length
	var clear: float = INF
	for pid: int in snapshot.skater_states:
		if team_id_by_peer.get(pid, team_id) == team_id:
			continue
		var opp: SkaterNetworkState = snapshot.skater_states[pid]
		var ox: float = opp.position.x - from.x
		var oz: float = opp.position.z - from.z
		var along: float = ox * dx + oz * dz
		if along <= 0.0 or along > CLEAR_LANE_M:
			continue
		clear = minf(clear, absf(ox * dz - oz * dx))
	return clear
