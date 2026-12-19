class_name NudgeHarness
extends RefCounted

# One real carrier on the host's own path: SkaterController, Skater, Puck and
# PuckController ticked in the live order, the puck on the analytic drive and
# picked up by the host's present-time detection. He skates up to a speed,
# swings the blade, taps the nudge mid-swing, and then plays the puck as a
# player does: the cursor on it, at once or once it has run, skating on or
# after it. Read by test_nudge_comes_back.gd and the nudge table.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PEER_ID: int = 2
# The host's clock (SimClock, which the puck's cooldowns and the grab's checks
# both read) is held and stepped a tick at a time, so a run is the same run at
# any wall-clock speed.
const TICK_US: int = 1000000 / Constants.PHYSICS_TICK
# Up ice from the defensive end, so a top-speed run stays clear of the boards.
const START := Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 18.0)
const UP_ICE := Vector2(0.0, -1.0)
# Ticks the cursor holds each end of the swing: long enough for the blade to
# arrive and stand at the start, and to be mid-swing at the tap.
const SWING_SET_TICKS: int = 30
const SWING_TAP_TICKS: int = 4

# The grid the gate and the table both run.
const STRIDES: Array[float] = [0.0, 0.35, 0.7, 1.0]
const SWINGS: Dictionary[String, Array] = {
	"still": [Vector2(0.0, 1.6), Vector2(0.0, 1.6)],
	"left to right": [Vector2(-1.2, 1.4), Vector2(1.2, 1.4)],
	"right to left": [Vector2(1.2, 1.4), Vector2(-1.2, 1.4)],
	"push ahead": [Vector2(0.0, 0.9), Vector2(0.0, 2.4)],
	"pull back": [Vector2(0.0, 2.4), Vector2(0.0, 0.9)],
}
const THENS: Array[String] = ["on", "after", "coast"]


class HostStub:
	extends Node

	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false


class Spec:
	var stride: float = 1.0          # share of full stick held up ice through the run-up
	var backward: bool = false       # facing down ice as he skates up it
	var runup_s: float = 2.5
	# The cursor's two ends of the swing, metres off the skater: x to his
	# right, y in front of him, whichever way he faces. Equal ends are a still
	# blade.
	var swing_from := Vector2(0.0, 1.6)
	var swing_to := Vector2(0.0, 1.6)
	# After the tap: "on" skates on as he was, "after" skates at the puck,
	# "coast" lets go of the stick.
	var then: String = "on"
	# How long after the tap he leaves the puck alone (cursor where the swing
	# ended) before he reaches for it.
	var reach_after_s: float = 0.0
	var watch_s: float = 3.0


class Result:
	var speed: float = 0.0           # m/s at the tap
	# His facing along his travel at the tap: 1 skating forward, -1 backward.
	var facing_along: float = 0.0
	var tapped: bool = false
	# The tap in his own frame, m/s: x to his right, -z in front of him.
	var tap := Vector3.ZERO
	var back: bool = false           # the puck came back onto his blade
	var back_s: float = 0.0          # s from the tap to that
	var far_m: float = 0.0           # the furthest the puck got from his blade before then


var _host: Node = null
var _skater: Skater = null
var _controller: SkaterController = null
var _puck: Puck = null
var _pc: PuckController = null
var _input := InputState.new()
var _clock_held_us: int = 0
var _clock_hold_started_us: int = -1
var _nudges: Array[Vector3] = []
# 1 facing up ice, -1 down it: the sign that turns his frame into the rink's.
var _front: float = 1.0


# `host` holds the nodes; they are freed with it.
func _init(host: Node) -> void:
	_host = host


func spec_for(stride: float, swing: String, then: String, reach_after_s: float,
		backward: bool = false) -> Spec:
	var spec := Spec.new()
	spec.stride = stride
	spec.backward = backward
	spec.swing_from = SWINGS[swing][0]
	spec.swing_to = SWINGS[swing][1]
	spec.then = then
	spec.reach_after_s = reach_after_s
	return spec


