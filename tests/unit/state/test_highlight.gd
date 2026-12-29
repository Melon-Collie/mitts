extends GutTest

# Highlight — a save and a hit survive the replay event they are recorded as.

const _RECORDED_AT: float = 12.25


# As a file's reader has it: the funnel's own fields, through JSON.
func _through_json(h: Highlight) -> Highlight:
	var event: Dictionary = {"kind": Highlight.EVENT_KIND, "pos": [0.0, 0.0, 0.0], "speed": 0.0}
	event.merge(h.to_event(_RECORDED_AT))
	return Highlight.from_event(JSON.parse_string(JSON.stringify(event)) as Dictionary, _RECORDED_AT)


func test_a_save_round_trips() -> void:
	var back: Highlight = _through_json(Highlight.save(_RECORDED_AT, 1, 7, 0.321))
	assert_eq(back.type, Highlight.Type.SAVE)
	assert_eq(back.team_id, 1)
	assert_eq(back.on_peer, 7)
	assert_almost_eq(back.xg, 0.321, 0.0001)
	assert_almost_eq(back.ts, _RECORDED_AT, 0.0001)


func test_a_hit_round_trips_at_the_moment_of_contact() -> void:
	var back: Highlight = _through_json(Highlight.hit(12.0, 0, 3, 7, 8.25, true))
	assert_eq(back.type, Highlight.Type.HIT)
	assert_eq(back.team_id, 0)
	assert_eq(back.by_peer, 3)
	assert_eq(back.on_peer, 7)
	assert_almost_eq(back.force, 8.25, 0.0001)
	assert_true(back.flat)
	assert_almost_eq(back.ts, 12.0, 0.0001, "not when it was recorded")
	assert_almost_eq(back.from_ts, 12.0 - HighlightRules.HIT_BEFORE_S, 0.0001)


func test_any_other_event_is_no_highlight() -> void:
	assert_null(Highlight.from_event({"kind": "body_check", "type": "hit"}, 1.0))
	assert_null(Highlight.from_event({"kind": Highlight.EVENT_KIND, "type": "a_later_one"}, 1.0))
	assert_null(Highlight.from_event({}, 1.0))
