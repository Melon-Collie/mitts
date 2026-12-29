class_name WarmupController
extends SkaterController

# Skates a real Skater round the pregame loop (WarmupRules), handling his own
# puck, with no match on: the lobby's skaters. He is driven through the live tick
# a human's input goes through, so what is on the ice is the game's own skating.

# The puck is worked from side to side this far ahead of him.
const _HANDLE_AHEAD_M: float = 1.5
const _HANDLE_WIDTH_M: float = 0.32
const _HANDLE_HZ_MIN: float = 0.45
const _HANDLE_HZ_MAX: float = 1.1
const _LANE_M: float = 0.9
const _LANE_MAX_M: float = 2.5
# Leaving, he makes for the gate, and is off once this close to it.
const _GATE_REACH_M: float = 1.6


# What a controller asks of the match around it, when there is none.
class NoMatch extends Node:
	func is_host() -> bool:
		return true

	func is_movement_locked() -> bool:
		return false

	func is_contact_suspended() -> bool:
		return true


var team_id: int = 0
# His place in his team's spacing.
var place_index: int = 0
var place_count: int = 1
# Seconds since his team's first man stepped on, at the gate.
var time_s: float = 0.0
# Everyone on the ice, himself included.
var on_ice: Array[Skater] = []
var leaving: bool = false

var _input := InputState.new()
var _lane: float = 0.0
var _handle_hz: float = 0.0


# How he skates it, his own and the same every time.
func set_style(style_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = style_seed
	_lane = rng.randf_range(-_LANE_M, _LANE_M)
	_handle_hz = rng.randf_range(_HANDLE_HZ_MIN, _HANDLE_HZ_MAX)


func face(direction: Vector2) -> void:
	_pose.facing = direction
	skater.set_facing(direction)


# Where a team's players step on and off: its bench, inside the boards.
static func gate(for_team: int) -> Vector2:
	return Vector2(GameRules.INNER_HALF_WIDTH - 0.8,
			ArenaRinksideLayout.BENCH_CENTER_Z * (1.0 if for_team == 0 else -1.0))


func is_off() -> bool:
	return leaving and _at().distance_to(gate(team_id)) < _GATE_REACH_M


func _physics_process(delta: float) -> void:
	skater.capture_prev_blade_contact()
	time_s += delta
	var velocity := Vector2(skater.velocity.x, skater.velocity.z)
	_input.delta = delta
	_input.host_timestamp += delta
	if leaving:
		_input.move_vector = _at().direction_to(gate(team_id))
	else:
		var lane: float = _lane
		for other: Skater in on_ice:
			if other != skater:
				lane += WarmupRules.swing_wide(team_id, _at(), velocity,
						Vector2(other.global_position.x, other.global_position.z))
		_input.move_vector = WarmupRules.move_for(team_id, _at(), velocity,
				clampf(lane, -_LANE_MAX_M, _LANE_MAX_M), WarmupRules.place(
				WarmupRules.angle_at(team_id, gate(team_id)), time_s, place_index, place_count))
	var ahead: Vector2 = velocity.normalized() if velocity.length() > 1.0 \
			else skater.get_facing()
	var hands: Vector2 = ahead * _HANDLE_AHEAD_M \
			+ ahead.orthogonal() * sin(TAU * _handle_hz * time_s) * _HANDLE_WIDTH_M
	_input.mouse_world_pos = Vector3(skater.global_position.x + hands.x, 0.0,
			skater.global_position.z + hands.y)
	_process_input(_input, delta)


func _at() -> Vector2:
	return Vector2(skater.global_position.x, skater.global_position.z)
