extends GutTest

# What a seek in the full-game viewer does and does not replay. A seek is a
# jump: the events it crosses belong to moments never shown, so none of them
# may fire (their sounds were what a scrub played back all at once), and the
# roster is rebuilt only when a join or a leave was crossed (the rebuild frees
# and respawns every skater, which a one-second step must not do).

const _SEQ_BYTES: int = 2
const _TIME_BYTES: int = 4

var driver: FileReplayDriver
var emitted: Array[String] = []
var rebuilds: Array[Array] = []
var seeks: int = 0


func before_each() -> void:
	emitted.clear()
	rebuilds.clear()
	seeks = 0
	driver = FileReplayDriver.new()
	add_child_autofree(driver)
	# A world-state frame every 0.1 s for ten seconds, with a shot at 2 s, a
	# join at 4 s, a goal at 6 s and a leave at 8 s.
	var entries: Array = []
	for i: int in 101:
		entries.append(_world(i * 0.1))
	entries.append(_event(2.0, {"kind": "shot"}))
	entries.append(_event(4.0, {"kind": "player_joined", "peer_id": 7}))
	entries.append(_event(6.0, {"kind": "goal", "scorer": "A"}))
	entries.append(_event(8.0, {"kind": "player_left", "peer_id": 7}))
	driver.setup(WorldStateCodec.new(), {}, null, [], entries)
	driver.event_emitted.connect(func(e: Dictionary) -> void: emitted.append(e.kind))
	driver.roster_rebuild_requested.connect(func(e: Array) -> void: rebuilds.append(e))
	driver.seeked.connect(func() -> void: seeks += 1)


func after_each() -> void:
	NetworkManager.set_replay_clock(0.0)


# The smallest packet decode_for_replay accepts (test_replay_frame_cursor.gd).
func _world(ts: float) -> Dictionary:
	var b := PackedByteArray()
	b.resize(WorldStateCodec.WS_HEADER_SIZE + WorldStateCodec.PUCK_BLOCK_SIZE
			+ 1 + WorldStateCodec.GAME_STATE_BLOCK_SIZE)
	b.encode_u16(0, 1)
	b.encode_u32(_SEQ_BYTES, 0)
	b.encode_u8(_SEQ_BYTES + _TIME_BYTES, 0)
	return {"kind": ReplayFileWriter.KIND_WORLD_STATE, "host_ts": ts, "payload": b}


func _event(ts: float, data: Dictionary) -> Dictionary:
	return {"kind": ReplayFileWriter.KIND_EVENT, "host_ts": ts,
			"payload": JSON.stringify(data).to_utf8_buffer()}


func test_a_seek_fires_none_of_the_events_it_crosses() -> void:
	driver.seek(9.0)
	driver.seek(1.0)
	driver.seek(7.0)
	assert_eq(emitted, [] as Array[String])
	assert_eq(seeks, 3)


func test_playing_on_from_a_seek_fires_only_what_comes_after_it() -> void:
	driver.seek(5.0)
	driver.play()
	driver._process(1.5)
	assert_eq(emitted, ["goal"] as Array[String])


func test_a_step_that_crosses_no_roster_event_leaves_the_roster_standing() -> void:
	driver.seek(3.0)
	rebuilds.clear()
	driver.step_seconds(-1.0)
	driver.step_seconds(-1.0)
	driver.step_seconds(1.0)
	assert_eq(rebuilds.size(), 0, "the shot at 2 s is not a roster event")
	assert_almost_eq(driver.get_virtual_clock(), 2.0, 1e-4)


func test_a_seek_back_over_a_join_rebuilds_the_roster_as_of_the_new_clock() -> void:
	driver.seek(5.0)
	rebuilds.clear()
	driver.seek(3.0)
	assert_eq(rebuilds.size(), 1)
	assert_eq(rebuilds[0].size(), 1, "only the shot at 2 s is behind the clock")


func test_a_seek_forward_over_a_join_rebuilds_too() -> void:
	driver.seek(5.0)
	assert_eq(rebuilds.size(), 1)
	assert_eq((rebuilds[0][1] as Dictionary).kind, "player_joined")


func test_a_drag_defers_its_rebuild_to_the_commit() -> void:
	driver.seek_drag(5.0)
	driver.seek_drag(4.5)
	assert_eq(rebuilds.size(), 0)
	assert_eq(seeks, 2)
	driver.commit_drag()
	assert_eq(rebuilds.size(), 1)


func test_pausing_and_playing_report_each_change_once() -> void:
	var changes: Array[bool] = []
	driver.paused_changed.connect(func(p: bool) -> void: changes.append(p))
	driver.play()
	driver.play()
	driver.pause()
	driver.pause()
	assert_eq(changes, [false, true] as Array[bool])


func test_running_off_the_end_pauses() -> void:
	var changes: Array[bool] = []
	driver.seek(9.9)
	driver.play()
	driver.paused_changed.connect(func(p: bool) -> void: changes.append(p))
	driver._process(1.0)
	assert_true(driver.is_paused())
	assert_eq(changes, [true] as Array[bool])


func test_last_goal_before_the_clock() -> void:
	var events: Array[Dictionary] = driver.get_events()
	assert_true(ReplayViewer.last_goal_before(events, 5.9).is_empty())
	assert_eq(ReplayViewer.last_goal_before(events, 6.0).get("scorer"), "A")


