extends GutTest

# A man the penalty ledger names keeps his seat, and so does everyone during a
# penalty shot (PenaltyTracker.holds_in_seat, test_penalty_tracker.gd). Leaving
# for the spectators is giving the seat up, so it passes the same gate a swap does.
#
# Reads source: a demotion broadcasts and despawns, which needs a live match.

const _GM: String = "res://Scripts/game/game_manager.gd"


func test_a_demotion_asks_whether_he_may_leave_his_seat() -> void:
	var src: String = FileAccess.get_file_as_string(_GM)
	var start: int = src.find("func _on_slot_swap_requested(")
	assert_gt(start, -1)
	var body: String = src.substr(start, src.find("\nfunc ", start + 1) - start)
	var gate: int = body.find("if _may_change_seats(peer_id, false):")
	var demote: int = body.find("_demote_player_to_spectator(peer_id)")
	assert_gt(gate, -1, "the demotion is gated")
	assert_gt(demote, gate)
	assert_eq(src.count("_demote_player_to_spectator("), 2, "one caller, and it is the gated one")
