class_name PingRules

# Smart-ping resolution — the pure decision table that turns "the player tapped
# the ping key with the cursor HERE, in THIS game situation" into a team message
# (resolve), the calls the held key's wheel offers in the same situation
# (wheel_call), and which teammate a call is addressed to (choose_addressee).
# Resolved client-side on the pinger's rendered world; bots obey host-side (see
# AIPingDirectives / TeamBrain).
#
# Stateless and engine-free: tests/unit/rules/test_ping_rules.gd.

enum Type {
	PASS_TO_ME,        # we have it: "Pass to me!"
	IM_OPEN,           # calling for it with no teammate on the puck: "I'm open!"
	SHOOT,             # the carrying teammate: "Shoot!"
	GET_PUCK,          # the loose puck (or a teammate while it's loose)
	GET_OPEN,          # an off-puck teammate while we possess
	DEFEND,            # an off-puck teammate while opponents possess
	PRESSURE_CARRIER,  # the opposing carrier: "Get him!"
	COVER_HIM,         # an off-puck opponent: "Cover him!"
	CLAIM_HIM,         # an opponent the pinger takes himself: "I've got him!"
	SWITCH,            # the pinger and a teammate trade men: "Switch!"
	HELP,              # the nearest teammate comes to the pinger's aid
	GET_BACK,          # a teammate, or all of them (no target): "Get back!"
	DUMP_IN,           # the carrying teammate, out of our zone
	GET_OUT,           # the carrying teammate, in our own zone
}

# The wheel's calls, clockwise from the top.
enum Wheel { PASS, SHOOT, COVER, SWITCH, HELP, GET_BACK, CLAIM, DUMP }

# The obeying bot's answer (see acknowledges).
const ACK_MESSAGE_KEY: String = "PING_ACK"
# "You: %s", for the player a call is addressed to.
const TO_YOU_KEY: String = "PING_TO_YOU"

# Translation keys indexed by Type. The domain hands back a key and the display
# seam localizes it, which also keeps the wire carrying only the enum int.
const _MESSAGE_KEYS: Array[String] = [
	"PING_PASS_TO_ME",
	"PING_IM_OPEN",
	"PING_SHOOT",
	"PING_GET_PUCK",
	"PING_GET_OPEN",
	"PING_PICK_HIM_UP",
	"PING_GET_HIM",
	"PING_COVER_HIM",
	"PING_CLAIM_HIM",
	"PING_SWITCH",
	"PING_HELP",
	"PING_GET_BACK",
	"PING_DUMP_IN",
	"PING_GET_OUT",
]

# How long each ping's directive stays live (seconds), indexed by Type. Tactical
# feel tunables: long enough for the order to play out, short enough that a
# stale one can't drag a bot out of the play.
const _DIRECTIVE_DURATION_S: Array[float] = [
	4.0,  # PASS_TO_ME
	4.0,  # IM_OPEN
	3.0,  # SHOOT
	4.0,  # GET_PUCK
	4.0,  # GET_OPEN
	5.0,  # DEFEND
	5.0,  # PRESSURE_CARRIER
	6.0,  # COVER_HIM
	8.0,  # CLAIM_HIM
	6.0,  # SWITCH
	4.0,  # HELP
	5.0,  # GET_BACK
	3.0,  # DUMP_IN
	3.0,  # GET_OUT
]

# What the wheel names a call it cannot make right now, indexed by Wheel.
const _WHEEL_DEFAULT: Array[int] = [
	Type.PASS_TO_ME, Type.SHOOT, Type.COVER_HIM, Type.SWITCH,
	Type.HELP, Type.GET_BACK, Type.CLAIM_HIM, Type.DUMP_IN,
]

# Cursor pick radius (m, XZ) around a skater / the loose puck. Wider than a
# body so the ping reads intent, not pixel precision, but narrow enough that
# open ice a stride away from anyone still resolves to a location ping.
const PICK_RADIUS_M: float = 2.0

# Minimum wall-clock between pings from one player (anti-spam; enforced
# client-side before sending and host-side at the RPC boundary).
const COOLDOWN_S: float = 1.5


# Resolved ping: what to send. `target_peer` is -1 for untargeted types (IM_OPEN,
# undirected GET_PUCK, a team-wide GET_BACK).
class Resolution:
	extends RefCounted
	var type: int = Type.IM_OPEN
	var target_peer: int = -1


