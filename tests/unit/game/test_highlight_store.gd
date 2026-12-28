extends GutTest

# HighlightStore — the match's goals, saves and hits as clips: what it keeps,
# what it drops, and the reels it makes of them.

# Where in a one-second clip its moment is.
const _MOMENT: float = 0.8

var _store: HighlightStore = null


func before_each() -> void:
	_store = HighlightStore.new()


func _clip(frame_count: int, start_ts: float = 0.0, end_ts: float = 1.0,
		period: int = 0) -> Dictionary:
	var frames: Array[PackedByteArray] = []
	var timestamps: Array[float] = []
	for i: int in frame_count:
		var data := PackedByteArray()
		data.resize(4)
		data.encode_u32(0, i)
		frames.append(data)
		timestamps.append(float(i) * 0.01)
	return {
		"frames": frames,
		"timestamps": timestamps,
		"start_ts": start_ts,
		"end_ts": end_ts,
		"period": period,
	}


func _goal(start_ts: float, period: int = 1) -> void:
	_store.add(_clip(2, start_ts, start_ts + 1.0, period), Highlight.goal(start_ts + _MOMENT, 0))


func _save(start_ts: float, xg: float, period: int = 1) -> void:
	_store.add(_clip(2, start_ts, start_ts + 1.0, period),
			Highlight.save(start_ts + _MOMENT, 0, 5, xg))


func _goals() -> Array[Dictionary]:
	return _store.reel().filter(func(clip: Dictionary) -> bool:
		return (clip.highlight as Highlight).type == Highlight.Type.GOAL)


func test_new_store_is_empty() -> void:
	assert_true(_store.is_empty())
	assert_eq(_store.size(), 0)


func test_add_appends_clip() -> void:
	_store.add(_clip(4), Highlight.goal(0.0, 0))
	assert_false(_store.is_empty())
	assert_eq(_store.size(), 1)


func test_add_preserves_order() -> void:
	_store.add(_clip(2, 1.0, 2.0), Highlight.goal(0.0, 0))
	_store.add(_clip(2, 3.0, 4.0), Highlight.goal(0.0, 0))
	var clips: Array[Dictionary] = _goals()
	assert_eq(clips.size(), 2)
	assert_eq(float(clips[0].start_ts), 1.0)
	assert_eq(float(clips[1].start_ts), 3.0)


func test_rejects_clip_with_too_few_frames() -> void:
	_store.add(_clip(1), Highlight.goal(0.0, 0))
	_store.add(_clip(0), Highlight.goal(0.0, 0))
	assert_eq(_store.size(), 0)


func test_clear_empties_store() -> void:
	_store.add(_clip(3), Highlight.goal(0.0, 0))
	_store.add(_clip(3), Highlight.goal(0.0, 0))
	_store.clear()
	assert_true(_store.is_empty())


func test_over_the_cap_the_lowest_ranked_goes_and_goals_last() -> void:
	var goals: int = HighlightStore.MAX_CLIPS - 2
	for i: int in goals:
		_goal(float(i) * 20.0)
	_save(1000.0, 0.3)
	_save(1100.0, 0.2)
	_goal(1200.0)
	assert_eq(_store.size(), HighlightStore.MAX_CLIPS)
	assert_eq(_goals().size(), goals + 1)
	assert_eq(_store.reel()[-2].start_ts, 1000.0, "the better save stayed")
	_goal(1300.0)
	_goal(1400.0)
	assert_eq(_goals().size(), HighlightStore.MAX_CLIPS)
	assert_eq(float(_goals()[0].start_ts), 20.0, "then the oldest goal went")


func test_a_reel_is_one_a_play_in_the_order_they_happened() -> void:
	_save(49.6, 0.9)
	_goal(50.0)
	_save(20.0, 0.4)
	var starts: Array = _store.reel().map(func(c: Dictionary) -> float: return c.start_ts)
	assert_eq(starts, [20.0, 50.0], "the save before the goal is the goal's play")
	assert_eq(_goals().size(), 1)


func test_an_intermission_shows_its_own_period() -> void:
	_goal(10.0, 1)
	_goal(30.0, 2)
	_save(50.0, 0.4, 3)
	assert_eq(_store.intermission_reel(1).size(), 1)
	assert_eq(float(_store.intermission_reel(2)[0].start_ts), 30.0)
	assert_eq(_store.intermission_reel(3).size(), 0, "one save is not a reel")


func test_it_finds_its_own_copy_of_the_plays_the_host_names() -> void:
	_save(10.0, 0.4)
	_save(10.6, 0.5)
	_goal(40.0)
	var goal: Highlight = _goals()[0].highlight
	var types := PackedByteArray([Highlight.Type.GOAL, Highlight.Type.SAVE, Highlight.Type.SAVE,
			Highlight.Type.HIT])
	# A goal stamped a little off, the second save, a save it never had, a hit.
	var times := PackedFloat64Array([goal.ts + 0.2, 10.6 + _MOMENT, 70.0, 10.0])
	var found: Array[Dictionary] = _store.matching(types, times)
	var starts: Array = found.map(func(c: Dictionary) -> float: return c.start_ts)
	assert_eq(starts, [40.0, 10.6])


func test_keeps_the_stinger_colors_for_the_clip_intro() -> void:
	var clip: Dictionary = _clip(2)
	clip.stinger_primary = Color.ORANGE
	clip.stinger_secondary = Color.NAVY_BLUE
	_store.add(clip, Highlight.goal(0.0, 0))
	var stored: Dictionary = _goals()[0]
	assert_eq(stored.stinger_primary, Color.ORANGE)
	assert_eq(stored.stinger_secondary, Color.NAVY_BLUE)


func test_keeps_what_the_cinematic_needs_to_air_the_goal_again() -> void:
	var clip: Dictionary = _clip(3)
	var events: Array[Dictionary] = [{"event": {"kind": "shot"}, "host_ts": 0.01}]
	clip.events = events
	clip.goal_ts = 0.02
	clip.defending_goal_z = 25.0
	_store.add(clip, Highlight.goal(0.0, 0))
	events.clear()
	var stored: Dictionary = _goals()[0]
	assert_eq((stored.events as Array).size(), 1, "a copy, not the replay's own list")
	assert_eq(float(stored.goal_ts), 0.02)
	assert_eq(float(stored.defending_goal_z), 25.0)


func test_stored_frames_survive_source_mutation() -> void:
	var clip: Dictionary = _clip(3)
	_store.add(clip, Highlight.goal(0.0, 0))
	# Mutating the source arrays after add() must not affect the stored copy.
	(clip.frames as Array).clear()
	(clip.timestamps as Array).clear()
	assert_eq((_goals()[0].frames as Array).size(), 3)
