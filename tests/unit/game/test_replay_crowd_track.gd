extends GutTest

# ReplayCrowdTrack: which recorded events the crowd reacts to, and which are
# still playing out at a clock the viewer has just jumped to.


func _event(ts: float, kind: String) -> Dictionary:
	return {"host_ts": ts, "data": {"kind": kind}}


func test_the_crowd_reacts_to_goals_hits_horns_and_fights_only() -> void:
	for kind: String in ["goal", "body_check", "board_slam", "period_end", "game_over",
			"fight_start", "fight_end"]:
		assert_true(ReplayCrowdTrack.is_cue({"kind": kind}), kind)
	for kind: String in ["shot", "puck_boards", "player_joined", "penalties", ""]:
		assert_false(ReplayCrowdTrack.is_cue({"kind": kind}), kind)


func test_recent_holds_the_cues_inside_the_span_oldest_first() -> void:
	var events: Array[Dictionary] = [
		_event(1.0, "goal"),
		_event(9.0, "body_check"),
		_event(9.5, "shot"),
		_event(11.0, "goal"),
		_event(12.5, "goal"),
	]
	var found: Array[Dictionary] = ReplayCrowdTrack.recent(events, 12.0, 5.0)
	assert_eq(found.size(), 2, "the old goal, the shot and the goal still to come are out")
	assert_eq(float(found[0].host_ts), 9.0)
	assert_eq(float(found[1].host_ts), 11.0)


func test_a_cue_on_the_clock_counts() -> void:
	var events: Array[Dictionary] = [_event(4.0, "goal")]
	assert_eq(ReplayCrowdTrack.recent(events, 4.0, 5.0).size(), 1)
	assert_eq(ReplayCrowdTrack.recent(events, 3.99, 5.0).size(), 0)


func test_a_phase_edge_writes_the_events_a_seek_cannot_read_off_a_frame() -> void:
	var p := GamePhase.Phase
	assert_eq(ReplayCrowdTrack.phase_kinds(p.END_OF_PERIOD, false), ["period_end"])
	assert_eq(ReplayCrowdTrack.phase_kinds(p.GAME_OVER, false), ["game_over"])
	assert_eq(ReplayCrowdTrack.phase_kinds(p.FIGHT, false), ["fight_start"])
	assert_eq(ReplayCrowdTrack.phase_kinds(p.FIGHT, true), [], "a fight starts once")
	assert_eq(ReplayCrowdTrack.phase_kinds(p.PLAYING, true), ["fight_end"])
	assert_eq(ReplayCrowdTrack.phase_kinds(p.END_OF_PERIOD, true), ["fight_end", "period_end"])
	assert_eq(ReplayCrowdTrack.phase_kinds(p.PLAYING, false), [])


func test_a_fight_is_on_between_its_start_and_its_end() -> void:
	var events: Array[Dictionary] = [
		_event(2.0, "goal"), _event(5.0, "fight_start"), _event(9.0, "fight_end"),
	]
	assert_false(ReplayCrowdTrack.fighting_before(events, 5.0))
	assert_true(ReplayCrowdTrack.fighting_before(events, 5.1))
	assert_true(ReplayCrowdTrack.fighting_before(events, 9.0))
	assert_false(ReplayCrowdTrack.fighting_before(events, 9.1))
	assert_true(ReplayCrowdTrack.records_fights(events))
	assert_false(ReplayCrowdTrack.records_fights([_event(2.0, "goal")] as Array[Dictionary]))


func test_the_boards_contact_is_read_off_the_event_alone() -> void:
	assert_eq(ReplayCrowdTrack.board_contact({"kind": "board_slam", "pos": [1.0, 0.5, -2.0]}),
			Vector3(1.0, 0.5, -2.0))
	assert_eq(ReplayCrowdTrack.board_contact(
			{"kind": "body_check", "pos": [0, 0, 0], "board_contact": [3.0, 1.0, 4.0]}),
			Vector3(3.0, 1.0, 4.0))
	assert_eq(ReplayCrowdTrack.board_contact({"kind": "body_check", "pos": [0, 0, 0]}),
			BoardCheckRules.NONE, "a check in open ice, or one recorded without it")
	assert_eq(ReplayCrowdTrack.board_contact({"kind": "goal", "pos": [1, 1, 1]}),
			BoardCheckRules.NONE)


func test_the_replayer_takes_a_recorded_contact_over_the_posed_victim() -> void:
	var event: Dictionary = {
		"kind": "body_check", "victim_peer_id": 7, "hit_dir": [1.0, 0.0, 0.0],
		"board_contact": [3.0, 1.0, 4.0],
	}
	assert_eq(ReplayEventReplayer.board_contact(event, {}), Vector3(3.0, 1.0, 4.0))