# What a tap says. Null when it says nothing (the pinger has the puck himself).
#   cursor_pos        — the pinger's cursor projected to the ice plane
#   pinger_peer/team  — who pinged
#   skater_positions  — peer_id -> Vector3 (every live skater)
#   team_id_by_peer   — peer_id -> team_id
#   carrier_peer_id   — current puck carrier, -1 when loose
#   puck_pos          — puck world position
static func resolve(cursor_pos: Vector3, pinger_peer: int, pinger_team: int,
		skater_positions: Dictionary, team_id_by_peer: Dictionary,
		carrier_peer_id: int, puck_pos: Vector3) -> Resolution:
	var picked_peer: int = nearest(cursor_pos, skater_positions, PICK_RADIUS_M)
	# A LOOSE puck is its own pick target; a carried puck resolves through its
	# carrier's body instead.
	if carrier_peer_id == -1:
		var puck_d: float = _distance_xz(puck_pos, cursor_pos)
		if puck_d < PICK_RADIUS_M and (picked_peer == -1
				or puck_d < _distance_xz(skater_positions[picked_peer], cursor_pos)):
			return _make(Type.GET_PUCK, -1)

	var carrier_team: int = team_id_by_peer.get(carrier_peer_id, -1)
	if picked_peer == -1:
		# Open ice names nobody: the call the play itself asks for.
		if carrier_peer_id == -1:
			return _make(Type.GET_PUCK, -1)
		if carrier_team != pinger_team:
			return _make(Type.PRESSURE_CARRIER, carrier_peer_id)
		picked_peer = pinger_peer

	var teammate_carries: bool = carrier_peer_id != -1 \
			and carrier_peer_id != pinger_peer and carrier_team == pinger_team
	if picked_peer == pinger_peer:
		return _call_for_it(pinger_peer, carrier_peer_id, teammate_carries)
	if team_id_by_peer.get(picked_peer, -1) == pinger_team:
		if picked_peer == carrier_peer_id:
			return _make(Type.SHOOT, picked_peer)
		if carrier_peer_id == -1:
			return _make(Type.GET_PUCK, picked_peer)
		if carrier_peer_id == pinger_peer or teammate_carries:
			return _make(Type.GET_OPEN, picked_peer)
		return _make(Type.DEFEND, picked_peer)
	return _cover(picked_peer, carrier_peer_id)


# What `slice` (Wheel) of the held key's wheel says, null when it says nothing
# in this situation. Arguments are resolve's, the cursor being where it lay as
# the key went down: a call that names a man takes the nearest one it could mean
# at any range, since the slice has already said which kind of man that is.
static func wheel_call(slice: int, cursor_pos: Vector3, pinger_peer: int, pinger_team: int,
		skater_positions: Dictionary, team_id_by_peer: Dictionary,
		carrier_peer_id: int, puck_pos: Vector3) -> Resolution:
	var ours: bool = carrier_peer_id != -1 \
			and team_id_by_peer.get(carrier_peer_id, -1) == pinger_team
	var teammate_carries: bool = ours and carrier_peer_id != pinger_peer
	match slice:
		Wheel.PASS:
			return _call_for_it(pinger_peer, carrier_peer_id, teammate_carries)
		Wheel.SHOOT:
			return _make(Type.SHOOT, carrier_peer_id) if teammate_carries else null
		Wheel.DUMP:
			if not teammate_carries:
				return null
			var in_our_zone: bool = PlayerRules.own_goal_dir(pinger_team) * puck_pos.z > GameRules.BLUE_LINE_Z
			return _make(Type.GET_OUT if in_our_zone else Type.DUMP_IN, carrier_peer_id)
		Wheel.COVER, Wheel.CLAIM:
			if ours:
				return null
			var man: int = _nearest_of_team(cursor_pos, skater_positions, team_id_by_peer,
					1 - pinger_team, -1)
			if man == -1:
				return null
			return _make(Type.CLAIM_HIM, man) if slice == Wheel.CLAIM \
					else _cover(man, carrier_peer_id)
		Wheel.SWITCH:
			var mate: int = _nearest_of_team(cursor_pos, skater_positions, team_id_by_peer,
					pinger_team, pinger_peer)
			return _make(Type.SWITCH, mate) if mate != -1 and not ours else null
		Wheel.HELP:
			return _make(Type.HELP, pinger_peer)
		Wheel.GET_BACK:
			var told: int = nearest(cursor_pos, skater_positions, PICK_RADIUS_M)
			var a_mate: bool = told != pinger_peer \
					and team_id_by_peer.get(told, -1) == pinger_team
			return _make(Type.GET_BACK, told if a_mate else -1)
	return null


# What a slice is labelled with while it says nothing.
static func wheel_default_type(slice: int) -> int:
	return _WHEEL_DEFAULT[slice]


static func _call_for_it(pinger_peer: int, carrier_peer_id: int,
		teammate_carries: bool) -> Resolution:
	if carrier_peer_id == pinger_peer:
		return null
	return _make(Type.PASS_TO_ME if teammate_carries else Type.IM_OPEN, pinger_peer)


