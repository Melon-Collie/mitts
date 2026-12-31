extends GutTest

# A tick the host has no input for is played on the last one it had. That tick
# is the late input's: played again when it lands, it would skate the player a
# tick his own client never did, and leave every input after it a tick behind
# its stamp for the rest of the period.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const TICKS: int = 20
# How far into its tick the host plays an input due on it.
const PHASE_S: float = 0.003


class Recorder extends RemoteController:
	var played: int = 0
	var shots: int = 0
	var stamp: float = 0.0

	func _movement_locked() -> bool:
		return false

	func _process_input(input: InputState, _delta: float) -> void:
		played += 1
		stamp = input.host_timestamp
		shots += int(input.shoot_pressed)


var _rc: Recorder = null
var _base: float = 0.0
var _saved: Array = []


func before_each() -> void:
	_saved = [NetworkManager.is_host, NetworkManager._sim_started,
			NetworkManager._sim_ticks, NetworkManager._sim_offset]
	NetworkManager.is_host = true
	# The whole run inside the window receive_input_batch takes stamps from.
	_base = NetworkManager.estimated_host_time() - 0.15
	NetworkManager._sim_started = true
	_rc = Recorder.new()
	autofree(_rc)


func after_each() -> void:
	NetworkManager.is_host = _saved[0]
	NetworkManager._sim_started = _saved[1]
	NetworkManager._sim_ticks = _saved[2]
	NetworkManager._sim_offset = _saved[3]


func _stamp(tick: int) -> float:
	return _base + float(tick) * DT


# One host tick, with the inputs `arriving` (by tick) landing before it.
func _host_tick(tick: int, arriving: Array, press_at: int = -1) -> void:
	NetworkManager._sim_ticks = 0
	NetworkManager._sim_offset = _stamp(tick) + PHASE_S
	var batch: Array[InputState] = []
	for i: int in arriving:
		var input := InputState.new()
		input.host_timestamp = _stamp(i)
		input.shoot_pressed = i == press_at
		batch.append(input)
	_rc.receive_input_batch(batch)
	_rc._drive_from_input(DT)


func test_a_burst_of_late_inputs_leaves_the_host_on_the_clients_ticks() -> void:
	for tick: int in TICKS:
		var arriving: Array = [tick]
		if tick >= 10 and tick < 14:
			arriving = []
		elif tick == 14:
			arriving = [10, 11, 12, 13, 14]
		_host_tick(tick, arriving, 11)
		assert_almost_eq(_rc.last_processed_host_timestamp, _stamp(tick), 1e-6,
				"tick %d is acked as its own input" % tick)
	assert_eq(_rc.played, TICKS, "a tick played for each the client made")
	assert_eq(_rc.get_queue_depth(), 0, "and nothing left waiting behind them")
	assert_eq(_rc.shots, 1, "the late press still fires, once")


# What a tick reads by its input's stamp (the puck the shooter saw, a settle's
# deadline) has to move on through a gap: a one-timer swinging in one would wait
# on a feed that never came.
func test_a_stood_in_tick_is_stamped_as_the_input_it_stands_for() -> void:
	for tick: int in TICKS:
		_host_tick(tick, [tick] if tick < 10 else [])
		assert_almost_eq(_rc.stamp, _stamp(tick), 1e-6, "tick %d" % tick)


func test_a_late_input_repeated_in_later_batches_presses_once() -> void:
	for tick: int in TICKS:
		var arriving: Array = range(maxi(tick - 8, 0), tick + 1)
		if tick == 10 or tick == 11:
			arriving = []
		_host_tick(tick, arriving, 11)
	assert_eq(_rc.shots, 1)
	assert_eq(_rc.played, TICKS)


func test_an_input_waiting_for_its_instant_is_not_stood_in_for() -> void:
	_host_tick(0, [0])
	# The next is stamped a hair past this tick, the client's clock having slewed.
	var early := InputState.new()
	early.host_timestamp = _stamp(1) + PHASE_S + 0.001
	_rc._input_queue.append(early)
	_host_tick(1, [])
	assert_almost_eq(_rc.last_processed_host_timestamp, _stamp(0), 1e-6)
	_host_tick(2, [])
	assert_almost_eq(_rc.last_processed_host_timestamp, early.host_timestamp, 1e-6,
			"it is played, not dropped")
