class_name AIZoneHybrid
extends RefCounted

# Who has whom in even-strength 5v5 D-zone coverage: a zone while the puck is
# low, man to man while it is high, and a defenseman with the net front in both
# (Scripts/domain/ai/CLAUDE.md → "Zone low, man high"). TeamBrain holds one,
# fills the fields below each brain tick and reads match_men; the state that
# outlives a tick is `man_mode`.

# The puck above the tops of the circles is high; it is low again at the dots.
# Between them the mode stands, so a puck worked round the middle does not flip it.
const HIGH_DEPTH_M: float = AIZoneCoverage.HOUSE_TOP_DEPTH_M
const LOW_DEPTH_M: float = GameRules.GOAL_LINE_Z - GameRules.ICING_FACEOFF_DOT_Z

# A D's stand at his post with the puck behind the net: outside the crease, the
# post itself under his stick.
const POST_U_M: float = 2.0
const POST_DEPTH_M: float = AIStationSearch.GOAL_LINE_BUFFER_M

# How square to the end boards a carrier behind the net faces with his back
# turned on the play: within 60° of them.
const BACK_TURNED_DOT: float = 0.5

var man_mode: bool = false
# Man to man wherever the puck is, the net included (AITeamTactics.DZone.MAN_TO_MAN):
# nobody keeps the net front, and nobody has ice of his own.
var always_man: bool = false
# The D with the net front, -1 with neither D free of the puck.
var net_keeper: int = -1

var strong_x: float = 1.0
var own_goal_z: float = GameRules.GOAL_LINE_Z
var defenders: Array[int] = []
var defender_pos: Dictionary = {}
var defender_vel: Dictionary = {}
var defender_caps: Dictionary = {}
# The zone role each defender covers as: his own, or ZONE_D_WEAK for the D with
# the net.
var slot_by_def: Dictionary = {}
var men: Array[int] = []
var man_pos: Dictionary = {}
var man_value: Dictionary = {}
var man_danger: Dictionary = {}


# The opponent the body on the puck has, once he gives it up his man again.
var _owned_man: int = -1


# Reads the mode off the puck. Coverage starts as a zone: off a rush the net and
# the puck are filled before anybody is locked on.
func read(in_coverage: bool, snapshot: WorldSnapshot, goal_z: float, strong: float) -> void:
	own_goal_z = goal_z
	strong_x = strong
	if not in_coverage or snapshot == null or snapshot.puck_state == null:
		man_mode = false
		_owned_man = -1
		return
	var depth: float = AIZoneCoverage.depth_of(own_goal_z, snapshot.puck_state.position)
	if always_man or depth > HIGH_DEPTH_M:
		man_mode = true
	elif depth < LOW_DEPTH_M:
		man_mode = false


func set_bodies(peers: Array[int], pos: Dictionary, vel: Dictionary, caps: Dictionary) -> void:
	defenders = peers
	defender_pos = pos
	defender_vel = vel
	defender_caps = caps


func set_men(peers: Array[int], pos: Dictionary, value: Dictionary, danger: Dictionary) -> void:
	men = peers
	man_pos = pos
	man_value = value
	man_danger = danger


# Gives the net front to a defenseman not on the puck: the weak D, or the strong
# D while his partner is.
func elect_net_keeper() -> void:
	net_keeper = -1
	if always_man:
		return
	for pid: int in slot_by_def:
		if slot_by_def[pid] == AIRoleSlots.Slot.ZONE_D_WEAK:
			net_keeper = pid
			return
		if slot_by_def[pid] == AIRoleSlots.Slot.ZONE_D_STRONG:
			net_keeper = pid
	if net_keeper != -1:
		slot_by_def[net_keeper] = AIRoleSlots.Slot.ZONE_D_WEAK


