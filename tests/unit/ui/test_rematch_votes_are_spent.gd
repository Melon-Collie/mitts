extends GutTest

# The end-of-game vote: how many it takes, who is asked, and that one that has
# passed is over.


func before_each() -> void:
	NetworkManager.is_host = true


func after_each() -> void:
	NetworkManager.reset()
	GameManager.party.trip.stage = PartyTrip.Stage.HOME


func _join_a_server(others: Array[int]) -> void:
	NetworkManager.multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	NetworkManager.is_host = false
	NetworkManager.is_standard_game = true
	NetworkManager.set("_peer_ids_cache", PackedInt32Array([1] + others))
	NetworkManager.set("_peer_ids_cache_valid", true)
	GameManager.party.trip.stage = PartyTrip.Stage.PLAYING
	assert_eq(NetworkManager.connected_peer_ids().size(), others.size() + 1)


func test_a_player_leaving_the_rematch_does_not_restart_it() -> void:
	var votes := HudRematchVotes.new()
	watch_signals(votes)
	votes.reset()
	votes.on_vote_changed(1, RematchVoteRules.Choice.REMATCH)
	assert_signal_emit_count(votes, "resolved", 1, "the host alone is unanimous")
	votes.on_peer_disconnected(2)
	assert_signal_emit_count(votes, "resolved", 1)


func test_a_server_is_not_a_voter() -> void:
	for case: Array in [[[] as Array[int], 1], [[77] as Array[int], 2]]:
		_join_a_server(case[0])
		var votes := HudRematchVotes.new()
		watch_signals(votes)
		votes.reset()
		assert_eq(get_signal_parameters(votes, "tally_changed")[1], case[1])


func test_a_total_that_lands_before_the_game_over_is_kept() -> void:
	_join_a_server([77, 78] as Array[int])
	var votes := HudRematchVotes.new()
	watch_signals(votes)
	votes.on_voters_changed(2)
	votes.reset()
	assert_eq(get_signal_parameters(votes, "tally_changed")[1], 2, "one of the three watches")


func test_alone_on_a_server_there_is_no_party_to_go_back_to() -> void:
	for case: Array in [[[] as Array[int], false], [[77] as Array[int], true]]:
		_join_a_server(case[0])
		var popup := GameOverPopup.new()
		add_child_autofree(popup)
		popup.set_tournament(false, "")
		assert_eq((popup.get("_lobby_btn") as Button).visible, case[1])
		assert_true((popup.get("_rematch_btn") as Button).visible)


func test_a_tournament_on_a_server_goes_on_to_its_lobby_even_alone() -> void:
	_join_a_server([] as Array[int])
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	popup.set_tournament(true, "")
	assert_true((popup.get("_lobby_btn") as Button).visible)
	assert_false((popup.get("_rematch_btn") as Button).visible)


func test_a_game_that_goes_on_counts_down_and_asks_nobody() -> void:
	_join_a_server([77] as Array[int])
	NetworkManager.goes_on = true
	var popup := GameOverPopup.new()
	add_child_autofree(popup)
	watch_signals(popup)
	popup.set_tournament(false, "")
	popup.present(GameOverSummary.new())
	for vote: String in ["_rematch_btn", "_lobby_btn"]:
		assert_false((popup.get(vote) as Button).visible, vote)
	popup.set_process(false)
	popup.call("_process", GameRules.NEXT_GAME_COUNTDOWN_S - 1.5)
	popup.update_votes({}, 2, RematchVoteRules.Choice.NONE)
	assert_eq((popup.get("_vote_label") as Label).text, tr(&"GAME_OVER_NEXT_GAME") % 2)
	assert_signal_not_emitted(popup, "next_game_due")
	for _again: int in 2:
		popup.call("_process", 2.0)
	assert_signal_emit_count(popup, "next_game_due", 1)
