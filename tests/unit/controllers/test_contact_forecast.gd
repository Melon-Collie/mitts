extends GutTest

# Two skaters against each other over a link, with the host's pair and a
# client's side by side in one process: the client plays its own skater at once
# and forecasts the other (ContactForecast), the host plays the same inputs when
# it gets to them, and the client is held against it (LocalController.reconcile).
# The other skater's inputs never change, so what a correction here is about is
# the contact.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const LOCAL_SCENE: PackedScene = preload("res://Scenes/LocalController.tscn")
const DT: float = Constants.TICK_DURATION
const START_S: float = 100.0
const LEAD_TICKS: int = 4
const TRIP_TICKS: int = 2
const TICKS: int = 150
const LBS: int = 201


class StubGameState extends Node:
	var host: bool = false

	func is_host() -> bool:
		return host

	func is_movement_locked() -> bool:
		return false


class StubClock extends RefCounted:
	var is_ready: bool = true
	var now: float = START_S
	var rtt_ms: float = 40.0
	var latest_rtt_ms: float = 40.0

	func estimated_host_time() -> float:
		return now

	func current_input_lead_s() -> float:
		return LEAD_TICKS * DT


# One skater of the pair: where he starts, his stride, and whether he has the
# check button down.
class Man:
	var at: Vector3
	var stride: Vector2
	var speed: float
	var commits: bool

	func _init(at_z: float, along_z: float, going: float, committed: bool, at_x: float = 0.0) -> void:
		at = Vector3(at_x, GameRules.FACEOFF_SPAWN_HEIGHT, at_z)
		stride = Vector2(0.0, along_z)
		speed = going
		commits = committed

	func faces(fallback: float) -> Vector2:
		return stride if stride != Vector2.ZERO else Vector2(0.0, fallback)


class Outcome:
	var touched: bool = false
	var corrections: int = 0
	var worst_error_m: float = 0.0


var _clock: StubClock = null
var _host_me: SkaterController = null
var _host_him: SkaterController = null
var _me: LocalController = null
var _him: RemoteController = null
var _client_state: StubGameState = null
var _puck: Puck = null


func before_each() -> void:
	_clock = StubClock.new()
	NetworkManager._clock_sync = _clock
	_puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_puck.global_position = Vector3(10.0, 0.0, 28.0)
	var host_state := StubGameState.new()
	host_state.host = true
	add_child_autofree(host_state)
	_client_state = StubGameState.new()
	add_child_autofree(_client_state)
	_host_me = _control(SkaterController.new(), host_state)
	_host_him = _control(SkaterController.new(), host_state)
	_host_me.skater.is_host_machine = true
	_host_him.skater.is_host_machine = true
	_pair(_host_me.skater, _host_him.skater)
	_me = _control(LOCAL_SCENE.instantiate() as LocalController, _client_state) as LocalController
	_me.skater.is_local_skater = true
	_him = _control(RemoteController.new(), _client_state) as RemoteController
	_pair(_me.skater, _him.skater)
	var forecasts: Array[ContactForecast] = [_him.forecast]
	_me.set_forecasts_provider(func() -> Array[ContactForecast]: return forecasts)


func after_each() -> void:
	NetworkManager._clock_sync = null


func _control(ctrl: SkaterController, state: Node) -> SkaterController:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.set_physics_process(false)
	skater.set_process(false)
	add_child_autofree(ctrl)
	ctrl.setup(skater, _puck, state)
	ctrl.apply_attributes(PlayerAttributes.new(PlayerAttributes.HEIGHT_MEDIUM, LBS,
			PlayerAttributes.PROFILE_STABILITY))
	ctrl.set_physics_process(false)
	ctrl.set_process(false)
	return ctrl


func _pair(a: Skater, b: Skater) -> void:
	var both: Array = [a, b]
	a.set_skater_collision_provider(func() -> Array: return both)
	b.set_skater_collision_provider(func() -> Array: return both)
	a.collision_tiebreak_id = 1
	b.collision_tiebreak_id = 2


func _place(ctrl: SkaterController, man: Man, fallback: float) -> void:
	var facing: Vector2 = man.faces(fallback)
	ctrl.skater.global_position = man.at
	ctrl.skater.velocity = Vector3(facing.x, 0.0, facing.y) * man.speed
	ctrl._pose.facing = facing
	ctrl.skater.set_facing(facing)


func _input_of(man: Man, fallback: float, tick: int) -> InputState:
	var facing: Vector2 = man.faces(fallback)
	var i := InputState.new()
	i.delta = DT
	i.host_timestamp = START_S + tick * DT
	i.move_vector = man.stride
	i.mouse_world_pos = man.at + Vector3(facing.x, 0.0, facing.y) * 60.0
	i.hit_held = man.commits
	return i


