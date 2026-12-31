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
const BODY_OFF_M: float = 0.1
# His own spot: a man at y 0 stands sunk in the ice, where his hands' reach is
# undecided and a rounding error moves the stick centimetres.
const START := Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 12.0)
# How far the flicked cursor is shifted to one side (m), a run each.
const CURSOR_SHIFTS_M: Array = [0.0, 0.001, 0.05, 0.2, -0.2]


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
	ctrl.teleport_to(START, Vector2(0.0, -1.0))
	return ctrl


# Skating straight up the ice, the cursor thrown across him every half second.
func _input_at(tick: int, shift: float = 0.0) -> InputState:
	var t: float = float(tick) * DT
	var i := InputState.new()
	i.host_timestamp = 1.0 + t
	i.delta = DT
	i.move_vector = Vector2(0.0, -1.0)
	var across: float = 1.2 if fmod(t, FLICK_PERIOD_S) < FLICK_PERIOD_S * 0.5 else -1.0
	i.mouse_world_pos = Vector3(across + shift, 0.0, 12.0 - 6.0 * t - 1.2)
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
func _worst_jump(shift: float) -> float:
	var host_states: Array[SkaterNetworkState] = []
	var worst: float = 0.0
	var corrections: int = 0
	for tick: int in TICKS:
		_tick(_host, _input_at(tick, shift), false)
		_tick(_client, _input_at(tick, shift), true)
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


func test_a_correction_in_agreement_leaves_the_stick_alone(
		shift: float = use_parameters(CURSOR_SHIFTS_M)) -> void:
	var worst: float = _worst_jump(shift)
	assert_lt(worst, STICK_HELD_M, "cursor shifted %.3f: the stick moved up to %.3f m"
			% [shift, worst])


# Client and host a step apart, each with his stick on the one cursor: the body's
# correction is eased on screen, and the stick stays on the cursor through it, off
# only by what the two bodies' own sticks are: each lays its contact on the cursor
# from its own side, so it is the heels that differ. The report counts what is
# drawn, so it has a correction and no stick jump.
func test_a_moved_body_leaves_the_stick_on_the_cursor() -> void:
	var telemetry := NetworkTelemetry.new()
	var was: NetworkTelemetry = NetworkTelemetry.instance
	NetworkTelemetry.instance = telemetry
	_host.teleport_to(START + Vector3(BODY_OFF_M, 0.0, 0.0), Vector2(0.0, -1.0))
	for tick: int in 60:
		_tick(_host, _standing_input(tick), false)
		_tick(_client, _standing_input(tick), true)
	var s := SkaterNetworkState.new()
	_host.fill_network_state(s)
	s.shot_state = _host._sm.get_state() as int
	s.last_processed_host_timestamp = _standing_input(59).host_timestamp
	var stick_was: Vector3 = _client.skater.get_blade_contact_global()
	var sticks_apart: float = _heel(_client).distance_to(_heel(_host))
	var body_was: float = _client.skater.global_position.x
	_client.reconcile(s)
	NetworkTelemetry.instance = was
	assert_almost_eq(_client.skater.global_position.x - body_was, BODY_OFF_M, 0.01,
			"the body was corrected")
	assert_lt(stick_was.distance_to(_client.skater.get_blade_contact_global()),
			sticks_apart + 0.01)
	var row: Dictionary = telemetry.session.corrections.to_dict()["skate"]
	assert_eq(row["corrected"], 1)
	assert_eq(row["position"], 1)
	assert_eq(row["fresh"], 1)
	assert_eq(row["stick_jumps"], 0)


func _heel(ctrl: LocalController) -> Vector3:
	return ctrl.skater.upper_body_to_global(ctrl.skater.get_blade_position())


# Standing, the cursor well inside his reach.
func _standing_input(tick: int) -> InputState:
	var i := InputState.new()
	i.host_timestamp = 1.0 + float(tick) * DT
	i.delta = DT
	i.mouse_world_pos = Vector3(0.4, 0.0, 10.8)
	return i


# The host counts a tick it had no input for as the client's, so through a stall
# here its ack can name one this client has not played. There is no prediction of
# that tick, and the live body is not it.
func test_an_ack_past_the_newest_prediction_corrects_nothing() -> void:
	for tick: int in WARMUP_TICKS:
		_tick(_client, _input_at(tick), true)
	var ahead := SkaterNetworkState.new()
	_client.fill_network_state(ahead)
	ahead.position += Vector3(0.0, 0.0, -0.5)
	ahead.last_processed_host_timestamp = 1.0 + float(WARMUP_TICKS + 4) * DT
	var before: Vector3 = _client.skater.global_position
	_client.reconcile(ahead)
	assert_eq(_client.skater.global_position, before)
