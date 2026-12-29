class_name PartySeats
extends RefCounted

# Where a party's players sit when it moves together: into free play or a custom
# lobby. Everyone gets his preferred position where it is open, the leader first.

const BOTH_SIDES: Array[int] = [0, 1]


# `peers` in the order they choose, `positions` each one's preferred position
# (PlayerRules.POSITION_NAMES), `sides` the teams they may sit on, kept level.
# Returns peer id -> Vector2i(team id, slot); who finds no seat is put in the
# gallery, and past that is left out.
static func seat(peers: Array[int], positions: Dictionary[int, int], team_size: int,
		sides: Array[int] = BOTH_SIDES) -> Dictionary[int, Vector2i]:
	var seats: Dictionary[int, Vector2i] = {}
	var taken: Dictionary[Vector2i, bool] = {}
	var counts: Array[int] = [0, 0]
	var watching: int = 0
	for peer_id: int in peers:
		var side: int = sides[0]
		for other: int in sides:
			if counts[other] < counts[side]:
				side = other
		if counts[side] >= team_size:
			if watching < GameRules.MAX_SPECTATORS:
				seats[peer_id] = Vector2i(GameRules.SPECTATOR_TEAM_ID, watching)
				watching += 1
			continue
		var spot: Vector2i = _open_seat(side, PlayerRules.preferred_slot(
				positions.get(peer_id, 0), team_size), team_size, taken)
		taken[spot] = true
		counts[side] += 1
		seats[peer_id] = spot
	return seats


# The size a lobby opens at for this many: the one asked for, unless they do not
# all fit on its ice.
static func lobby_team_size(players: int, preferred: int) -> int:
	for size: int in GameRules.TEAM_SIZE_OPTIONS:
		if size >= preferred and size * 2 >= players:
			return size
	return GameRules.TEAM_SIZE_OPTIONS.back()


static func _open_seat(side: int, wanted: int, team_size: int,
		taken: Dictionary[Vector2i, bool]) -> Vector2i:
	if not taken.has(Vector2i(side, wanted)):
		return Vector2i(side, wanted)
	for slot: int in team_size:
		if not taken.has(Vector2i(side, slot)):
			return Vector2i(side, slot)
	return Vector2i(side, wanted)
