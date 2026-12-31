class_name DropInRules

# Which seat somebody joining a match under way takes. Seats are (team id, slot).

const NONE := Vector2i(-1, -1)


# The side a party of this many should all go to: where some of it already is, or the
# one with fewer humans of those with room for it. -1 when neither has.
# `room` and `friends` are by side.
static func side_for_party(players: int, room: Array[int], friends: Array[int],
		home_humans: int, away_humans: int) -> int:
	var here: int = 0 if friends[0] >= friends[1] else 1
	if friends[here] > 0:
		return here if room[here] > 0 else -1
	var side: int = PlayerRules.assign_team(home_humans, away_humans)
	for candidate: int in [side, 1 - side]:
		if room[candidate] >= players:
			return candidate
	return -1


# On `side` where it has a seat, then the slot the joiner likes to play, then the
# first.
static func pick(seats: Array[Vector2i], side: int, liked_slot: int) -> Vector2i:
	if seats.is_empty():
		return NONE
	var on_side: Array[Vector2i] = seats.filter(
			func(seat: Vector2i) -> bool: return seat.x == side)
	if on_side.is_empty():
		on_side = seats
	for seat: Vector2i in on_side:
		if seat.y == liked_slot:
			return seat
	return on_side[0]
