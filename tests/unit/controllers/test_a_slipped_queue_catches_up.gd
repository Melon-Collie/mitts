extends GutTest

# RemoteController._catch_up: a client whose inputs sit behind their stamps has two
# of them played in one tick, each on a whole step of his body, as his own
# prediction played them.

const DT: float = Constants.TICK_DURATION
const BEHIND: int = 2


class Body extends Skater:
	var steps: int = 0

	func step(_delta: float) -> void:
		steps += 1


class Recorder extends RemoteController:
	var stamps: Array[float] = []
	var presses: int = 0

	func _movement_locked() -> bool:
		return false

	func _process_input(input: InputState, _delta: float) -> void:
		stamps.append(input.host_timestamp)
		presses += int(input.has_edges())


var _rc: Recorder = null
var _body: Body = null
var _saved: Array = []


func before_each() -> void:
	_saved = [NetworkManager.is_host, NetworkManager._sim_started,
			NetworkManager._sim_ticks, NetworkManager._sim_offset]
	NetworkManager.is_host = true
	NetworkManager._sim_started = true
	_rc = Recorder.new()
	_body = Body.new()
	_rc.skater = _body
	for _i: int in 22 * Constants.PHYSICS_TICK:
		_rc._margin_estimator.note(0.028, 0.01)
	autofree(_rc)
	autofree(_body)


func after_each() -> void:
	NetworkManager.is_host = _saved[0]
	NetworkManager._sim_started = _saved[1]
	NetworkManager._sim_ticks = _saved[2]
	NetworkManager._sim_offset = _saved[3]


# `ticks` host ticks over a queue BEHIND ticks late, an input made for each.
func _run(ticks: int, press_every_input: bool = false) -> void:
	for i: int in BEHIND + 1:
		_queue(i, press_every_input)
	for tick: int in ticks:
		NetworkManager._sim_ticks = 0
		NetworkManager._sim_offset = 10.0 + float(tick + BEHIND) * DT + 0.001
		_rc._drive_from_input(DT)
		_queue(tick + BEHIND + 1, press_every_input)


func _queue(i: int, press: bool) -> void:
	var input := InputState.new()
	input.host_timestamp = 10.0 + float(i) * DT
	input.stick_lift_pressed = press
	_rc._input_queue.append(input)


func _overdue() -> float:
	return NetworkManager.sim_time() - _rc.last_processed_host_timestamp


func test_it_catches_up_and_every_input_is_played_once_in_order() -> void:
	_run(200)
	assert_lt(_overdue(), InputSlip.SLIPPED_TICKS * DT)
	assert_eq(_rc.stamps.size(), 200 + _body.steps)
	assert_between(_body.steps, 1, BEHIND, "a whole body step for each one over")
	for i: int in range(1, _rc.stamps.size()):
		assert_almost_eq(_rc.stamps[i] - _rc.stamps[i - 1], DT, 1e-6)


func test_it_allows_a_little_more_until_the_margin_is_measured() -> void:
	_rc._margin_estimator = InputMarginEstimator.new(Constants.PHYSICS_TICK)
	_run(200)
	assert_eq(_body.steps, 0)


func test_it_waits_out_a_shot() -> void:
	_rc._sm.set_state(SkaterStateMachine.State.WRISTER_AIM)
	_run(200)
	assert_eq(_body.steps, 0)


func test_a_press_gets_a_tick_of_its_own() -> void:
	_run(200, true)
	assert_eq(_body.steps, 0)
	assert_eq(_rc.presses, 200)
