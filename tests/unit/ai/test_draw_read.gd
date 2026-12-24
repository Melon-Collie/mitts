extends GutTest

# AIDrawRead — while a faceoff is still being fought over, and the shape a brain
# keeps until it is won.

const US: int = 1
const THEM: int = 2
const TEAMS: Dictionary = {US: 0, THEM: 1}
const TICK_S: float = 1.0 / 90.0
const NEUTRAL_DOT := Vector2(-6.7, 6.0)
const END_DOT := Vector2(6.7, -21.0)


# Our man on the dot, theirs `apart_m` off him, the puck on `carrier`'s stick or
# loose at the dot.
func _snapshot(dot: Vector2, carrier: int, apart_m: float) -> WorldSnapshot:
	var snap := WorldSnapshot.new()
	snap.draw_dot = dot
	var at := Vector3(dot.x, 0.0, dot.y)
	for pid: int in TEAMS:
		var s := SkaterNetworkState.new()
		s.position = at + (Vector3(0.0, 0.0, -apart_m) if pid == THEM else Vector3.ZERO)
		snap.skater_states[pid] = s
	snap.puck_state = PuckNetworkState.new()
	snap.puck_state.carrier_peer_id = carrier
	snap.puck_state.position = at
	return snap


func _dropped(dot: Vector2) -> AIDrawRead:
	var draw := AIDrawRead.new()
	var snap: WorldSnapshot = _snapshot(dot, -1, 2.0)
	snap.draw_on = true
	draw.update(TICK_S, snap, TEAMS, {})
	return draw


func _run(draw: AIDrawRead, snap: WorldSnapshot, seconds: float) -> void:
	for _i: int in ceili(seconds / TICK_S):
		draw.update(TICK_S, snap, TEAMS, {})


func test_a_loose_puck_at_the_dot_is_nobodys() -> void:
	var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
	_run(draw, _snapshot(NEUTRAL_DOT, -1, 2.0), 3.0)
	assert_true(draw.live)
	assert_eq(draw.dot, NEUTRAL_DOT)


func test_a_touch_under_a_check_does_not_win_it() -> void:
	var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
	_run(draw, _snapshot(NEUTRAL_DOT, US, 1.5), 3.0)
	assert_true(draw.live)


func test_a_carrier_left_alone_long_enough_has_won_it() -> void:
	for carrier: int in [US, THEM]:
		var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
		var snap: WorldSnapshot = _snapshot(NEUTRAL_DOT, carrier, 12.0)
		_run(draw, snap, AIDrawRead.WON_AFTER_S * 0.5)
		assert_true(draw.live, "not yet")
		_run(draw, snap, AIDrawRead.WON_AFTER_S)
		assert_false(draw.live, "peer %d has it" % carrier)


func test_a_puck_gone_from_the_dot_ends_it() -> void:
	var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
	var snap: WorldSnapshot = _snapshot(NEUTRAL_DOT, -1, 2.0)
	snap.puck_state.position.z -= AIDrawRead.LEFT_THE_DOT_M + 0.1
	_run(draw, snap, TICK_S)
	assert_false(draw.live)


func test_a_settled_draw_stays_settled_until_the_next_one() -> void:
	var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
	_run(draw, _snapshot(NEUTRAL_DOT, US, 12.0), AIDrawRead.WON_AFTER_S * 2.0)
	_run(draw, _snapshot(NEUTRAL_DOT, -1, 2.0), 1.0)
	assert_false(draw.live)


func test_neither_a_touch_of_ours_nor_of_theirs_sends_the_neutral_shape_up_ice() -> void:
	var draw: AIDrawRead = _dropped(NEUTRAL_DOT)
	assert_eq(draw.shape(AIPossessionState.State.TRANS_OFFENSE, false),
			AIPossessionState.State.NEUTRAL)
	assert_eq(draw.shape(AIPossessionState.State.FORECHECK, true),
			AIPossessionState.State.TRANS_DEFENSE)
	assert_eq(draw.shape(AIPossessionState.State.DZONE, true),
			AIPossessionState.State.DZONE)


func test_an_end_zone_draw_keeps_its_zones_shape() -> void:
	var draw: AIDrawRead = _dropped(END_DOT)
	assert_eq(draw.shape(AIPossessionState.State.OZONE, false),
			AIPossessionState.State.OZONE)
