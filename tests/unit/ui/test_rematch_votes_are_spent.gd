extends GutTest

# A vote that has passed is over: a player dropping out of the rematch must not
# pass it again.


func before_each() -> void:
	NetworkManager.is_host = true


func after_each() -> void:
	NetworkManager.reset()


func test_a_player_leaving_the_rematch_does_not_restart_it() -> void:
	var votes := HudRematchVotes.new()
	watch_signals(votes)
	votes.reset()
	votes.on_vote_changed(1, RematchVoteRules.Choice.REMATCH)
	assert_signal_emit_count(votes, "resolved", 1, "the host alone is unanimous")
	votes.on_peer_disconnected(2)
	assert_signal_emit_count(votes, "resolved", 1)
