class_name AnnouncedRelease
extends RefCounted

# Client: a shot or pass another player has settled but not yet let go, as the
# host's snapshots announce it (PuckNetworkState.release_ticks_left), held until the
# render instant reaches the tick it leaves on. PuckController plays it from there.

enum News {
	NOTHING,
	CALLED_OFF,  # the puck never left: he was stripped, or is holding it after all
	ANOTHER,     # a different release from the one played
}

var releaser_id: int = -1
# Host time at which the puck still sits at `position`, about to go: a tick ahead of
# the first snapshot that shows it in flight.
var leaves_at: float = 0.0
var position: Vector2 = Vector2.ZERO
var velocity: Vector3 = Vector3.ZERO
var is_slapper: bool = false
# A one-timer's: struck with nobody carrying the puck.
var off_loose_puck: bool = false
# Whether the puck has been drawn leaving on it.
var played: bool = false


func is_due(render_t: float) -> bool:
	return releaser_id != -1 and not played and render_t >= leaves_at


func clear() -> void:
	releaser_id = -1
	played = false


# Takes in the newest snapshot. `own_id`: this client's player, whose releases it
# predicts itself.
func note(state: PuckNetworkState, host_ts: float, own_id: int) -> News:
	if state.release_ticks_left > 0 and state.releaser_peer_id != own_id:
		var another: bool = played and state.releaser_peer_id != releaser_id
		if another:
			played = false
		releaser_id = state.releaser_peer_id
		leaves_at = host_ts + float(state.release_ticks_left - 1) * Constants.TICK_DURATION
		position = state.release_position
		velocity = state.release_velocity
		is_slapper = state.release_is_slapper
		off_loose_puck = state.carrier_peer_id == -1
		return News.ANOTHER if another else News.NOTHING
	if releaser_id == -1:
		return News.NOTHING
	if host_ts < leaves_at + 0.5 * Constants.TICK_DURATION or state.carrier_peer_id == releaser_id:
		var was_played: bool = played
		clear()
		return News.CALLED_OFF if was_played else News.NOTHING
	if not played:
		# It left before it could be played: the snapshot itself has the flight.
		clear()
	return News.NOTHING