static func _cover(man: int, carrier_peer_id: int) -> Resolution:
	return _make(Type.PRESSURE_CARRIER if man == carrier_peer_id else Type.COVER_HIM, man)


# Which teammate a call is addressed to, or -1 for nobody in particular:
# PASS_TO_ME / IM_OPEN speak to whoever carries, GET_BACK without a target to
# everyone, and CLAIM_HIM is the pinger's own word. A call that names a teammate
# is his; one that names a man, the puck or the pinger goes to the nearest of
# `candidates` (teammates who can take it), never the carrier, who is playing
# the puck.
static func choose_addressee(type: int, target_peer: int, pinger_peer: int,
		carrier_peer_id: int, puck_pos: Vector3, candidates: Array[int],
		skater_positions: Dictionary) -> int:
	match type:
		Type.SHOOT, Type.GET_OPEN, Type.DEFEND, Type.SWITCH, Type.DUMP_IN, Type.GET_OUT, \
		Type.GET_BACK:
			return target_peer if candidates.has(target_peer) else -1
		Type.CLAIM_HIM:
			return pinger_peer
		Type.GET_PUCK:
			if candidates.has(target_peer):
				return target_peer
			return _nearest_candidate(puck_pos, candidates, skater_positions,
					pinger_peer, carrier_peer_id)
		Type.PRESSURE_CARRIER, Type.COVER_HIM, Type.HELP:
			return _nearest_candidate(skater_positions.get(target_peer, puck_pos), candidates,
					skater_positions, pinger_peer, carrier_peer_id)
	return -1


# Whether a call addressed to a HUMAN leaves the bots to their own reads: told to
# go to the puck he may not, and an order in his name would stand them off it.
static func leaves_bots_free(type: int) -> bool:
	return type == Type.GET_PUCK or type == Type.HELP


# Whether the bot a ping is addressed to answers it out loud. Only an order he
# will carry out: a shot or dump call is one the carrier's own read can still
# refuse, and an answer followed by no shot would be a lie.
static func acknowledges(type: int, bot_peer: int) -> bool:
	return bot_peer != -1 and type != Type.SHOOT and type != Type.DUMP_IN \
			and type != Type.GET_OUT


# The translation key for a ping type's bubble text; "" for an out-of-range
# type. Callers tr() the result at the display seam.
static func message_key_for(type: int) -> String:
	if type < 0 or type >= _MESSAGE_KEYS.size():
		return ""
	return _MESSAGE_KEYS[type]


static func directive_duration_s(type: int) -> float:
	if type < 0 or type >= _DIRECTIVE_DURATION_S.size():
		return 0.0
	return _DIRECTIVE_DURATION_S[type]


static func is_valid_type(type: int) -> bool:
	return type >= 0 and type < _MESSAGE_KEYS.size()


# Whether a ping off the wire can be shown and obeyed at all: a known type and a
# target that is nobody or one of `skater_positions`.
static func is_well_formed(type: int, target_peer: int, skater_positions: Dictionary) -> bool:
	return is_valid_type(type) and (target_peer == -1 or skater_positions.has(target_peer))


# The skater nearest `at` within `within_m`, -1 when nobody is.
static func nearest(at: Vector3, skater_positions: Dictionary, within_m: float) -> int:
	var best_pid: int = -1
	var best: float = within_m
	for pid: int in skater_positions:
		var d: float = _distance_xz(skater_positions[pid], at)
		if d < best:
			best = d
			best_pid = pid
	return best_pid


static func _make(type: int, target_peer: int) -> Resolution:
	var r := Resolution.new()
	r.type = type
	r.target_peer = target_peer
	return r


static func _distance_xz(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func _nearest_of_team(at: Vector3, skater_positions: Dictionary,
		team_id_by_peer: Dictionary, team_id: int, except: int) -> int:
	var peers: Array[int] = []
	for pid: int in skater_positions:
		if team_id_by_peer.get(pid, -1) == team_id:
			peers.append(pid)
	return _nearest_candidate(at, peers, skater_positions, except, -1)


static func _nearest_candidate(to_pos: Vector3, candidates: Array[int],
		skater_positions: Dictionary, pinger_peer: int, carrier_peer_id: int) -> int:
	var best_pid: int = -1
	var best: float = INF
	for pid: int in candidates:
		if pid == pinger_peer or pid == carrier_peer_id or not skater_positions.has(pid):
			continue
		var d: float = _distance_xz(skater_positions[pid], to_pos)
		if d < best or (d == best and pid < best_pid):
			best = d
			best_pid = pid
	return best_pid
