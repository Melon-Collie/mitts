extends GutTest

# ReplayHighlightSaver — a play aired for its GIF from the replay viewer leaves the
# playback, and the held world under it, as it found them.

const _GOAL_TS: float = 14.0
const _SAVE_TS: float = 7.0
const _WATCHING_TS: float = 3.0
# Their places in the list.
const _SAVE: int = 0
const _GOAL: int = 1
const _SEQ_BYTES: int = 2
const _TIME_BYTES: int = 4

var _playback: FileReplayDriver = null
var _puck: Puck = null
var _saver: ReplayHighlightSaver = null


func before_each() -> void:
	NetworkManager.start_replay_mode(0.0)
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_replay_hold(true)
	var entries: Array = []
	for i: int in 200:
		var ts: float = i * 0.1
		entries.append(_world(ts, GamePhase.Phase.PLAYING if ts < _GOAL_TS
				else GamePhase.Phase.GOAL_CELEBRATION))
	var event: Dictionary = Highlight.save(_SAVE_TS, 0, 7, 0.5).to_event(_SAVE_TS)
	event.kind = Highlight.EVENT_KIND
	entries.append({"kind": ReplayFileWriter.KIND_EVENT, "host_ts": _SAVE_TS,
			"payload": JSON.stringify(event).to_utf8_buffer()})
	entries.append({"kind": ReplayFileWriter.KIND_EVENT, "host_ts": _GOAL_TS,
			"payload": JSON.stringify({"kind": "goal", "scoring_team_id": 0,
					"scorer": "Cobb"}).to_utf8_buffer()})
	var codec := WorldStateCodec.new()
	_playback = FileReplayDriver.new()
	add_child_autofree(_playback)
	_playback.setup(codec, {}, _puck, [], entries)
	_saver = ReplayHighlightSaver.new()
	add_child_autofree(_saver)
	var colors: Dictionary = {"primary": Color.RED, "secondary": Color.WHITE}
	_saver.setup(_playback, codec, {}, _puck, [], [colors, colors],
			_playback.find_highlights([]), {7: "Vasko"} as Dictionary[int, String])


func after_each() -> void:
	_saver.cancel()
	NetworkManager.stop_replay_mode()
	NetworkManager.set_replay_clock(0.0)


func _world(ts: float, phase: GamePhase.Phase) -> Dictionary:
	var b := PackedByteArray()
	b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
			+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	b.encode_u32(_SEQ_BYTES, int(ts * Constants.TIME_WIRE_SCALE))
	b.encode_u8(_SEQ_BYTES + _TIME_BYTES, 0)
	b.encode_u8(b.size() - WorldStateCodec.GAME_STATE_BLOCK_SIZE + 2, phase)
	return {"kind": ReplayFileWriter.KIND_WORLD_STATE, "host_ts": ts, "payload": b}


func _airing() -> GoalReplayDriver:
	return (_saver.get("_exporter") as HighlightClipExporter).get("_stored_driver") as GoalReplayDriver


# Stands in for the wipe reaching full cover.
func _cover() -> void:
	(_airing().get("_stinger") as ReplayStinger).covered.emit()


func _needs_the_encoder() -> bool:
	if GifExporter.is_available():
		return false
	pending("the GIF encoder is not built here")
	return true


func test_the_plays_of_the_recording_are_listed() -> void:
	var credits: Array[Dictionary] = _saver.credits()
	assert_eq(credits.size(), 2)
	assert_eq(credits[_SAVE].by_name, GameManager.GOALIE_NAMES[0])
	assert_eq(credits[_SAVE].on_name, "Vasko")
	assert_eq(credits[_GOAL].scorer_name, "Cobb")


func test_a_save_airs_its_own_stretch_behind_its_own_net() -> void:
	if _needs_the_encoder():
		return
	assert_true(_saver.save(_SAVE))
	_cover()
	var clip: Dictionary = _airing().get_active_clip()
	assert_almost_eq(float(clip.start_ts), _SAVE_TS - HighlightRules.SAVE_BEFORE_S, 0.15)
	assert_almost_eq(float(clip.end_ts), _SAVE_TS + HighlightRules.SAVE_AFTER_S, 0.15)
	assert_eq(float(clip.defending_goal_z), GameRules.GOAL_LINE_Z)
	assert_eq((_saver.airing_credit().highlight as Highlight).type, Highlight.Type.SAVE)


func test_nothing_airs_for_a_goal_that_is_not_there() -> void:
	watch_signals(_saver)
	assert_false(_saver.save(5))
	assert_false(_saver.save(-1))
	assert_signal_not_emitted(_saver, "airing_changed")


func test_the_playback_resumes_where_it_was_after_the_goal() -> void:
	if _needs_the_encoder():
		return
	_playback.seek(_WATCHING_TS)
	_playback.play()
	watch_signals(_saver)
	assert_true(_saver.save(_GOAL))
	assert_true(_playback.is_paused())
	_cover()
	assert_true(_saver.is_posing())
	assert_gt(_playback.get_virtual_clock(), _WATCHING_TS - 2.0)
	assert_lt(_playback.get_virtual_clock(), _GOAL_TS)
	_airing().stop()
	assert_false(_saver.is_posing())
	assert_almost_eq(_playback.get_virtual_clock(), _WATCHING_TS, 0.001)
	assert_false(_playback.is_paused(), "it was playing")
	assert_signal_emitted_with_parameters(_saver, "airing_changed", [false])


func test_cancelling_leaves_a_paused_playback_paused_where_it_was() -> void:
	if _needs_the_encoder():
		return
	_playback.seek(_WATCHING_TS)
	_playback.pause()
	assert_true(_saver.save(_GOAL))
	_cover()
	_saver.cancel()
	assert_almost_eq(_playback.get_virtual_clock(), _WATCHING_TS, 0.001)
	assert_true(_playback.is_paused())
	assert_true(_saver.can_save(), "another can be picked")


func test_the_viewers_world_is_still_held_after_the_goal() -> void:
	if _needs_the_encoder():
		return
	assert_true(_saver.save(_GOAL))
	_cover()
	_saver.cancel()
	assert_true(NetworkManager.is_replay_mode())
	_puck.linear_velocity = Vector3(10.0, 0.0, 0.0)
	var resting: Vector3 = _puck.global_position
	await wait_physics_frames(5)
	assert_eq(_puck.global_position, resting, "the drive does not have the puck")


func test_cancelling_under_the_incoming_wipe_never_moves_the_playback() -> void:
	if _needs_the_encoder():
		return
	_playback.seek(_WATCHING_TS)
	watch_signals(_saver)
	assert_true(_saver.save(_GOAL))
	_saver.cancel()
	assert_almost_eq(_playback.get_virtual_clock(), _WATCHING_TS, 0.001)
	assert_signal_not_emitted(_saver, "posing_changed")
	assert_true(NetworkManager.is_replay_mode())