# The zone body who has the opposing carrier, of `peers`, -1 for the area rule
# (AIZoneCoverage.pressure_owner). Man to man he is whose man took the puck, or
# who had him already, unless beaten. In the zone, whoever is on him
# (AIZoneCoverage.on_carrier); but up the strong wall the strong D rides him only
# while he is under his stick, and from there the centre has him, the strong
# winger staying on the point. Behind the net it is the strong D's to play from his post.
func carrier_owner(snapshot: WorldSnapshot, team_id: int, team_id_by_peer: Dictionary,
		slots: Dictionary, peers: Array[int], prev: Dictionary, prev_owner: int) -> int:
	if snapshot == null or snapshot.puck_state == null:
		return -1
	var carrier: int = snapshot.puck_state.carrier_peer_id
	var cs: SkaterNetworkState = snapshot.skater_states.get(carrier)
	if cs == null or team_id_by_peer.get(carrier, team_id) == team_id \
			or (not always_man and behind_the_net(own_goal_z, snapshot.puck_state.position)):
		return -1
	if man_mode:
		for pid: int in peers:
			var has_him: bool = prev.get(pid, -1) == carrier \
					or (pid == prev_owner and _owned_man == carrier)
			if has_him and snapshot.skater_states.has(pid) and not beaten(
					snapshot.skater_states[pid].position, cs.position, own_goal_z):
				return pid
	elif AIZoneCoverage.depth_of(own_goal_z, snapshot.puck_state.position) \
			>= AIZoneCoverage.LOW_ZONE_DEPTH_M \
			and AIZoneCoverage.pressure_owner(strong_x, own_goal_z, snapshot.puck_state.position) \
					== AIRoleSlots.Slot.ZONE_W_STRONG:
		return _up_the_wall_owner(snapshot, cs, slots, peers)
	var on_him: int = AIZoneCoverage.on_carrier(snapshot, team_id, team_id_by_peer,
			strong_x, own_goal_z, slots, peers, prev_owner)
	if on_him != -1 or not always_man:
		return on_him
	# Man to man all over the zone he is somebody's by name, or he is nobody's
	# the moment he passes: the area rule's man takes him and keeps him.
	var area_slot: int = AIZoneCoverage.pressure_owner(strong_x, own_goal_z,
			snapshot.puck_state.position)
	for pid: int in peers:
		if slots.get(pid, AIRoleSlots.Slot.NONE) == area_slot:
			return pid
	return -1


# The nearest body with `carrier` under his stick, else the centre.
func _up_the_wall_owner(snapshot: WorldSnapshot, carrier: SkaterNetworkState,
		slots: Dictionary, peers: Array[int]) -> int:
	var centre: int = -1
	var best_pid: int = -1
	var best: float = AIBotMechanics.BLADE_REACH_M
	for pid: int in peers:
		if not snapshot.skater_states.has(pid):
			continue
		if slots.get(pid, AIRoleSlots.Slot.NONE) == AIRoleSlots.Slot.ZONE_C:
			centre = pid
		var dist: float = snapshot.skater_states[pid].position.distance_to(carrier.position)
		if dist < best or (dist == best and (best_pid == -1 or pid < best_pid)):
			best = dist
			best_pid = pid
	return best_pid if best_pid != -1 else centre


# Man to man, the body who had a carrier has him still after his pass: names him
# in `assigned`, last tick's matching, unless somebody has him.
func keep_the_passer(snapshot: WorldSnapshot, assigned: Dictionary, prev_owner: int,
		owner: int) -> void:
	var carrier: int = snapshot.puck_state.carrier_peer_id \
			if snapshot != null and snapshot.puck_state != null else -1
	if man_mode and prev_owner != -1 and prev_owner != owner and _owned_man != -1 \
			and _owned_man != carrier and not assigned.values().has(_owned_man):
		assigned[prev_owner] = _owned_man
	if carrier != -1:
		_owned_man = carrier if owner != -1 else -1


# Adds to `kept` (peer → label) the weak D's label while his partner cannot
# take the net from him (partner_has_the_net).
func keep_the_net(snapshot: WorldSnapshot, slots: Dictionary, kept: Dictionary) -> void:
	if always_man:
		return
	var weak: int = -1
	var strong: SkaterNetworkState = null
	for pid: int in slots:
		if slots[pid] == AIRoleSlots.Slot.ZONE_D_WEAK:
			weak = pid
		elif slots[pid] == AIRoleSlots.Slot.ZONE_D_STRONG:
			strong = snapshot.skater_states.get(pid)
	if weak == -1 or strong == null:
		return
	var net_front: Vector3 = AIZoneCoverage.anchor_of(AIRoleSlots.Slot.ZONE_D_WEAK, strong_x,
			own_goal_z, snapshot.puck_state.position)
	if not partner_has_the_net(strong, snapshot.puck_state.position,
			snapshot.puck_state.velocity, net_front):
		kept[weak] = AIRoleSlots.Slot.ZONE_D_WEAK


