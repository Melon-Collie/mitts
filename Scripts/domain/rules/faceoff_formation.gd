class_name FaceoffFormation

# Casts the men a team has on the ice into a faceoff's spots. A spot is named
# by the seat whose place it is (PlayerRules.POSITION_NAMES), so a man cast
# into spot `s` lines up at PlayerRules.faceoff_position(team, s, ...).
#
# The dot is filled first. After it come the two hash marks, which cost the
# draw's scramble left empty: the wing spots anywhere but a team's own 5v5 end
# zone, where PlayerRules.faceoff_position gives the boards one to a
# defenseman. Then the middle behind them. Being cast up or back changes where
# a man stands at the drop and nothing else about him.

const NO_SPOT: int = -1
const CENTER_SPOT: int = 0
const _WING_SPOTS: Array[int] = [1, 2]
const _DEFENSE_SPOTS: Array[int] = [3, 4]

# What a man out of his own spot gives up. Playing the other line is a job
# every skater can do; crossing the ice puts him on his wrong side of it.
const _OTHER_LINE_COST: int = 1
const _OTHER_SIDE_COST: int = 2


static func seat_bit(seat: int) -> int:
	return 1 << seat


# The seat that takes the draw: the lowest one on the ice, so the centre, then
# a winger, and a defenseman only with no forward left. NO_SPOT for no men.
static func draw_taker(on_ice: int) -> int:
	for seat: int in PlayerRules.MAX_PER_TEAM:
		if (on_ice & seat_bit(seat)) != 0:
			return seat
	return NO_SPOT


# The spot each seat takes at `dot`, indexed by seat; NO_SPOT for a seat not on
# the ice. `on_ice` is a bitmask of seats (seat_bit).
static func cast(on_ice: int, team_id: int, dot: Vector2,
		team_size: int) -> PackedInt32Array:
	var spots := PackedInt32Array()
	spots.resize(PlayerRules.MAX_PER_TEAM)
	spots.fill(NO_SPOT)
	var drawer: int = draw_taker(on_ice)
	if drawer == NO_SPOT:
		return spots
	spots[drawer] = CENTER_SPOT
	var men: Array[int] = []
	for seat: int in range(drawer + 1, PlayerRules.MAX_PER_TEAM):
		if (on_ice & seat_bit(seat)) != 0:
			men.append(seat)
	var own_dir: float = PlayerRules.own_goal_dir(team_id)
	var end: float = signf(dot.y) * own_dir \
			if team_size >= 5 and absf(dot.y) > GameRules.BLUE_LINE_Z else 0.0
	var boards: float = signf(dot.x)
	var filled_first: Array[int] = _filled_first(
			end, boards, own_dir, men)
	filled_first.resize(mini(filled_first.size(), men.size()))
	# In our own end the boards-side winger's spot is the inside hash mark, in
	# front of the net: neither side of the ice is the wrong one for it.
	var middle_spot: int = _on_side(_WING_SPOTS, boards, own_dir) if end > 0.0 else NO_SPOT
	var best: Array[int] = []
	_seat_cheapest(men, filled_first, middle_spot, [], 0, best, [_COST_LIMIT])
	for i: int in men.size():
		spots[men[i]] = best[i]
	return spots


const _COST_LIMIT: int = 1 << 16


# The spots a short team fills before any other, in order. `end` is +1 at a
# draw in our own 5v5 end, -1 in theirs, 0 anywhere else.
static func _filled_first(end: float, boards: float, own_dir: float,
		men: Array[int]) -> Array[int]:
	var inside_defense: int = _on_side(_DEFENSE_SPOTS, -boards, own_dir)
	if end > 0.0:
		return [_on_side(_DEFENSE_SPOTS, boards, own_dir),
				_on_side(_WING_SPOTS, boards, own_dir), inside_defense]
	var wings: Array[int] = _WING_SPOTS.duplicate()
	# One man for the two of them takes his own side's.
	if men.size() == 1 and PlayerRules.home_side_x(men[0], 1.0) \
			!= PlayerRules.home_side_x(wings[0], 1.0):
		wings.reverse()
	if end < 0.0:
		# A lone defenseman back takes the middle of the line, not the wall.
		wings.append(inside_defense)
	return wings


static func _on_side(pair: Array[int], side_x: float, own_dir: float) -> int:
	return pair[0] if PlayerRules.home_side_x(pair[0], own_dir) == side_x else pair[1]


# Tries every way to stand `men` in the spots off the dot that fills
# `filled_first`, and leaves the cheapest in `best` (indexed as `men`), its cost
# in `best_cost[0]`. A man is tried in his own spot first, so of two casts that
# cost the same the lower seats keep their own.
static func _seat_cheapest(men: Array[int], filled_first: Array[int],
		middle_spot: int, taken: Array[int], cost: int, best: Array[int],
		best_cost: Array[int]) -> void:
	if cost >= best_cost[0]:
		return
	if taken.size() == men.size():
		if filled_first.all(taken.has):
			best_cost[0] = cost
			best.assign(taken)
		return
	var seat: int = men[taken.size()]
	for i: int in PlayerRules.MAX_PER_TEAM:
		var spot: int = seat if i == 0 else i
		if taken.has(spot) or (i == seat and i != 0):
			continue
		taken.append(spot)
		_seat_cheapest(men, filled_first, middle_spot, taken,
				cost + _move_cost(seat, spot, middle_spot), best, best_cost)
		taken.pop_back()


static func _move_cost(seat: int, spot: int, middle_spot: int) -> int:
	var cost: int = 0
	if PlayerRules.is_defense_slot(seat) != PlayerRules.is_defense_slot(spot):
		cost += _OTHER_LINE_COST
	if spot != middle_spot \
			and PlayerRules.home_side_x(seat, 1.0) != PlayerRules.home_side_x(spot, 1.0):
		cost += _OTHER_SIDE_COST
	return cost
