extends GutTest

# ReplayPenaltyTrack — the penalty ledger written into a recording and read
# back at any clock. The viewer has nothing else to go on: the ledger never
# rides the world state.

const TEAM_SIZE: int = 5


func _serving(peer_id: int, team_id: int, remaining: float) -> PenaltyLedger:
	var ledger := PenaltyLedger.new()
	ledger.from_wire([peer_id, team_id, PenaltyRules.Foul.BOARDING,
			PenaltyLedger.State.SERVING, roundi(remaining * 1000.0), -1])
	return ledger


# A snapshot as the file holds it: through JSON, where every number is a float.
func _snap(ts: float, ledger: PenaltyLedger, period: int, time_remaining: float) -> Dictionary:
	var data: Variant = JSON.parse_string(JSON.stringify(
			ReplayPenaltyTrack.event(ledger, period, time_remaining)))
	return {"host_ts": ts, "data": data}


func test_only_the_penalty_events_are_snapshots() -> void:
	var events: Array[Dictionary] = [
		{"host_ts": 1.0, "data": {"kind": "goal"}},
		_snap(2.0, _serving(7, 0, 120.0), 1, 300.0),
		{"host_ts": 3.0, "data": {"kind": "shot"}},
	]
	assert_eq(ReplayPenaltyTrack.snapshots(events).size(), 1)


func test_before_the_first_snapshot_nobody_is_called() -> void:
	var snaps: Array[Dictionary] = [_snap(10.0, _serving(7, 0, 120.0), 1, 300.0)]
	var ledger := _serving(9, 1, 50.0)
	ReplayPenaltyTrack.fill(ledger, snaps, 9.0, 1, 310.0)
	assert_true(ledger.is_empty())


func test_a_minor_runs_down_with_the_game_clock() -> void:
	var snaps: Array[Dictionary] = [_snap(10.0, _serving(7, 0, 120.0), 1, 300.0)]
	var ledger := PenaltyLedger.new()
	ReplayPenaltyTrack.fill(ledger, snaps, 60.0, 1, 255.0)
	assert_almost_eq(ledger.remaining_for(7), 75.0, 1e-3)
	assert_eq(ledger.strength(0, TEAM_SIZE), 4)
	assert_eq(ledger.strength(1, TEAM_SIZE), 5)


func test_a_stoppage_runs_no_time_off_it() -> void:
	var snaps: Array[Dictionary] = [_snap(10.0, _serving(7, 0, 120.0), 1, 300.0)]
	var ledger := PenaltyLedger.new()
	ReplayPenaltyTrack.fill(ledger, snaps, 40.0, 1, 300.0)
	assert_almost_eq(ledger.remaining_for(7), 120.0, 1e-3)


func test_the_newest_snapshot_before_the_clock_wins() -> void:
	var snaps: Array[Dictionary] = [
		_snap(10.0, _serving(7, 0, 120.0), 1, 300.0),
		_snap(50.0, PenaltyLedger.new(), 1, 260.0),
	]
	var ledger := PenaltyLedger.new()
	ReplayPenaltyTrack.fill(ledger, snaps, 49.0, 1, 261.0)
	assert_false(ledger.is_empty())
	ReplayPenaltyTrack.fill(ledger, snaps, 50.0, 1, 260.0)
	assert_true(ledger.is_empty(), "the goal that ended it")


func test_a_snapshot_from_an_earlier_period_is_shown_as_recorded() -> void:
	var snaps: Array[Dictionary] = [_snap(10.0, _serving(7, 0, 90.0), 1, 20.0)]
	var ledger := PenaltyLedger.new()
	ReplayPenaltyTrack.fill(ledger, snaps, 80.0, 2, 300.0)
	assert_almost_eq(ledger.remaining_for(7), 90.0, 1e-3)


func test_spans_cover_the_served_stretches_and_name_the_side_with_the_man() -> void:
	var delayed := PenaltyLedger.new()
	delayed.call_foul(7, 0, PenaltyRules.Foul.BOARDING)
	var snaps: Array[Dictionary] = [
		_snap(5.0, delayed, 1, 300.0),
		_snap(10.0, _serving(7, 0, 120.0), 1, 295.0),
		_snap(40.0, _serving(7, 0, 90.0), 1, 265.0),
		_snap(70.0, PenaltyLedger.new(), 1, 235.0),
		_snap(90.0, _serving(3, 1, 120.0), 1, 215.0),
	]
	var spans: Array[Dictionary] = ReplayPenaltyTrack.spans(snaps, TEAM_SIZE, 100.0)
	assert_eq(spans.size(), 2, "a delayed call is not yet a man short")
	assert_eq(spans[0], {"from": 10.0, "to": 70.0, "team": 1})
	assert_eq(spans[1], {"from": 90.0, "to": 100.0, "team": 0},
			"still served when the recording ends")
