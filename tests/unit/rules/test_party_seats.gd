extends GutTest

# PartySeats: who sits where when a party moves together.


func _seat(count: int, team_size: int, positions: Dictionary[int, int] = {}) -> Dictionary[int, Vector2i]:
	var peers: Array[int] = []
	for i: int in count:
		peers.append(i + 1)
	return PartySeats.seat(peers, positions, team_size)


func test_the_leader_takes_home_at_his_position() -> void:
	var seats: Dictionary[int, Vector2i] = _seat(1, 5, {1: 3})
	assert_eq(seats[1], Vector2i(0, 3))


func test_the_sides_stay_level() -> void:
	for count: int in range(1, 11):
		var counts: Array[int] = [0, 0]
		for spot: Vector2i in _seat(count, 5).values():
			counts[spot.x] += 1
		assert_lte(absi(counts[0] - counts[1]), 1, "%d players" % count)
		assert_eq(counts[0] + counts[1], count)


func test_no_two_players_share_a_seat() -> void:
	for team_size: int in GameRules.TEAM_SIZE_OPTIONS:
		# Everybody wants the same position.
		var positions: Dictionary[int, int] = {}
		for i: int in GameRules.MAX_CONNECTIONS:
			positions[i + 1] = 1
		var seats: Dictionary[int, Vector2i] = _seat(GameRules.MAX_CONNECTIONS, team_size, positions)
		var seen: Dictionary[Vector2i, bool] = {}
		for spot: Vector2i in seats.values():
			assert_false(seen.has(spot), "%s twice in %dv%d" % [spot, team_size, team_size])
			seen[spot] = true
			if spot.x != GameRules.SPECTATOR_TEAM_ID:
				assert_between(spot.y, 0, team_size - 1)


func test_who_does_not_fit_watches() -> void:
	var seats: Dictionary[int, Vector2i] = _seat(8, 3)
	assert_eq(seats.size(), 8)
	assert_eq(seats[7], Vector2i(GameRules.SPECTATOR_TEAM_ID, 0))
	assert_eq(seats[8], Vector2i(GameRules.SPECTATOR_TEAM_ID, 1))


func test_a_lobby_opens_big_enough_for_the_party() -> void:
	assert_eq(PartySeats.lobby_team_size(2, 3), 3)
	assert_eq(PartySeats.lobby_team_size(6, 3), 3)
	assert_eq(PartySeats.lobby_team_size(7, 3), 5)
	assert_eq(PartySeats.lobby_team_size(2, 5), 5, "never smaller than was asked for")
	assert_eq(PartySeats.lobby_team_size(14, 3), 5)
