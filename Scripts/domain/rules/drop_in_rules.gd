class_name DropInRules

# Which seat somebody joining a match under way takes. Seats are (team id, slot).

const NONE := Vector2i(-1, -1)


# The side with fewer humans where it has a seat, then the slot the joiner likes
# to play, then the first.
static func pick(seats: Array[Vector2i], home_humans: int, away_humans: int,
		liked_slot: int) -> Vector2i:
	if seats.is_empty():
		return NONE
	var side: int = PlayerRules.assign_team(home_humans, away_humans)
	var on_side: Array[Vector2i] = seats.filter(
			func(seat: Vector2i) -> bool: return seat.x == side)
	if on_side.is_empty():
		on_side = seats
	for seat: Vector2i in on_side:
		if seat.y == liked_slot:
			return seat
	return on_side[0]
