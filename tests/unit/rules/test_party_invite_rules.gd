extends GutTest

const Question = PartyInviteRules.Question


func test_alone_in_free_play_goes_straight_in() -> void:
	assert_eq(PartyInviteRules.question(false, 0, false), Question.NONE)
	assert_eq(PartyInviteRules.question(false, 1, true), Question.NONE, "a party nobody joined")


func test_a_lobby_or_a_match_is_asked_about() -> void:
	assert_eq(PartyInviteRules.question(true, 0, false), Question.LEAVE_GAME)
	assert_eq(PartyInviteRules.question(true, 1, true), Question.LEAVE_GAME)


func test_a_leader_picks_whether_to_bring_the_others() -> void:
	for in_a_game: bool in [false, true]:
		assert_eq(PartyInviteRules.question(in_a_game, 3, true), Question.BRING_PARTY)


func test_a_member_leaves_his_party() -> void:
	for in_a_game: bool in [false, true]:
		assert_eq(PartyInviteRules.question(in_a_game, 2, false), Question.LEAVE_PARTY)
