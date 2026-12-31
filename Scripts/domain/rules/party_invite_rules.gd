class_name PartyInviteRules

# What a player is asked when he accepts a friend's invite: what he would leave.

enum Question {
	# Nothing to leave: straight in.
	NONE,
	LEAVE_GAME,
	LEAVE_PARTY,
	# Whether the others come along.
	BRING_PARTY,
}


# `in_a_game` is a lobby or a match, and not free play or practice. `party_size`
# counts him, 0 for no party.
static func question(in_a_game: bool, party_size: int, leads: bool) -> Question:
	if party_size > 1:
		return Question.BRING_PARTY if leads else Question.LEAVE_PARTY
	return Question.LEAVE_GAME if in_a_game else Question.NONE