func run(spec: Spec) -> Result:
	_build(spec.backward)
	var result := Result.new()
	var move: Vector2 = UP_ICE * spec.stride
	for i: int in roundi(spec.runup_s / DT):
		_tick(move, _cursor(spec.swing_from))
	for i: int in SWING_SET_TICKS:
		_tick(move, _cursor(spec.swing_from))
	for i: int in SWING_TAP_TICKS:
		_tick(move, _cursor(spec.swing_to))
	result.speed = Vector2(_skater.velocity.x, _skater.velocity.z).length()
	var carry := Vector3(_skater.velocity.x, 0.0, _skater.velocity.z)
	if result.speed > 0.0:
		result.facing_along = _skater.get_facing().dot(
				Vector2(carry.x, carry.z) / result.speed)
	_input.stick_lift_pressed = true
	_tick(move, _cursor(spec.swing_to))
	result.tapped = not _nudges.is_empty() and _puck.carrier == null
	if not result.tapped:
		_teardown()
		return result
	result.tap = (_nudges[0] - carry) * Vector3(_front, 1.0, _front)
	for i: int in roundi(spec.watch_s / DT):
		var puck_at: Vector3 = _puck.get_puck_position()
		var to_puck := Vector2(puck_at.x - _skater.global_position.x,
				puck_at.z - _skater.global_position.z)
		var steer: Vector2 = move
		if spec.then == "after":
			steer = to_puck.normalized()
		elif spec.then == "coast":
			steer = Vector2.ZERO
		var reaching: bool = float(i) * DT >= spec.reach_after_s
		_tick(steer if reaching or spec.then != "after" else move,
				puck_at if reaching else _cursor(spec.swing_to))
		if _puck.carrier == _skater:
			result.back = true
			result.back_s = float(i + 1) * DT
			break
		result.far_m = maxf(result.far_m,
				_skater.get_blade_contact_global().distance_to(_puck.get_puck_position()))
	_teardown()
	return result


# A point `off` (x to his right, y in front of him) of the skater.
func _cursor(off: Vector2) -> Vector3:
	return _skater.global_position + Vector3(off.x, 0.0, -off.y) * _front


func _tick(move: Vector2, cursor: Vector3) -> void:
	SimClock._held_us -= TICK_US
	_input.delta = DT
	_input.host_timestamp = NetworkManager.local_time()
	_input.move_vector = move
	_input.mouse_world_pos = Vector3(cursor.x, 0.0, cursor.z)
	_controller._process_input(_input, DT)
	_skater._physics_process(DT)
	_puck._physics_process(DT)
	_pc._physics_process(DT)
	_input.stick_lift_pressed = false


func _build(backward: bool) -> void:
	_front = -1.0 if backward else 1.0
	_clock_held_us = SimClock._held_us
	_clock_hold_started_us = SimClock._hold_started_us
	SimClock.hold()
	_nudges.clear()
	_input = InputState.new()
	_puck = PUCK_SCENE.instantiate() as Puck
	_host.add_child(_puck)
	_puck.set_physics_process(false)
	_puck.set_process(false)
	_skater = SKATER_SCENE.instantiate() as Skater
	_host.add_child(_skater)
	_skater.global_position = START
	_skater.set_physics_process(false)
	_skater.set_process(false)
	var state := HostStub.new()
	_skater.add_child(state)
	_controller = SkaterController.new()
	_skater.add_child(_controller)
	_controller.setup(_skater, _puck, state)
	_controller.set_process(false)
	_controller.set_physics_process(false)
	_pc = PuckController.new()
	_skater.add_child(_pc)
	_pc.set_physics_process(false)
	_pc.set_process(false)
	_pc.setup(_puck, true)
	_pc.set_team_id_by_skater({_skater: 0})
	_pc.set_skater_getter(func() -> Array: return [_skater])
	_pc.set_peer_id_resolver(func(_s: Skater) -> int: return PEER_ID)
	_pc.puck_picked_up_by.connect(func(_peer: int, settle_s: float, feed: Vector2) -> void:
		_controller.on_puck_picked_up_network(_controller.settle_deadline_ms(settle_s), feed))
	_pc.puck_released_by_carrier.connect(func(_peer: int) -> void:
		_controller.on_puck_released_network())
	_controller.nudge_requested.connect(func(velocity: Vector3) -> void:
		_nudges.append(velocity)
		_puck.nudge(velocity))
	# Set, not left to the scene: a skater keeps the line he strides off on,
	# forward or backward, for as long as the cursor stays in his reach.
	_controller.teleport_to(START, UP_ICE * _front)
	_puck.set_carrier(_skater)
	_controller.on_puck_picked_up_network()


func _teardown() -> void:
	SimClock._held_us = _clock_held_us
	SimClock._hold_started_us = _clock_hold_started_us
	_puck.free()
	_skater.free()
