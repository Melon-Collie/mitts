extends GutTest

# The job each human is shown on defence (AIDefensiveDuty), read off a real
# TeamBrain: who he is on, when the puck is his, where his post is, and how a
# ping moves it. Peers 100/110/120 are ours (team 0, defending +z) and 200/210/
# 220 theirs.

const OUR_NET_Z: float = GameRules.GOAL_LINE_Z
const ME: int = 110
const Kind := AIDefensiveDuty.Kind
const TEAM_BY_PEER: Dictionary = {100: 0, 110: 0, 120: 0, 200: 1, 210: 1, 220: 1}

var _brain: TeamBrain = null
var _carrier: int = 200
var _at: Dictionary[int, Vector3] = {}


func before_each() -> void:
	_brain = TeamBrain.new(0, TEAM_BY_PEER.duplicate())
	_carrier = 200
	_at = {
		100: Vector3(9.0, 0.0, 22.0), 110: Vector3(-3.0, 0.0, 22.0), 120: Vector3(2.0, 0.0, 20.0),
		200: Vector3(10.0, 0.0, 21.0), 210: Vector3(-4.0, 0.0, 19.0), 220: Vector3(2.0, 0.0, 17.0),
	}


func _tick() -> void:
	var snap := WorldSnapshot.new()
	for pid: int in _at:
		var s := SkaterNetworkState.new()
		s.position = _at[pid]
		snap.skater_states[pid] = s
	snap.puck_state = PuckNetworkState.new()
	snap.puck_state.carrier_peer_id = _carrier
	snap.puck_state.position = _at.get(_carrier, Vector3(10.0, 0.0, 21.0))
	_brain.force_retick()
	_brain.tick(0.001, snap)


func _on(peer_id: int) -> Array:
	var duty: AIDefensiveDuty = _brain.orders.duties.get(peer_id)
	return [duty.kind, duty.man_peer] if duty != null else []


func test_everyone_has_a_man_in_our_zone() -> void:
	_tick()
	assert_eq(_brain.state, AIPossessionState.State.DZONE)
	assert_eq(_on(100), [Kind.MAN, 200], "the carrier, for the man on him")
	assert_eq(_on(110), [Kind.MAN, 210])
	assert_eq(_on(120), [Kind.MAN, 220])


func test_the_man_shown_is_the_one_the_bots_play_round() -> void:
	_tick()
	for pid: int in _brain.threat_assignments:
		assert_eq(_on(pid), [Kind.MAN, _brain.threat_assignments[pid]])


func test_nobody_is_guided_while_we_have_the_puck() -> void:
	_carrier = 100
	_tick()
	assert_eq(_brain.orders.duties, {} as Dictionary[int, AIDefensiveDuty])


func test_the_loose_puck_is_a_job() -> void:
	_tick()
	_carrier = -1
	_tick()
	var kinds: Array = []
	for pid: int in [100, 110, 120]:
		kinds.append(_on(pid)[0])
	assert_eq(kinds.count(Kind.PUCK), 1, "one of them goes to it; got %s" % str(kinds))


func test_cover_him_moves_the_arrow_of_whoever_is_told() -> void:
	_brain.apply_ping(PingRules.Type.COVER_HIM, 100, 220, ME)
	_tick()
	assert_eq(_on(ME), [Kind.MAN, 220])
	assert_eq(_on(120), [Kind.MAN, 210], "and nobody is sent to the same man")


func test_ive_got_him_makes_him_mine_and_theirs_the_man_i_left() -> void:
	_brain.apply_ping(PingRules.Type.CLAIM_HIM, ME, 220, ME)
	_tick()
	assert_eq(_on(ME), [Kind.MAN, 220])
	assert_eq(_on(120), [Kind.MAN, 210])


func test_claiming_the_carrier_sends_the_man_on_him_to_mine() -> void:
	_tick()
	_brain.apply_ping(PingRules.Type.CLAIM_HIM, ME, 200, ME)
	_tick()
	assert_eq(_on(ME), [Kind.MAN, 200])
	assert_eq(_on(100), [Kind.MAN, 210], "got %s" % str(_brain.threat_assignments))


func test_a_switch_trades_the_two_men() -> void:
	_tick()
	_brain.apply_ping(PingRules.Type.SWITCH, ME, 120, 120)
	_tick()
	assert_eq(_on(ME), [Kind.MAN, 220])
	assert_eq(_on(120), [Kind.MAN, 210])


func test_a_switch_with_the_man_on_the_puck() -> void:
	_tick()
	_brain.apply_ping(PingRules.Type.SWITCH, ME, 100, 100)
	_tick()
	assert_eq(_on(ME), [Kind.MAN, 200])
	assert_eq(_on(100), [Kind.MAN, 210])