func _snapshot(ctrl: SkaterController, ack: float) -> SkaterNetworkState:
	var state := SkaterNetworkState.new()
	ctrl.fill_network_state(state)
	state.shot_state = ctrl._sm.get_state() as int
	state.last_processed_host_timestamp = ack
	return state


# Plays the pair out, the host playing the client's inputs `late` ticks past
# their stamps.
func _play(me: Man, him: Man, late: int = 0) -> Outcome:
	_place(_host_me, me, 1.0)
	_place(_me, me, 1.0)
	_place(_host_him, him, -1.0)
	_place(_him, him, -1.0)
	var out := Outcome.new()
	var predicted: Dictionary[int, Vector3] = {}
	var wire: Array = []
	for tick: int in range(-LEAD_TICKS, TICKS):
		_clock.now = START_S + tick * DT
		if tick >= 0:
			_host_tick(me, him, tick, late, wire)
			var played: int = tick - late
			if predicted.has(played):
				out.worst_error_m = maxf(out.worst_error_m,
						predicted[played].distance_to(_host_me.skater.global_position))
			var gap: float = _host_me.skater.global_position.distance_to(
					_host_him.skater.global_position) - _host_me.skater.collision_radius() \
					- _host_him.skater.collision_radius()
			out.touched = out.touched or PressRules.touching(gap)
		while not wire.is_empty() and (wire[0][0] as int) <= tick:
			var packet: Array = wire.pop_front()
			_him.apply_network_state(packet[2] as SkaterNetworkState, packet[1] as float)
			_me.last_reconcile_error = -1.0
			_me.reconcile(packet[3] as SkaterNetworkState)
			if _me.last_reconcile_error >= 0.0:
				out.corrections += 1
		_client_tick(_input_of(me, 1.0, tick + LEAD_TICKS))
		predicted[tick + LEAD_TICKS] = _me.skater.global_position
	return out


func _host_tick(me: Man, him: Man, tick: int, late: int, wire: Array) -> void:
	var played: int = tick - late
	if played >= 0:
		_host_me._process_input(_input_of(me, 1.0, played), DT)
	_host_him._process_input(_input_of(him, -1.0, tick), DT)
	if played >= 0:
		_host_me.skater._physics_process(DT)
	_host_him.skater._physics_process(DT)
	if tick % 2 == 0 and played >= 0:
		wire.append([tick + TRIP_TICKS, START_S + tick * DT, _snapshot(_host_him, 0.0),
				_snapshot(_host_me, START_S + played * DT)])


# LocalController._step_tick's own order, without its input gathering.
func _client_tick(input: InputState) -> void:
	_me.skater.capture_prev_blade_contact()
	_me.skater.visual_offset = Vector3.ZERO
	_me._current_input = input
	_me._input_history.append(input)
	_me._start_forecasts()
	_me._fill_press_body(_me._forecast_me, _me.skater.global_position, _me.skater.velocity)
	_me._process_input(input, DT)
	_me._step_forecasts(input.host_timestamp)
	_me._snapshot_pending = true
	if _him.get_buffer_depth() > 0:
		_him._interpolate(DT)
	_me.skater._physics_process(DT)
	_him.skater._physics_process(DT)


func test_two_men_pushing_need_next_to_no_correcting() -> void:
	var out: Outcome = _play(Man.new(-1.6, 1.0, 0.0, true), Man.new(0.0, -1.0, 0.0, true))
	assert_true(out.touched, "the control: they met")
	assert_lt(out.corrections, 2)
	assert_lt(out.worst_error_m, 0.05)


func test_nor_when_the_host_plays_the_inputs_late() -> void:
	var out: Outcome = _play(Man.new(-1.6, 1.0, 0.0, true), Man.new(0.0, -1.0, 0.0, true), 2)
	assert_true(out.touched, "the control: they met")
	assert_lt(out.corrections, 2)
	assert_lt(out.worst_error_m, 0.05)


func test_nor_two_men_skating_into_each_other_off_the_button() -> void:
	var out: Outcome = _play(Man.new(-1.6, 1.0, 0.0, false), Man.new(0.0, -1.0, 0.0, false))
	assert_true(out.touched, "the control: they met")
	assert_lt(out.corrections, 2)


func test_a_hit_is_corrected_and_done_with() -> void:
	var out: Outcome = _play(Man.new(-4.0, 1.0, 7.0, true), Man.new(3.0, -1.0, 3.0, false, 0.15))
	assert_true(out.touched, "the control: they met")
	assert_lt(out.corrections, 4, "no echo of it in the snapshots that follow")