func test_held_emitters_stop_and_release_at_their_own_rate() -> void:
	var cpu := CPUParticles3D.new()
	cpu.speed_scale = 1.5
	var gpu := GPUParticles3D.new()
	var root := Node3D.new()
	add_child_autofree(root)
	root.add_child(cpu)
	root.add_child(gpu)
	var emitters: Array[Node] = ReplayEffectClock.collect(root)
	assert_eq(emitters.size(), 2)
	ReplayEffectClock.set_held(emitters, true)
	ReplayEffectClock.set_held(emitters, true)
	assert_eq(cpu.speed_scale, 0.0)
	assert_eq(gpu.speed_scale, 0.0)
	ReplayEffectClock.set_held(emitters, false)
	assert_eq(cpu.speed_scale, 1.5)
	assert_eq(gpu.speed_scale, 1.0)


func test_clearing_leaves_each_emitter_running_or_spent_as_it_was() -> void:
	var running := CPUParticles3D.new()
	running.emitting = true
	var burst := CPUParticles3D.new()
	burst.one_shot = true
	burst.emitting = true
	var idle := GPUParticles3D.new()
	idle.emitting = false
	var root := Node3D.new()
	add_child_autofree(root)
	for n: Node in [running, burst, idle]:
		root.add_child(n)
	ReplayEffectClock.clear(ReplayEffectClock.collect(root))
	assert_true(running.emitting)
	assert_false(burst.emitting, "a burst from before the jump must not fire again")
	assert_false(idle.emitting)


# A recording made before the recorder ordered its stamps holds a few frames
# and events a fraction of a millisecond out of order.
func test_a_late_stamp_is_raised_to_the_one_before_it() -> void:
	var late := FileReplayDriver.new()
	add_child_autofree(late)
	late.setup(WorldStateCodec.new(), {}, null, [], [
		_world(1.0), _world(1.0005), _world(1.0002), _world(1.1),
		_event(2.0, {"kind": "shot"}), _event(1.9996, {"kind": "goal"}),
	])
	assert_eq(late._timestamps, [1.0, 1.0005, 1.0005, 1.1] as Array[float])
	assert_eq(late.get_events()[1].host_ts, 2.0)
	late.seek(1.0003)
	assert_almost_eq(late.get_virtual_clock(), 1.0003, 1e-6)


# ── Only the highlights ──────────────────────────────────────────────────────

# Two plays: 1 s to 2.5 s, before the join, and 5 s to 7 s, after it.
func _play_two() -> Array[Highlight]:
	var plays: Array[Highlight] = [Highlight.goal(2.0, 0), Highlight.goal(6.0, 1)]
	plays[0].from_ts = 1.0
	plays[0].to_ts = 2.5
	plays[1].from_ts = 5.0
	plays[1].to_ts = 7.0
	driver.play_only(plays)
	return plays


# Frames of a tenth of a second.
func _run(seconds: float) -> void:
	for i: int in roundi(seconds / 0.1):
		driver._process(0.1)


func test_a_highlights_end_holds_until_the_screen_is_covered() -> void:
	var plays: Array[Highlight] = _play_two()
	var awaited: Array[Highlight] = []
	driver.stretch_awaited.connect(func(next: Highlight) -> void: awaited.append(next))
	driver.seek(1.0)
	driver.play()
	_run(1.6)
	assert_eq(driver.get_virtual_clock(), 2.5)
	assert_eq(awaited.size(), 0, "the last frame is held a beat first")
	_run(3.0)
	assert_eq(awaited, [plays[1]] as Array[Highlight], "asked for once")
	assert_eq(driver.get_virtual_clock(), 2.5)
	driver.go_to_next_stretch()
	assert_eq(driver.get_virtual_clock(), 5.0)
	assert_eq(rebuilds.size(), 1, "a player joined between the two")


func test_the_last_highlight_ends_the_playback_and_play_starts_them_over() -> void:
	watch_signals(driver)
	_play_two()
	driver.seek(6.5)
	driver.play()
	_run(2.0)
	assert_true(driver.is_paused())
	assert_eq(driver.get_virtual_clock(), 7.0)
	assert_signal_emit_count(driver, "playback_ended", 1)
	driver.play()
	assert_eq(driver.get_virtual_clock(), 1.0)


func test_a_clock_put_between_two_highlights_goes_on_to_the_next() -> void:
	watch_signals(driver)
	_play_two()
	driver.seek(3.0)
	driver.play()
	_run(0.1)
	assert_signal_emitted(driver, "stretch_awaited")
	assert_eq(driver.get_virtual_clock(), 3.0)


func test_a_highlight_just_ahead_is_played_into() -> void:
	watch_signals(driver)
	_play_two()
	driver.seek(4.0)
	driver.play()
	_run(2.0)
	assert_signal_not_emitted(driver, "stretch_awaited")
	assert_almost_eq(driver.get_virtual_clock(), 6.0, 1e-4)


func test_a_seek_or_the_full_game_calls_the_wipe_off() -> void:
	_play_two()
	driver.seek(3.0)
	driver.play()
	_run(0.1)
	driver.seek(5.5)
	driver.go_to_next_stretch()
	assert_eq(driver.get_virtual_clock(), 5.5)
	driver.seek(3.0)
	_run(0.1)
	driver.play_only([] as Array[Highlight])
	driver.go_to_next_stretch()
	_run(0.5)
	assert_almost_eq(driver.get_virtual_clock(), 3.5, 1e-4, "it carries on from there")


func test_a_drag_is_left_alone_until_it_ends() -> void:
	watch_signals(driver)
	_play_two()
	driver.play()
	driver.seek_drag(3.0)
	_run(0.2)
	assert_signal_not_emitted(driver, "stretch_awaited")
	driver.commit_drag()
	_run(0.1)
	assert_signal_emitted(driver, "stretch_awaited")
