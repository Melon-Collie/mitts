extends GutTest

const NetworkManagerScript: GDScript = preload("res://Scripts/networking/network_manager.gd")
const ClockSyncScript: GDScript = preload("res://Scripts/networking/clock_sync.gd")
# No peer that connects takes this id.
const PEER: int = 424242

# Host-only RPC handlers on NetworkManager refuse what reaches them on the wrong
# peer or at the wrong time. Called directly, outside an RPC, so the sender id
# reads 0 — no handler here may act on it.

var _was_host: bool = false


func before_each() -> void:
	_was_host = NetworkManager.is_host
	watch_signals(NetworkManager)


func after_each() -> void:
	NetworkManager.is_host = _was_host


func _one_input_batch() -> PackedByteArray:
	var input := InputState.new()
	input.host_timestamp = 1.0
	var b := PackedByteArray()
	b.resize(NetworkManager.INPUT_BATCH_HEADER)
	b.fill(0)
	b.encode_u8(2, 1)
	b.append_array(input.to_bytes())
	return WirePacking.pack(b, WirePacking.INPUT_MODE)


func test_a_client_ignores_an_input_batch() -> void:
	# With server relay on, one client can RPC another; inputs are only ever the
	# host's to consume.
	NetworkManager.is_host = false
	NetworkManager.receive_input_batch(_one_input_batch())
	assert_signal_not_emitted(NetworkManager, "input_batch_received")


func test_the_host_decodes_an_input_batch() -> void:
	NetworkManager.is_host = true
	NetworkManager.receive_input_batch(_one_input_batch())
	assert_signal_emitted(NetworkManager, "input_batch_received",
			"the guard must not refuse the host its own inputs")


func test_the_host_reads_the_margin_off_a_batch_and_asks_within_bounds() -> void:
	var raw := PackedByteArray()
	raw.resize(NetworkManager.INPUT_BATCH_HEADER)
	raw.encode_u8(6, roundi(0.035 * NetworkManager.INPUT_MARGIN_WIRE_SCALE))
	NetworkManager._apply_input_batch(WirePacking.pack(raw, WirePacking.INPUT_MODE), PEER)
	assert_almost_eq(NetworkManager.peer_input_margin_s(PEER), 0.035, 0.000126)
	assert_eq(NetworkManager.peer_input_margin_s(PEER + 1), NetworkManager.INPUT_LEAD_SEC)
	NetworkManager.ask_input_margin(PEER, 1.0)
	assert_eq(NetworkManager._asked_margin_s(PEER), ClockSyncScript.MAX_MARGIN_S)
	NetworkManager._peer_input_margins.erase(PEER)
	NetworkManager._asked_input_margins.erase(PEER)
	NetworkManager._peer_loss_rates.erase(PEER)
	# The largest margin fits the byte.
	assert_lte(ClockSyncScript.MAX_MARGIN_S * NetworkManager.INPUT_MARGIN_WIRE_SCALE, 255.0)


func test_a_rematch_vote_outside_game_over_is_not_counted() -> void:
	# No match is running here, so GameManager's gate refuses it before any
	# peer's pool sees it.
	NetworkManager.is_host = true
	NetworkManager.request_rematch_vote(RematchVoteRules.Choice.REMATCH)
	assert_signal_emitted(NetworkManager, "rematch_vote_requested")
	assert_signal_not_emitted(NetworkManager, "rematch_vote_changed")


func test_a_new_match_keeps_the_hosts_ping() -> void:
	# The ping is the link's, not the match's. Cleared, every reader of it saw
	# "no sample" for the first two seconds of a rematch.
	var peer: int = 424242
	NetworkManager._record_host_measured_rtt(peer, 40.0)
	NetworkManager.prepare_for_new_game()
	assert_eq(NetworkManager.get_peer_ping_ms(peer), 40)
	NetworkManager._peer_ping_ms.erase(peer)
	NetworkManager._peer_rtt_ema_ms.erase(peer)


func test_a_pong_counts_only_for_a_probe_the_host_sent_that_peer() -> void:
	# The echoed stamp is the client's to write: taken at its word it set the
	# ping every claim bound is sized from.
	var out: Dictionary[int, PackedFloat64Array] = {}
	NetworkManagerScript.note_host_ping_sent(out, 7, 12.5)
	NetworkManagerScript.note_host_ping_sent(out, 7, 14.5)
	assert_false(NetworkManagerScript.take_host_ping(out, 7, 11.0), "a stamp never sent")
	assert_false(NetworkManagerScript.take_host_ping(out, 8, 12.5), "another peer's probe")
	assert_true(NetworkManagerScript.take_host_ping(out, 7, 14.5), "probes may answer out of order")
	assert_true(NetworkManagerScript.take_host_ping(out, 7, 12.5))
	assert_false(NetworkManagerScript.take_host_ping(out, 7, 12.5), "each probe answers once")


