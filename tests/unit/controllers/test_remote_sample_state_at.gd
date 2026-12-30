extends GutTest

# RemoteController.sample_state_at: where the keeper's prediction has a remote
# skater at the tick it plays (GameKeeperWorld). Those ticks run past the newest
# buffered snapshot, so the extrapolating branch is the steady state: the sample
# tracks the requested instant, and freezes only as the deep-loss fallback.

const TICK: float = preload("res://Scripts/game/constants.gd").TICK_DURATION


func _controller() -> RemoteController:
	var rc := RemoteController.new()
	autofree(rc)
	return rc


func _state(pos: Vector3, vel: Vector3) -> SkaterNetworkState:
	var s := SkaterNetworkState.new()
	s.position = pos
	s.velocity = vel
	s.facing = Vector2(0.0, 1.0)          # +Z
	s.move_intent = Vector2.ZERO          # coast — isolates the projection
	return s


func _buffer(rc: RemoteController, at: float, pos: Vector3, vel: Vector3) -> void:
	var entry := BufferedSkaterState.new()
	entry.timestamp = at
	entry.state = _state(pos, vel)
	rc._state_buffer.append(entry)


func test_sample_past_the_buffer_advances_toward_the_requested_instant() -> void:
	# A remote coasting at 6 m/s, sampled ~50 ms (whole ticks) past the newest
	# snapshot — the steady-state replay case. Frozen, this returned the snapshot
	# position; it must now have travelled toward the requested instant.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	var ahead: float = roundf(0.05 / TICK) * TICK
	var s: SkaterNetworkState = rc.sample_state_at(10.0 + ahead)
	assert_not_null(s)
	assert_gt(s.position.z, 0.0, "the sample projected forward instead of freezing")
	# Coasting on ice, so it travels slightly under vel*dt (friction) but on the
	# same order — not the frozen 0, and not an unbounded overshoot.
	assert_between(s.position.z, 3.0 * ahead, 6.0 * ahead,
			"travel is on the order of velocity x dt for a ~50 ms coast at 6 m/s")


func test_further_requests_project_further() -> void:
	# Monotonic in the requested instant — the sample tracks the query rather
	# than snapping to one value past the buffer edge.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	var near_z: float = rc.sample_state_at(10.02).position.z
	var far_z: float = rc.sample_state_at(10.06).position.z
	assert_gt(far_z, near_z, "a later requested instant samples further along the path")


func test_a_stalled_buffer_still_freezes() -> void:
	# Past the deep-loss cap the old conservative freeze is retained: projecting a
	# third of a second of skating would fabricate contacts, not reconstruct them.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	var s: SkaterNetworkState = rc.sample_state_at(10.0 + RemoteController._SAMPLE_PREDICT_MAX_S + 0.05)
	assert_not_null(s)
	assert_eq(s.position, Vector3.ZERO, "beyond the cap the sample holds at the newest snapshot")


func test_the_slowest_supported_link_still_projects() -> void:
	# A replay asks at an input stamp: the lead ahead of now, while the newest
	# snapshot is a one-way trip and up to a broadcast old.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	var gap: float = NetworkManager.MAX_INPUT_LEAD_SEC + RemoteController._ClockSyncScript.MAX_ONE_WAY_S \
			+ 1.0 / Constants.STATE_RATE
	assert_gt(rc.sample_state_at(10.0 + gap).position.z, 0.5,
			"a 200 ms round trip is a link, not a stalled buffer")


func test_a_stationary_remote_does_not_drift() -> void:
	# No velocity, no intent — the projection must be the identity, so a standing
	# player can never be projected into a contact that did not happen.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3(1.0, 0.0, 2.0), Vector3.ZERO)
	var s: SkaterNetworkState = rc.sample_state_at(10.05)
	assert_almost_eq(s.position.x, 1.0, 0.001)
	assert_almost_eq(s.position.z, 2.0, 0.001)