# Our attack up the far end: a man called back has a post to go to until he is
# there, and the rest keep attacking.
func test_get_back_is_a_post_on_our_side_until_he_is_there() -> void:
	_carrier = 100
	_at = {100: Vector3(0, 0, -20), 110: Vector3(-5, 0, -18), 120: Vector3(5, 0, -18),
			200: Vector3(0, 0, -24), 210: Vector3(-4, 0, -22), 220: Vector3(4, 0, -22)}
	_brain.apply_ping(PingRules.Type.GET_BACK, 100, ME, ME)
	_tick()
	assert_true(_brain.ping_move_target(ME).is_finite())
	assert_gt(_brain.ping_move_target(ME).z, _at[ME].z, "toward our net")
	assert_eq(_on(ME)[0], Kind.POST)
	assert_false(_brain.ping_move_target(120).is_finite())
	_at[ME] = _brain.ping_move_target(ME)
	_tick()
	assert_false(_brain.ping_move_target(ME).is_finite(), "he is back")


func test_a_team_called_back_does_not_forecheck() -> void:
	_at = {100: Vector3(8, 0, -26), 110: Vector3(0, 0, -16), 120: Vector3(5, 0, -12),
			200: Vector3(9, 0, -28), 210: Vector3(-9, 0, -20), 220: Vector3(0, 0, -20)}
	_tick()
	assert_eq(_brain.state, AIPossessionState.State.FORECHECK, "fixture sanity")
	_brain.apply_ping(PingRules.Type.GET_BACK, 100, -1, -1)
	_tick()
	assert_eq(_brain.state, AIPossessionState.State.TRANS_DEFENSE)


func test_a_bot_is_told_nothing() -> void:
	_brain._bot_peers = {ME: true}
	_tick()
	assert_false(_brain.orders.duties.has(ME))
	assert_true(_brain.orders.duties.has(120))


# ── Where a job is on the ice ────────────────────────────────────────────────

func test_a_man_is_played_from_the_goal_side() -> void:
	var man := Vector3(4.0, 0.0, 10.0)
	var spot: Vector3 = AIDefensiveDuty.on_man(200).spot(man, Vector3.ZERO, OUR_NET_Z)
	var net := Vector3(0.0, 0.0, OUR_NET_Z)
	assert_lt(spot.distance_to(net), man.distance_to(net))
	assert_lt(spot.distance_to(man), 4.0, "and close to him")


func test_a_small_slide_of_a_post_is_the_same_job() -> void:
	var a: AIDefensiveDuty = AIDefensiveDuty.at_post(Vector3(1.0, 0.0, 2.0))
	assert_false(a.differs(AIDefensiveDuty.at_post(Vector3(1.2, 0.0, 2.0)), 0.75))
	assert_true(a.differs(AIDefensiveDuty.at_post(Vector3(3.0, 0.0, 2.0)), 0.75))
	assert_true(a.differs(AIDefensiveDuty.on_man(200), 0.75))
	assert_true(a.differs(null, 0.75))


# Every role a defending state elects has somewhere to be.
func test_every_defending_role_has_a_post() -> void:
	for team_size: int in [3, 5]:
		for state: int in [AIPossessionState.State.DZONE, AIPossessionState.State.TRANS_DEFENSE,
				AIPossessionState.State.FORECHECK]:
			var slots: Array = [AIRoleSlots.Slot.BACK_MID, AIRoleSlots.Slot.F2_NET,
					AIRoleSlots.Slot.F3_HIGH]
			if state == AIPossessionState.State.DZONE:
				slots = [AIRoleSlots.Slot.MARK, AIRoleSlots.Slot.ZONE_C]
			elif state == AIPossessionState.State.TRANS_DEFENSE:
				slots = [AIRoleSlots.Slot.BACK_STRONG, AIRoleSlots.Slot.BACK_MID]
			elif team_size == 5:
				slots = AIRolePosts5.specs_for_state(state, OUR_NET_Z, 1.0,
						Vector3(5.0, 0.0, -20.0), 0).map(
						func(spec: AIRoleSlots5.SlotSpec) -> int: return spec.slot)
			else:
				slots = [AIRoleSlots.Slot.F2_NET, AIRoleSlots.Slot.F3_HIGH]
			for slot: int in slots:
				assert_true(AIDefensiveDuty.post_of(slot, state, OUR_NET_Z, 1.0,
						Vector3(5.0, 0.0, -20.0), team_size, TeamStrategyView.new()).is_finite(),
						"%d in state %d at %d a side" % [slot, state, team_size])