# Whether the partner of a D with the net can be on it before the puck: until
# he can, the one there does not leave it.
static func partner_has_the_net(partner: SkaterNetworkState, puck_pos: Vector3,
		puck_vel: Vector3, net_front: Vector3) -> bool:
	return AIArrival.time_to_arrive(partner.position, net_front, partner.velocity) \
			<= AIArrival.time_to_arrive(puck_pos, net_front, puck_vel)


# ── Who may take whom ────────────────────────────────────────────────────────

# Whether zone role `slot` may take a man at `at`. `held`: he has him already.
# `behind`: the man is behind every holder of the ice he is in
# (AIZoneCoverage.behind_every_holder), when he is anybody's. `on_puck_slot`'s
# ice is anybody's too.
func may_take(slot: int, on_puck_slot: int, at: Vector3, held: bool, behind: bool) -> bool:
	if always_man:
		return true
	var margin: float = AIZoneCoverage.AREA_RELEASE_MARGIN_M if held else 0.0
	var own: bool = _in(slot, at, margin)
	var anybodys: bool = behind or _in(on_puck_slot, at)
	match slot:
		AIRoleSlots.Slot.ZONE_D_WEAK:
			# In the box, or covered from it; or driving down the slot behind
			# everybody, whom he rides in to it.
			var our_net := Vector3(0.0, 0.0, own_goal_z)
			return own or _in(slot, AIThreatAssignment.cover_anchor(at, our_net), margin) \
					or (behind and _in(AIRoleSlots.Slot.ZONE_C, at))
		AIRoleSlots.Slot.ZONE_W_STRONG:
			# He has the point: nobody low, but the point man he followed there.
			return own or held or (anybodys and not _in(AIRoleSlots.Slot.ZONE_D_STRONG, at))
		AIRoleSlots.Slot.ZONE_W_WEAK:
			if man_mode:
				return own or anybodys
			# With the puck low he is in the high slot, and the weak point is
			# given up for it.
			return (own or anybodys or _in(AIRoleSlots.Slot.ZONE_C, at, margin)) \
					and AIZoneCoverage.depth_of(own_goal_z, at) < HIGH_DEPTH_M + margin
	return own or anybodys


func _in(slot: int, at: Vector3, margin: float = 0.0) -> bool:
	return AIZoneCoverage.in_area(slot, strong_x, own_goal_z, at, margin)


# ── The matching ─────────────────────────────────────────────────────────────

# Defender → man. `eligible`: defender → set of men (may_take); `prev`: last
# tick's. In man mode a defender keeps his man wherever he goes until he is
# beaten by him; only a man in the house left open breaks that, and then
# only for the defenders on men who are not.
func match_men(eligible: Dictionary, prev: Dictionary) -> Dictionary[int, int]:
	var allowed: Dictionary = eligible
	if man_mode:
		allowed = _locked_on(eligible, prev, false)
	var out: Dictionary[int, int] = _assign(allowed, prev)
	if man_mode and _house_man_open(out):
		allowed = _locked_on(eligible, prev, true)
		out = _assign(allowed, prev)
	if out.size() < men.size() and _send_the_free(allowed, out, prev):
		out = _assign(allowed, out)
	return out


func _assign(allowed: Dictionary, prev: Dictionary) -> Dictionary[int, int]:
	return AIThreatAssignment.assign(defenders, defender_pos, defender_vel, men, man_pos,
			man_value, Vector3(0.0, 0.0, own_goal_z), prev, defender_caps, man_danger, allowed)


# Whether a man in the house has nobody, or only a defender he has beaten.
func _house_man_open(out: Dictionary) -> bool:
	var covered: Dictionary = {}
	for d: int in out:
		if not beaten(defender_pos[d], man_pos[out[d]], own_goal_z):
			covered[out[d]] = true
	for m: int in men:
		if _in_the_house(m) and not covered.has(m):
			return true
	return false


func _in_the_house(m: int) -> bool:
	return man_danger.get(m, 0.0) >= AIThreatAssignment.NET_FRONT_DANGER_BAR


# `eligible` with every defender still on his man given him alone, and nobody
# else given him. The D with the net is never locked on: he keeps the net.
func _locked_on(eligible: Dictionary, prev: Dictionary, house_only: bool) -> Dictionary:
	var lock: Dictionary = {}
	for d: int in defenders:
		var had: int = prev.get(d, -1)
		if d != net_keeper and man_pos.has(had):
			lock[d] = had
	_trade_crossed(lock)
	for d: int in defenders:
		if lock.has(d) and ((house_only and not _in_the_house(lock[d]))
				or beaten(defender_pos[d], man_pos[lock[d]], own_goal_z)):
			lock.erase(d)
	var taken: Array = lock.values()
	var out: Dictionary = {}
	for d: int in defenders:
		var row: Dictionary = {-1: true}
		if lock.has(d):
			row[lock[d]] = true
		else:
			for m: int in eligible.get(d, {}):
				if not taken.has(m):
					row[m] = true
		out[d] = row
	return out


