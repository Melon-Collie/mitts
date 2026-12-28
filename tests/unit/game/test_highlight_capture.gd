extends GutTest

# HighlightCapture — a save or hit cut out of the recorder once its tail has
# played, or as play stops, and never across a stoppage.

const _RATE: float = 1.0 / Constants.STATE_RATE

var _recorder: ReplayRecorder = null
var _store: HighlightStore = null
var _capture: HighlightCapture = null
var _clock: float = 100.0


func before_each() -> void:
	_clock = 100.0
	_recorder = ReplayRecorder.new()
	_recorder.setup()
	_store = HighlightStore.new()
	_capture = HighlightCapture.new()
	_capture.setup(_recorder, _store)


# A world state of no skaters and no goalies, in `phase`.
func _frame(phase: GamePhase.Phase) -> PackedByteArray:
	var data := PackedByteArray()
	data.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE + 1
			+ WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	data.encode_u8(data.size() - WorldStateCodec.GAME_STATE_BLOCK_SIZE + 2, phase)
	return data


func _run(seconds: float, phase: GamePhase.Phase = GamePhase.Phase.PLAYING) -> void:
	for i: int in roundi(seconds / _RATE):
		_clock += _RATE
		_recorder.record_frame(_frame(phase), _clock)
		_capture.tick(phase)


func _save_now() -> Highlight:
	var h: Highlight = Highlight.save(_clock, 0, 7, 0.5)
	_capture.watch(h, {"period": 2, "by_name": "WALL", "on_name": "SOMEONE"})
	return h


func test_it_waits_for_the_tail_then_keeps_the_whole_stretch() -> void:
	_run(10.0)
	var h: Highlight = _save_now()
	var at: float = h.ts
	_run(HighlightRules.SAVE_AFTER_S - 0.1)
	assert_true(_store.is_empty())
	_run(0.2)
	assert_eq(_store.size(), 1)
	var clip: Dictionary = _store.reel()[0]
	assert_almost_eq(float(clip.start_ts), at - HighlightRules.SAVE_BEFORE_S, 0.05)
	assert_almost_eq(float(clip.end_ts), at + HighlightRules.SAVE_AFTER_S, 0.05)
	assert_eq(clip.period, 2)
	assert_eq(clip.by_name, "WALL")
	assert_eq(clip.on_name, "SOMEONE")


func test_it_keeps_the_events_of_its_stretch_to_air_again() -> void:
	_run(5.0)
	_recorder.record_event(_clock, {"kind": "shot"})
	_run(5.0)
	_save_now()
	_recorder.record_event(_clock, {"kind": "puck_collision"})
	_run(HighlightRules.SAVE_AFTER_S + 0.1)
	var events: Array[Dictionary] = _store.reel()[0].events
	assert_eq(events.size(), 1)
	assert_eq(events[0].event.kind, "puck_collision")


func test_play_stopping_ends_it_with_the_tail_it_has() -> void:
	for phase: GamePhase.Phase in [GamePhase.Phase.END_OF_PERIOD,
			GamePhase.Phase.GOAL_CELEBRATION, GamePhase.Phase.FACEOFF_PREP]:
		before_each()
		_run(10.0)
		var h: Highlight = _save_now()
		_run(0.5)
		var last_live: float = _clock
		_run(_RATE, phase)
		assert_eq(_store.size(), 1, "at once")
		assert_almost_eq(h.to_ts, last_live, 0.001)


func test_one_told_of_after_the_horn_still_has_its_play() -> void:
	_run(10.0)
	var h: Highlight = Highlight.hit(_clock, 0, 1, 2, 8.0, true)
	_run(0.2, GamePhase.Phase.END_OF_PERIOD)
	_capture.watch(h, {"period": 1, "by_name": "", "on_name": ""})
	_capture.tick(GamePhase.Phase.END_OF_PERIOD)
	assert_eq(_store.size(), 1)
	assert_almost_eq(h.to_ts, h.ts, 0.001)


func test_it_opens_no_earlier_than_the_faceoff() -> void:
	_run(5.0)
	_run(1.0, GamePhase.Phase.FACEOFF_PREP)
	var dropped: float = _clock
	_run(1.0, GamePhase.Phase.FACEOFF)
	_run(1.0)
	var h: Highlight = _save_now()
	_run(2.0)
	assert_almost_eq(h.from_ts, dropped + _RATE, 0.001)


func test_a_play_the_recorder_does_not_have_is_dropped() -> void:
	_save_now()
	_run(3.0)
	assert_true(_store.is_empty())
