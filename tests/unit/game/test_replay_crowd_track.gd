extends GutTest

# ReplayCrowdTrack: which recorded events the crowd reacts to, and which are
# still playing out at a clock the viewer has just jumped to.


func _event(ts: float, kind: String) -> Dictionary:
	return {"host_ts": ts, "data": {"kind": kind}}


func test_the_crowd_reacts_to_goals_checks_and_the_horn_only() -> void:
	for kind: String in ["goal", "body_check", "period_end"]:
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
