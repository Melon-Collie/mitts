class_name AIRushLaneFan
extends RefCounted

# The odd-man rush defender's stand: on the carrier's line to the net, or fanned
# off it into a receiver's feed lane.

const RUSH_LANE_FAN_FRACTIONS: Array[float] = [0.25, 0.5, 0.75, 1.0]
const LINE_HOLD_MARGIN: float = 0.04
const LANE_PLAY_DANGER_BAR: float = 0.5


# Argmax over the retreat-line point plus fan candidates toward each dangerous
# receiver's feed lane, all `gap` from the carrier, each priced by what it takes
# from the carrier's best option (AIDefensiveVerbs.carrier_best_option) at the
# stand's ride. The 2-on-1 doctrine is derived rather than scripted: the goalie
# is in every option, so "the goalie takes the shooter, I take the pass" falls
# out of the max.
static func target(ctx: RoleContext, read: AIRushRead,
		ap: AICarrierApproach, our_net: Vector3, gap: float) -> Vector3:
	var carrier_pos: Vector3 = ap.carrier_pos
	var dir_net: Vector3 = ap.dir_net
	var receivers: Array[Vector3] = ctx.scratch_opp_receivers
	receivers.clear()
	for i: int in read.attackers.size():
		if read.attackers[i] == read.carrier_peer:
			continue
		receivers.append(read.attacker_leads[i])
	if receivers.is_empty():
		return Vector3.INF

	var teammates: Array[Vector3] = ctx.scratch_teammates
	AIRoleReads.collect_teammates_excluding_self(ctx, teammates)
	var our_goalie_pos: Vector3 = AIRoleReads.resolve_our_goalie_pos(ctx)
	var poss: AIPossessionValue = AIRoleReads.defence_possession(ctx, teammates)
	var bases: Array[float] = ctx.scratch_option_bases
	AIDefensiveVerbs.carrier_option_bases(poss, carrier_pos, ap.carrier_vel,
			our_goalie_pos, receivers, bases)

	var self_caps: AISkaterCaps = ctx.caps_by_peer.get(ctx.peer_id)
	var ride: Vector3 = AIRoleReads.stand_ride_velocity(ctx)
	var on_line: Vector3 = carrier_pos + dir_net * gap
	var best_pos: Vector3 = on_line
	var best_score: float = LINE_HOLD_MARGIN - AIDefensiveVerbs.carrier_best_option(
			poss, on_line, ride, self_caps, carrier_pos, ap.carrier_vel, our_goalie_pos,
			receivers, bases)

	var a_net: float = atan2(dir_net.z, dir_net.x)
	for i: int in receivers.size():
		# Only leave the shooter for a genuine immediate threat: his one-timer off
		# the feed, our keeper square on the carrier as he stands, must clear the
		# bar.
		var recv_danger: float = AIShotValue.feed(carrier_pos, receivers[i],
				AIPuckLane.expected_pass_speed(carrier_pos, receivers[i]), our_net,
				our_goalie_pos, true)
		if recv_danger < LANE_PLAY_DANGER_BAR:
			continue
		var lane_x: float = receivers[i].x - carrier_pos.x
		var lane_z: float = receivers[i].z - carrier_pos.z
		if lane_x * lane_x + lane_z * lane_z < 0.25:
			continue  # receiver on top of the carrier — no lane to play
		var a_delta: float = wrapf(atan2(lane_z, lane_x) - a_net, -PI, PI)
		for f: float in RUSH_LANE_FAN_FRACTIONS:
			var a_off: float = a_delta * f
			if absf(a_off) >= PI * 0.5:
				continue  # never rotate past goal-side of the carrier
			var a: float = a_net + a_off
			var c := Vector3(
					carrier_pos.x + cos(a) * gap, 0.0,
					carrier_pos.z + sin(a) * gap)
			if not AIStationSearch.is_legal_position(c):
				continue
			var score: float = -AIDefensiveVerbs.carrier_best_option(
					poss, c, ride, self_caps, carrier_pos, ap.carrier_vel, our_goalie_pos,
					receivers, bases)
			if score > best_score:
				best_score = score
				best_pos = c
	return best_pos