# ── The forecast itself ──────────────────────────────────────────────────────

func _heard_from(state: SkaterNetworkState) -> ContactForecast:
	state.facing = Vector2(0.0, -1.0)
	_him.apply_network_state(state, _clock.now)
	_him.skater.global_position = state.position
	_him.forecast.begin()
	return _him.forecast


func test_a_contact_is_laid_again_until_the_host_has_played_it() -> void:
	var f: ContactForecast = _heard_from(SkaterNetworkState.new())
	f.step(null, 1.0)
	f.take_contact(Vector3(0.0, 0.0, 0.05), Vector3(0.0, 0.0, 4.0))
	f.begin()
	f.step(null, 1.0)
	f.relay_contacts()
	assert_almost_eq(f.velocity.z, 4.0, 0.001)
	assert_almost_eq(f.position.z, 0.05, 0.001)
	f.confirm_contacts(1.0)
	f.begin()
	f.step(null, 1.0)
	f.relay_contacts()
	assert_almost_eq(f.velocity.z, 0.0, 0.001, "the snapshot of that ack has it")


func test_a_downed_man_sheds_the_hit_sliding() -> void:
	var state := SkaterNetworkState.new()
	state.knockdown_timer = 2.0
	state.velocity = Vector3(0.0, 0.0, 3.0)
	var f: ContactForecast = _heard_from(state)
	f.step(null, 1.0)
	assert_almost_eq(f.velocity.z, 3.0 - _him.knockdown_friction * DT, 0.001)


func test_a_man_down_is_not_pushed_but_a_standing_one_is() -> void:
	var state := SkaterNetworkState.new()
	var touching := Vector3(0.0, 0.0, _me.skater.collision_radius() + _him.skater.collision_radius())
	state.position = touching
	_place(_me, Man.new(0.0, 1.0, 0.0, true), 1.0)
	_me._process_input(_input_of(Man.new(0.0, 1.0, 0.0, true), 1.0, 0), DT)
	_me._fill_press_body(_me._forecast_me, Vector3.ZERO, Vector3.ZERO)
	var f: ContactForecast = _heard_from(state)
	f.step(_me._forecast_me, 1.0)
	assert_gt(f.velocity.z, 0.01, "driven off")
	_him.skater.is_knocked_down = true
	f.begin()
	f.step(_me._forecast_me, 1.0)
	assert_almost_eq(f.velocity.z, 0.0, 0.0001)


func test_only_a_man_near_and_lately_heard_from_is_forecast() -> void:
	var f: ContactForecast = _heard_from(SkaterNetworkState.new())
	assert_true(f.wanted(Vector3(0.0, 0.0, 1.0)))
	assert_false(f.wanted(Vector3(0.0, 0.0, ContactForecast.NEAR_M + 0.1)))
	_clock.now += 1.0
	assert_false(f.wanted(Vector3(0.0, 0.0, 1.0)), "the snapshots have stopped")


# His controller may come round before the local one has stepped him this tick.
func test_he_starts_the_tick_at_one_place_whichever_controller_runs_first() -> void:
	var state := SkaterNetworkState.new()
	state.velocity = Vector3(0.0, 0.0, 5.0)
	var f: ContactForecast = _heard_from(state)
	f.step(null, 1.0)
	var before_it: Vector3 = f.position_before_move()
	f.step(null, 1.0 + DT)
	f.mark_on_live_tick()
	assert_almost_eq(before_it.z, f.position_before_move().z, 0.002)


func test_a_hit_he_drives_into_the_local_skater_reaches_his_forecast() -> void:
	var state := SkaterNetworkState.new()
	state.position = Vector3(0.0, 0.0, 0.6)
	state.velocity = Vector3(0.0, 0.0, -6.0)
	var f: ContactForecast = _heard_from(state)
	_him.skater.global_position = state.position
	_him.skater.velocity = state.velocity
	_me.skater.global_position = Vector3.ZERO
	_me.skater.velocity = Vector3.ZERO
	_him.skater._resolve_player_collisions()
	assert_gt(f.velocity.z, -6.0, "he lost speed to it")
	assert_gt(f.position.z, 0.6, "and was pushed out")


# Every snapshot steps him through the window again, which is not time passing.
func test_starting_over_does_not_run_down_how_lately_he_was_hit() -> void:
	var f: ContactForecast = _heard_from(SkaterNetworkState.new())
	assert_false(f.was_just_hit())
	f.take_contact(Vector3.ZERO, Vector3(0.0, 0.0, 1.0))
	for _restart: int in 10:
		f.begin()
		for k: int in 10:
			f.step(null, float(k))
	assert_true(f.was_just_hit())