func test_interpolating_branch_is_unchanged() -> void:
	# A request INSIDE the buffer still brackets normally — the change is scoped
	# to the past-the-edge branch.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	_buffer(rc, 10.0 + TICK * 4.0, Vector3(0.0, 0.0, 0.2), Vector3(0.0, 0.0, 6.0))
	var s: SkaterNetworkState = rc.sample_state_at(10.0 + TICK * 2.0)
	assert_not_null(s)
	assert_between(s.position.z, 0.0, 0.2, "bracketed between the two buffered samples")


func test_ghost_flag_survives_the_projection() -> void:
	# The ghost gate must still reach the caller — a projected sample that lost it
	# would re-resolve contacts against ghosted skaters the host skipped.
	var rc := _controller()
	var entry := BufferedSkaterState.new()
	entry.timestamp = 10.0
	var st := _state(Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	st.is_ghost = true
	entry.state = st
	rc._state_buffer.append(entry)
	var s: SkaterNetworkState = rc.sample_state_at(10.05)
	assert_true(s.is_ghost, "ghost flag carried through the forward projection")


func _driven_state(pos: Vector3, vel: Vector3) -> SkaterNetworkState:
	var s := _state(pos, vel)
	s.move_intent = Vector2(0.7, 0.7)
	s.stagger_timer = 0.06
	return s


func test_a_replay_walk_matches_fresh_samples_exactly() -> void:
	# Replay samples one snapshot a tick further per input, resuming the last
	# projection. Every step must equal a cold sample of the same instant.
	var walked := _controller()
	var entry := BufferedSkaterState.new()
	entry.timestamp = 10.0
	entry.state = _driven_state(Vector3(1.0, 0.0, 2.0), Vector3(2.0, 0.0, 5.0))
	walked._state_buffer.append(entry)
	for k: int in range(1, 19):
		var t: float = 10.0 + TICK * float(k)
		var cold := _controller()
		cold._state_buffer.append(entry)
		var expect: SkaterNetworkState = cold.sample_state_at(t)
		var got: SkaterNetworkState = walked.sample_state_at(t)
		assert_eq(got.position, expect.position, "tick %d position" % k)
		assert_eq(got.velocity, expect.velocity, "tick %d velocity" % k)


func test_a_new_snapshot_restarts_the_projection() -> void:
	# The resume is keyed on the snapshot: once a newer one lands, the sample
	# projects from it, not from the previous run.
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	rc.sample_state_at(10.0 + TICK * 6.0)
	_buffer(rc, 10.0 + TICK * 2.0, Vector3(0.0, 0.0, 3.0), Vector3.ZERO)
	var s: SkaterNetworkState = rc.sample_state_at(10.0 + TICK * 7.0)
	assert_almost_eq(s.position.z, 3.0, 0.001, "a stationary new snapshot does not move")


func test_an_earlier_request_restarts_the_projection() -> void:
	var walked := _controller()
	var cold := _controller()
	_buffer(walked, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	cold._state_buffer.append(walked._state_buffer[0])
	walked.sample_state_at(10.0 + TICK * 9.0)
	var got: Vector3 = walked.sample_state_at(10.0 + TICK * 4.0).position
	assert_eq(got, cold.sample_state_at(10.0 + TICK * 4.0).position)


func test_interpolating_takes_the_newer_endpoints_discrete_fields() -> void:
	var rc := _controller()
	_buffer(rc, 10.0, Vector3.ZERO, Vector3(0.0, 0.0, 6.0))
	_buffer(rc, 10.0 + TICK * 2.0, Vector3(0.0, 0.0, 0.13), Vector3(0.0, 0.0, 6.0))
	var newer: SkaterNetworkState = rc._state_buffer[1].state
	newer.is_ghost = true
	newer.shot_state = 2
	var s: SkaterNetworkState = rc.sample_state_at(10.0 + TICK * 0.5)
	assert_true(s.is_ghost)
	assert_eq(s.shot_state, 2)
