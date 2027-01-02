class_name PuckNetworkState

var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var carrier_peer_id: int = -1
# The shot or pass already settled but still on its way to the ice
# (SkaterController.fill_committed_release), so a client can play it on the tick
# it leaves. Ticks from this snapshot to the first one that shows it in flight, 0
# with none; then who lets it go, where the puck sits and how it leaves.
var release_ticks_left: int = 0
var releaser_peer_id: int = -1
var release_position: Vector2 = Vector2.ZERO
var release_velocity: Vector3 = Vector3.ZERO
var release_is_slapper: bool = false
var host_timestamp: float = 0.0  # host-only, not serialized

func to_array() -> Array:
	return [
		position,
		velocity,
		carrier_peer_id
	]

func copy_from(s: PuckNetworkState) -> void:
	position = s.position
	velocity = s.velocity
	carrier_peer_id = s.carrier_peer_id
	copy_release_from(s)
	host_timestamp = s.host_timestamp


func copy_release_from(s: PuckNetworkState) -> void:
	release_ticks_left = s.release_ticks_left
	releaser_peer_id = s.releaser_peer_id
	release_position = s.release_position
	release_velocity = s.release_velocity
	release_is_slapper = s.release_is_slapper


static func from_array(data: Array) -> PuckNetworkState:
	var state := PuckNetworkState.new()
	state.position = data[0]
	state.velocity = data[1]
	state.carrier_peer_id = data[2]
	return state