# Two men who crossed are handed across when each defender is nearer the other's.
func _trade_crossed(lock: Dictionary) -> void:
	for a: int in lock:
		for b: int in lock:
			if a < b and _nears(a, lock[b], lock[a]) and _nears(b, lock[a], lock[b]):
				var m: int = lock[a]
				lock[a] = lock[b]
				lock[b] = m


func _nears(d: int, to_man: int, than_man: int) -> bool:
	return _cover_s(d, to_man) < _cover_s(d, than_man) - AIThreatAssignment.HOUSE_HANDOFF_S


func _cover_s(d: int, m: int) -> float:
	var caps: AISkaterCaps = defender_caps.get(d)
	return AIArrival.time_to_arrive(defender_pos[d],
			AIThreatAssignment.cover_anchor(man_pos[m], Vector3(0.0, 0.0, own_goal_z)),
			defender_vel[d], caps.max_speed if caps != null else AIArrival.SKATER_REF_SPEED_M_S)


# Whether a defender at `at` has lost a man at `man`: further from our net than
# him, and out of a cover envelope of him.
static func beaten(at: Vector3, man: Vector3, goal_z: float) -> bool:
	var net := Vector3(0.0, 0.0, goal_z)
	return at.distance_to(net) >= man.distance_to(net) \
			and at.distance_to(man) > AIRushRead.cover_envelope_m()


# With a man left to nobody, adds to `allowed` what each defender left with
# nobody can help with: the men out to a cover envelope past his own ice, whom
# he has under his stick from its edge. They include men already held, so a held
# man can be handed to him and his defender sent to the open one. Man to man he
# takes any man nobody has, wherever he is. The D with the net stays there.
# False when nothing was added.
func _send_the_free(allowed: Dictionary, assigned: Dictionary, prev: Dictionary) -> bool:
	var added: bool = false
	var covered: Array = assigned.values()
	for d: int in defenders:
		var slot: int = slot_by_def[d]
		if assigned.has(d) or slot == AIRoleSlots.Slot.ZONE_D_WEAK:
			continue
		for m: int in men:
			if man_mode:
				if not covered.has(m):
					allowed[d][m] = true
					added = true
				continue
			var reach: float = AIRushRead.cover_envelope_m()
			if prev.get(d, -1) == m:
				reach += AIZoneCoverage.AREA_RELEASE_MARGIN_M
			var row: Dictionary = allowed[d]
			if not row.has(m) and _in(slot, man_pos[m], reach) \
					and may_take(slot, slot, man_pos[m], false, true):
				row[m] = true
				added = true
	return added


# ── The puck behind our net ──────────────────────────────────────────────────

static func behind_the_net(goal_z: float, puck_pos: Vector3) -> bool:
	return AIZoneCoverage.depth_of(goal_z, puck_pos) < 0.0 \
			and absf(puck_pos.x) <= AIZoneCoverage.NET_FRONT_HALF_WIDTH_M


# A D's stand at the post on side `side_x` (±1).
static func post(side_x: float, goal_z: float) -> Vector3:
	return Vector3(side_x * POST_U_M, 0.0, goal_z - signf(goal_z) * POST_DEPTH_M)


# Whether the D at the post on side `side_x` goes at a carrier behind the net:
# with his back turned, or slow enough to be under a stick before he is out the
# far side. Otherwise chasing him round only takes the D off his post.
static func go_behind_after(ctx: RoleContext, carrier: SkaterNetworkState, side_x: float) -> bool:
	var goal_z: float = ctx.defending_goal_pos.z
	if carrier.facing.y * signf(goal_z) > BACK_TURNED_DOT:
		return true
	var pace_away: float = -side_x * carrier.velocity.x
	if pace_away <= 0.0:
		return true
	var out_s: float = (POST_U_M + side_x * carrier.position.x) / pace_away
	return AIArrival.reach_eta(ctx.self_pos, carrier.position, ctx.self_velocity,
			ctx.self_max_speed, ctx.self_max_accel, ctx.self_blade_reach) < out_s
