class_name AIBoardBrakeRead
extends RefCounted

# Whether a bot has to stop now or crash into the boards it is heading at
# (BoardWallRules: past his brace the crash staggers him and, from a full one,
# jars the puck off his stick). Read every tick by
# SkaterAgentStateMachine.apply_board_brake, which presses the brake, and every
# step of the carrier's rolled moves (AICarryRollout), which skate it.

# The gap the stop must leave short of the boards before the key goes down (a
# tick or two of the decision reaching the body, and its thrust), and the wider
# one the key is held down to once it has, so shedding speed can't strobe it.
const ENGAGE_MARGIN_M: float = 0.5
const RELEASE_MARGIN_M: float = 1.0
# The speed into the boards he stops to: under his brace by what his push adds
# between two reads (a step of the rollout's, a tick or two of the decision's
# lag), so letting the key up at it never carries him over.
const ARRIVAL_SPEED_M_S: float = BoardWallRules.SLAM_BRACE_M_S - 0.5


# Whether a body of `body_radius` at `self_pos` travelling at `velocity_xz`
# would crash into the boards unless it braked now. His stop (`stop_decel`,
# m/s², his build's) sheds speed along his travel, so his speed into the boards
# falls with it in proportion; it is too late once the travel speed it must
# shed to meet them at ARRIVAL_SPEED_M_S no longer fits in the room before
# them, less `margin`.
static func crashes(self_pos: Vector3, velocity_xz: Vector2, body_radius: float,
		margin: float, stop_decel: float = GameRules.DEFAULT_SKATER_STOP_DECEL_M_S2) -> bool:
	var speed: float = velocity_xz.length()
	if speed <= ARRIVAL_SPEED_M_S:
		return false
	var p := Vector2(self_pos.x, self_pos.z)
	# No board within the longest stop he could need, any way he heads: the ray
	# meets none sooner (the carry rollout reads this every step of every move).
	if GameRules.distance_to_rink_inner(p) - body_radius >= margin \
			+ (speed * speed - ARRIVAL_SPEED_M_S * ARRIVAL_SPEED_M_S) / (2.0 * stop_decel):
		return false
	var dir: Vector2 = velocity_xz / speed
	var room: float = GameRules.ray_to_rink_inner(p, dir, body_radius)
	if is_inf(room):
		return false
	var into: float = velocity_xz.dot(BoardCheckRules.outward_at(p + dir * room))
	if into <= ARRIVAL_SPEED_M_S:
		return false
	var braced: float = speed * ARRIVAL_SPEED_M_S / into
	return speed * speed - braced * braced > 2.0 * stop_decel * maxf(room - margin, 0.0)


# Whether a body in `states` (peer id → SkaterNetworkState, `self_id` skipped)
# stands on the path of a body of `body_radius` at `self_pos` travelling at
# `velocity_xz`, short of the boards it heads at: the man he meets first, so the
# boards are not his to crash into. Bodies are taken at the league radius.
static func man_in_the_way(self_pos: Vector3, velocity_xz: Vector2, body_radius: float,
		states: Dictionary, self_id: int) -> bool:
	var speed: float = velocity_xz.length()
	if speed < 0.001:
		return false
	var dir: Vector2 = velocity_xz / speed
	var p := Vector2(self_pos.x, self_pos.z)
	var room: float = GameRules.ray_to_rink_inner(p, dir, body_radius)
	var clear: float = body_radius + AISkaterCaps.LEAGUE_BODY_RADIUS_M
	for pid: int in states:
		if pid == self_id:
			continue
		var st: SkaterNetworkState = states[pid]
		var to := Vector2(st.position.x - p.x, st.position.z - p.y)
		var along: float = to.dot(dir)
		if along > 0.0 and along < room + clear and absf(to.cross(dir)) < clear:
			return true
	return false

