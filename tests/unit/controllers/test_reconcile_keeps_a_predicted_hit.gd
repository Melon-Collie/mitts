extends GutTest

# A client predicts the stagger and the fall of a check it takes, and of a crash
# into the boards. A reconcile for an ack from before the hit starts from a host
# state without either, so the replay has to deliver them again
# (LocalController._replay_absorb_contact, and _absorb_board_slam in its loop) or he stands
# back up until the ack passes the hit.

const DT: float = Constants.TICK_DURATION
const TICKS: int = 24
# The acked input: before either contact.
const ACK_TICK: int = 2


class StubGameState extends Node:
	func is_host() -> bool:
		return false

	func is_movement_locked() -> bool:
		return false


var _ctrl: LocalController = null
var _me: Skater = null
var _other: Skater = null
var _remote: RemoteController = null
# Him as the host has him, and as its snapshot of the acked tick does.
var _other_at: Vector3 = Vector3.ZERO
var _other_velocity: Vector3 = Vector3.ZERO
var _his_acked: SkaterNetworkState = null


func _spawn(at: Vector3) -> Skater:
	var skater: Skater = load("res://Scenes/Skater.tscn").instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = at
	skater.set_facing(Vector2(0.0, -1.0))
	skater.set_process(false)
	skater.set_physics_process(false)
	return skater


func _build(at: Vector3, other_at: Vector3, other_velocity: Vector3) -> void:
	var puck: Puck = load("res://Scenes/Puck.tscn").instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.global_position = Vector3(0.0, 0.0, 20.0)
	_me = _spawn(at)
	_other = _spawn(other_at)
	_other_at = other_at
	_other_velocity = other_velocity
	_other.hit_committed = true
	_other.weight = 1.2
	var state := StubGameState.new()
	add_child_autofree(state)
	_ctrl = load("res://Scenes/LocalController.tscn").instantiate() as LocalController
	add_child_autofree(_ctrl)
	_ctrl.setup(_me, puck, state)
	_ctrl.set_process(false)
	_ctrl.set_physics_process(false)
	_me.is_local_skater = true
	_me.set_skater_collision_provider(func() -> Array: return [_me, _other])
	_other.set_skater_collision_provider(func() -> Array: return [_me, _other])
	_remote = RemoteController.new()
	add_child_autofree(_remote)
	_remote.setup(_other, puck, state)
	_remote.set_physics_process(false)
	_other.contact_predicted.connect(func(sep: Vector3, dvel: Vector3) -> void:
		_other_at += sep
		_other_velocity += dvel)
	var forecasts: Array[ContactForecast] = [_remote.forecast]
	_ctrl.set_forecasts_provider(func() -> Array[ContactForecast]: return forecasts)


func _place_other() -> void:
	_other.velocity = _other_velocity
	_other.global_position = _other_at


# Runs the live ticks and returns the host's state at the ack.
func _run_live() -> SkaterNetworkState:
	var acked := SkaterNetworkState.new()
	for tick: int in range(1, TICKS + 1):
		var input := InputState.new()
		input.delta = DT
		input.host_timestamp = float(tick) * DT
		input.mouse_world_pos = _me.global_position + Vector3(0.0, 0.0, -3.0)
		_ctrl._input_history.append(input)
		_other_velocity = _remote.stride_from(SkaterNetworkState.new(), _other_velocity, tick)
		_other_at += _other_velocity * DT
		_place_other()
		_ctrl._process_input(input, DT)
		_me._physics_process(DT)
		_place_other()
		_other._resolve_player_collisions()
		if tick == ACK_TICK:
			_ctrl.fill_network_state(acked)
			acked.last_processed_host_timestamp = input.host_timestamp
			_his_acked = SkaterNetworkState.new()
			_his_acked.position = _other_at
			_his_acked.velocity = _other_velocity
			_his_acked.hit_committed = true
	return acked


# Far enough off the prediction to force the snap, too little to miss the hit.
func _reconcile(acked: SkaterNetworkState) -> void:
	acked.position += Vector3(0.0, 0.0, 0.08)
	_remote.apply_network_state(_his_acked, float(ACK_TICK) * DT)
	_remote.forecast.begin()
	_ctrl.reconcile(acked)


func test_a_check_taken_after_the_ack_still_floors_him() -> void:
	_build(Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0),
			Vector3(-1.6, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0), Vector3(14.0, 0.0, 0.0))
	var acked: SkaterNetworkState = _run_live()
	assert_eq(acked.stagger_timer, 0.0, "the control: the ack is from before the hit")
	var stagger: float = _ctrl.stagger_timer
	var knockdown: float = _ctrl.knockdown_timer
	assert_gt(stagger, 0.0, "the control: he was staggered")
	assert_gt(knockdown, 0.0, "the control: and put down")
	_reconcile(acked)
	assert_almost_eq(_ctrl.stagger_timer, stagger, 0.05, "the replay staggers him again")
	assert_almost_eq(_ctrl.knockdown_timer, knockdown, 0.05, "and puts him down again")


func test_a_crash_into_the_boards_after_the_ack_still_staggers_him() -> void:
	_build(Vector3(GameRules.RINK_HALF_WIDTH - 1.2, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0),
			Vector3(-8.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0), Vector3.ZERO)
	_me.velocity = Vector3(9.0, 0.0, 0.0)
	var acked: SkaterNetworkState = _run_live()
	assert_eq(acked.stagger_timer, 0.0, "the control: the ack is from before the crash")
	var stagger: float = _ctrl.stagger_timer
	assert_gt(stagger, 0.0, "the control: the boards staggered him")
	watch_signals(_ctrl)
	_reconcile(acked)
	assert_almost_eq(_ctrl.stagger_timer, stagger, 0.05, "the replay staggers him again")
	assert_signal_not_emitted(_ctrl, "crashed_into_boards", "without the crash being shown twice")
