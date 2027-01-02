extends GutTest

# RemotePose: another player's stick, drawn nearer the present than his body's base.

const DT: float = Constants.TICK_DURATION
const SNAP_S: float = 2.0 * DT

var _pose := RemotePose.new()
var _out := SkaterNetworkState.new()
var _buffer: Array[BufferedSkaterState] = []


func before_each() -> void:
	_pose = RemotePose.new()
	_out = SkaterNetworkState.new()
	_buffer = []


# Ten snapshots, the last at 10.0 s with the blade at `x`, swinging at `pace`.
func _swing(x: float, pace: float) -> void:
	for i: int in 10:
		var back: float = float(9 - i) * SNAP_S
		var b := BufferedSkaterState.new()
		b.timestamp = 10.0 - back
		b.state = SkaterNetworkState.new()
		b.state.blade_position = Vector3(x - pace * back, 0.0, -1.0)
		b.state.facing = Vector2(0.0, -1.0)
		b.state.shot_state = i
		_buffer.append(b)


func _blade_x(pose_t: float) -> float:
	assert_true(_pose.sample(_buffer, pose_t, DT, _out))
	return _out.blade_position.x


func test_between_snapshots_it_is_the_recorded_swing() -> void:
	_swing(0.5, 3.0)
	assert_almost_eq(_blade_x(10.0 - 1.5 * SNAP_S), 0.5 - 3.0 * 1.5 * SNAP_S, 0.001)


func test_past_the_newest_the_swing_runs_on() -> void:
	_swing(0.5, 3.0)
	assert_almost_eq(_blade_x(10.0 + 2.0 * DT), 0.5 + 3.0 * 2.0 * DT, 0.001)


func test_it_runs_on_no_further_than_the_cap() -> void:
	_swing(0.5, 3.0)
	assert_almost_eq(_blade_x(11.0), 0.5 + 3.0 * RemotePose.MAX_AHEAD_S, 0.001)


func test_a_still_stick_is_not_moved_by_the_wires_grain() -> void:
	_swing(0.5, 0.0)
	_buffer[-2].state.blade_position.x -= 0.5 * RemotePose.STILL_M_S * SNAP_S
	assert_almost_eq(_blade_x(10.0 + 4.0 * DT), 0.5, 0.0001)


func test_a_wrong_guess_is_eased_out_of() -> void:
	_swing(0.5, 3.0)
	var guessed: float = _blade_x(10.0 + 4.0 * DT)
	# He stopped it: the next snapshots have it where it was.
	for b: BufferedSkaterState in _buffer:
		b.state.blade_position.x = 0.5
	var next: float = _blade_x(10.0 + 4.0 * DT)
	assert_between(next, 0.5 + 0.3 * (guessed - 0.5), guessed - 0.005, "some of the way")
	for i: int in 30:
		next = _blade_x(10.0 + 4.0 * DT)
	assert_almost_eq(next, 0.5, 0.002, "and all of it")


func test_what_cannot_be_blended_is_the_newer_snapshots() -> void:
	_swing(0.5, 3.0)
	_blade_x(10.0 - 1.5 * SNAP_S)
	assert_eq(_out.shot_state, 8)


func test_the_host_rewinds_a_stick_to_the_instant_it_was_drawn_at() -> void:
	assert_almost_eq(LagCompRewind.stick_view_time(10.0, 80.0),
			LagCompRewind.remote_view_time(10.0, 80.0) + LagCompRewind.STICK_LEAD_S, 0.0001)
	assert_eq(LagCompRewind.stick_view_time(10.0, 0.0), 10.0, "never past the claimant's present")
