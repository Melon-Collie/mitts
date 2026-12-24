class_name AIDrawRead

# Is the faceoff still being fought over? From the drop until one side has the
# puck to itself, or it has left the dot, a stick on it is a touch and not
# possession: the shape that possession calls for sends the back pair up the ice
# from a line where both teams stand level. TeamBrain keeps the back line home
# while this is `live` (Scripts/domain/ai/CLAUDE.md → "A draw is nobody's puck
# until somebody has it").

# The puck has left the scramble this far from its dot: two circles out, past
# every man who lined up on one.
const LEFT_THE_DOT_M: float = 9.1
# A carrier has it to himself once he has been free (AIForecheckRead.
# carrier_pressured, for either side) long enough to get his first play away.
const WON_AFTER_S: float = AIForecheckRead.CARRIER_READ_S \
		+ AIBotMechanics.BOT_WRISTER_LOOKAHEAD_S

var live: bool = false
# The dot (x, z) it was dropped on.
var dot: Vector2 = Vector2.ZERO

var _held_by: int = -1
var _free_s: float = 0.0


func update(delta: float, snapshot: WorldSnapshot, team_id_by_peer: Dictionary,
		caps_by_peer: Dictionary) -> void:
	if snapshot.draw_on:
		live = true
		dot = snapshot.draw_dot
		_held_by = -1
		_free_s = 0.0
		return
	if not live or snapshot.puck_state == null:
		return
	var puck: Vector3 = snapshot.puck_state.position
	if Vector2(puck.x, puck.z).distance_squared_to(dot) \
			> LEFT_THE_DOT_M * LEFT_THE_DOT_M:
		live = false
		return
	var carrier: int = snapshot.puck_state.carrier_peer_id
	var team: int = team_id_by_peer.get(carrier, -1)
	if carrier != _held_by or team == -1 or AIForecheckRead.carrier_pressured(
			snapshot, 1 - team, team_id_by_peer, caps_by_peer):
		_held_by = carrier
		_free_s = 0.0
		return
	_free_s += delta
	live = _free_s < WON_AFTER_S


# The shape for `state` (AIPossessionState.State) while the draw is live. Off a
# draw outside both zones: the loose-puck shape while the puck is loose or ours,
# and the set shape on theirs, never a forecheck.
func shape(state: int, their_carrier: bool) -> int:
	if not live or absf(dot.y) > GameRules.BLUE_LINE_Z:
		return state
	if their_carrier:
		return AIPossessionState.State.TRANS_DEFENSE \
				if state == AIPossessionState.State.FORECHECK else state
	match state:
		AIPossessionState.State.DZONE, AIPossessionState.State.BREAKOUT:
			return state
		_:
			return AIPossessionState.State.NEUTRAL