func test_unanswered_probes_are_bounded() -> void:
	var out: Dictionary[int, PackedFloat64Array] = {}
	for i: int in range(NetworkManagerScript._HOST_PINGS_OUT_MAX + 5):
		NetworkManagerScript.note_host_ping_sent(out, 7, float(i))
	assert_eq(out[7].size(), NetworkManagerScript._HOST_PINGS_OUT_MAX)
	assert_false(NetworkManagerScript.take_host_ping(out, 7, 0.0), "the oldest fell off")


func test_a_reordered_snapshot_is_stale_and_a_restarted_sequence_is_not() -> void:
	assert_false(NetworkManagerScript.ws_seq_is_stale(-1, 0), "the first one")
	assert_false(NetworkManagerScript.ws_seq_is_stale(40, 41))
	assert_true(NetworkManagerScript.ws_seq_is_stale(40, 40), "a duplicate")
	assert_true(NetworkManagerScript.ws_seq_is_stale(40, 38), "overtaken on the way")
	assert_true(NetworkManagerScript.ws_seq_is_stale(1, 65535), "across the wrap")
	assert_false(NetworkManagerScript.ws_seq_is_stale(65535, 1))
	assert_false(NetworkManagerScript.ws_seq_is_stale(5000, 0), "a new match's sequence")


func test_a_flood_of_lobby_requests_is_answered_only_up_to_the_cap() -> void:
	# Each ready toggle is a reliable RPC to every peer.
	NetworkManager.is_host = true
	NetworkManager._request_rate_window_start.erase(0)
	NetworkManager._request_rate_count.erase(0)
	for i: int in range(NetworkManager._REQUEST_RATE_CAP_PER_S * 3):
		NetworkManager.request_player_ready(i % 2 == 0)
	assert_signal_emit_count(NetworkManager, "player_ready_changed",
			NetworkManager._REQUEST_RATE_CAP_PER_S)
	NetworkManager._request_rate_window_start.erase(0)
	NetworkManager._request_rate_count.erase(0)


func test_a_peers_stat_sharing_choice_is_kept_and_can_change() -> void:
	var peer: int = 515151
	assert_true(NetworkManager.peer_shares_stats(peer), "a bot, or a peer never heard from")
	NetworkManager._note_stat_sharing(peer, false)
	assert_false(NetworkManager.peer_shares_stats(peer))
	NetworkManager._note_stat_sharing(peer, true)
	assert_true(NetworkManager.peer_shares_stats(peer))


func test_a_client_cannot_set_another_peers_stat_sharing() -> void:
	# The handler takes the peer from the sender, and only a host hears it.
	NetworkManager.is_host = false
	NetworkManager.request_stat_sharing(false)
	assert_true(NetworkManager.peer_shares_stats(0))


func test_a_spectators_snapshot_ack_sets_its_baseline() -> void:
	# A spectator sends no input batches; without its own ack it got whole
	# snapshots every broadcast.
	NetworkManager.is_host = true
	NetworkManager._peer_snapshot_acks.erase(0)
	NetworkManager.receive_snapshot_ack(41)
	assert_eq(NetworkManager._peer_snapshot_acks.get(0, -1), 41)
	NetworkManager.receive_snapshot_ack(40)
	assert_eq(NetworkManager._peer_snapshot_acks.get(0, -1), 41, "an older ack never shrinks the baseline")
	NetworkManager._peer_snapshot_acks.erase(0)


func test_a_client_ignores_a_snapshot_ack() -> void:
	NetworkManager.is_host = false
	NetworkManager._peer_snapshot_acks.erase(0)
	NetworkManager.receive_snapshot_ack(41)
	assert_false(NetworkManager._peer_snapshot_acks.has(0))


func test_a_peer_told_to_load_is_not_dropped_while_it_loads() -> void:
	# Scene changes load synchronously; a slow machine sends nothing for longer
	# than the 5 s liveness timeout. Traffic already in flight when the grace is
	# granted (here an input batch, from sender 0 outside an RPC) must not wipe it.
	var now: float = NetworkManager.local_time()
	NetworkManager.is_host = true
	NetworkManager._peer_last_seen[0] = now
	NetworkManager._grant_load_grace(0)
	NetworkManager.receive_input_batch(_one_input_batch())
	assert_gt(NetworkManager._peer_last_seen[0] - now,
			NetworkManager._PEER_LIVENESS_TIMEOUT_S, "the grace outlasts the timeout")
	NetworkManager._peer_last_seen.erase(0)
