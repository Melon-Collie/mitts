extends GutTest

# The size the lobby a party goes to is played at.


func test_a_cup_is_played_at_its_own_size() -> void:
	var cup := TournamentState.new()
	cup.team_size = 3
	assert_eq(PartySession.lobby_size(2, 5, cup), 3, "not at what the leader usually hosts")
	assert_eq(PartySession.lobby_size(5, 3, cup), 3, "nor bigger for a bigger party: the rest watch")


func test_a_custom_game_is_as_big_as_the_party_needs() -> void:
	assert_eq(PartySession.lobby_size(2, 3, null), 3)
	assert_eq(PartySession.lobby_size(7, 3, null), 5)
