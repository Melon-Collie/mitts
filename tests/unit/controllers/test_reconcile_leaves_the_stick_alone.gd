extends GutTest

# A correction restarts the stick from the host's blade at the ack and replays
# the inputs since. With client and host in agreement the replay has nothing to
# change, so the stick must come out where it was, through a cursor flicked from
# side to side as much as a still one: the smoother the replay steps is off the
# blade he holds whenever his reach or the boards hold the stick short of it.

class StubGameState extends Node:
	func is_host() -> bool:
		return false

	func is_movement_locked() -> bool:
		return false

	func allows_blade_aim_during_lock() -> bool:
		return false


const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const LAG_TICKS: int = 6
const TICKS: int = 330
const CORRECT_EVERY: int = 10
const WARMUP_TICKS: int = 30
# Half the jump the session report counts (LocalController._BLADE_JUMP_THRESHOLD).
const STICK_HELD_M: float = 0.025
const FLICK_PERIOD_S: float = 1.0


var _host: LocalController = null
var _client: LocalController = null


func before_each() -> void:
	var state := StubGameState.new()
	add_child_autofree(state)
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.global_position = Vector3(25.0, 0.0, 25.0)
	_host = _make_controller(puck, state)
	_client = _make_controller(puck, state)


func _make_controller(puck: Puck, state: Node) -> LocalController:
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.set_process(false)
	skater.set_physics_process(false)
	var ctrl: LocalController = load("res://Scenes/LocalController.tscn").instantiate() as LocalController
	add_child_autofree(ctrl)
	ctrl.setup(skater, puck, state)
	ctrl.set_process(false)
	ctrl.set_physics_process(false)
	ctrl.teleport_to(Vector3(0.0, 0.0, 12.0), Vector2(0.0, -1.0))
	return ctrl


# Skating straight up the ice, the cursor thrown across him every half second.
func _input_at(tick: int) -> InputState:
	var t: float = float(tick) * DT
	var i := InputState.new()
	i.host_timestamp = 1.0 + t
	i.delta = DT
	i.move_vector = Vector2(0.0, -1.0)
	var across: float = 1.2 if fmod(t, FLICK_PERIOD_S) < FLICK_PERIOD_S * 0.5 else -1.0
	i.mouse_world_pos = Vector3(across, 0.0, 12.0 - 6.0 * t - 1.2)
	return i


# One live tick the way LocalController._physics_process and the skater's own
# tick run it; `record` keeps the client's input and prediction histories.
func _tick(ctrl: LocalController, input: InputState, record: bool) -> void:
	ctrl.skater.capture_prev_blade_contact()
	if record:
		ctrl._current_input = input
		ctrl._input_history.append(input)
	ctrl._process_input(input, DT)
	ctrl._snapshot_pending = record
	ctrl.skater._physics_process(DT)


# The furthest the drawn stick moved in any correction, with one forced on the
# client every CORRECT_EVERY ticks though it agrees with the host.
func _worst_jump() -> float:
	var host_states: Array[SkaterNetworkState] = []
	var worst: float = 0.0
	var corrections: int = 0
	for tick: int in TICKS:
		_tick(_host, _input_at(tick), false)
		_tick(_client, _input_at(tick), true)
		_host.last_processed_host_timestamp = 1.0 + float(tick) * DT
		var s := SkaterNetworkState.new()
		_host.fill_network_state(s)
		s.shot_state = _host._sm.get_state() as int
		host_states.append(s)
		if tick < WARMUP_TICKS or tick % CORRECT_EVERY != 0:
			continue
		_client.reconcile_position_threshold = 0.0
		var before: Vector3 = _client.skater.get_blade_contact_global()
		_client.last_reconcile_error = -1.0
		_client.reconcile(host_states[tick - LAG_TICKS])
		if _client.last_reconcile_error >= 0.0:
			corrections += 1
			worst = maxf(worst, before.distance_to(_client.skater.get_blade_contact_global()))
	assert_eq(corrections, 30, "every forced correction ran")
	return worst


func test_a_correction_in_agreement_leaves_the_stick_alone() -> void:
	var worst: float = _worst_jump()
	assert_lt(worst, STICK_HELD_M, "the stick moved up to %.3f m" % worst)


# The report's count is of what is drawn: the body eases into its correction and
# takes the stick with it, so a stick that only came along has not jumped.
func test_a_stick_carried_by_the_body_is_not_a_jump() -> void:
	var telemetry := NetworkTelemetry.new()
	var was: NetworkTelemetry = NetworkTelemetry.instance
	NetworkTelemetry.instance = telemetry
	for tick: int in 60:
		_tick(_client, _still_input(tick), true)
	var s := SkaterNetworkState.new()
	_client.fill_network_state(s)
	s.shot_state = _client._sm.get_state() as int
	s.last_processed_host_timestamp = _still_input(59).host_timestamp
	s.position += Vector3(0.3, 0.0, 0.0)
	var drawn_body: Vector3 = _client.skater.global_position
	_client.reconcile(s)
	NetworkTelemetry.instance = was
	var row: Dictionary = telemetry.session.corrections.to_dict()["skate"]
	assert_eq(row["corrected"], 1)
	assert_eq(row["position"], 1)
	assert_eq(row["fresh"], 1)
	assert_almost_eq(_client.skater.global_position.x - drawn_body.x, 0.3, 0.01,
			"the body went where the host has him")
	assert_eq(row["stick_jumps"], 0)


# Standing, the cursor far enough ahead that the stick is held out at his reach
# whichever side of the correction he is.
func _still_input(tick: int) -> InputState:
	var i := InputState.new()
	i.host_timestamp = 1.0 + float(tick) * DT
	i.delta = DT
	i.mouse_world_pos = Vector3(0.0, 0.0, -40.0)
	return i
