extends GutTest

# DropInSeats: who takes whose seat at a whistle. What a hand-over does is
# recorded here and played out on the state machine alone.

const HOST: int = 1
const JOINER: int = 77
const SECOND: int = 78
const STEAM: int = 76561197960265729

var _state: GameStateMachine = null
var _seats: DropInSeats = null
var _held: Array[int] = []
var _loading: Array[int] = []
var _log: Array[String] = []


# The host and two bots at home, three bots away.
func before_each() -> void:
	_held.clear()
	_loading.clear()
	_log.clear()
	NetworkManager.set("_peer_parties", {} as Dictionary[int, int])
	NetworkManager.set("_peer_party_sizes", {} as Dictionary[int, int])
	_state = GameStateMachine.new()
	_state.apply_config(3, 240.0, true, 240.0, GameRules.RuleSet.NHL, 3)
	_state.register_remote_assigned_player(HOST, 0, 0)
	for bot: int in 5:
		@warning_ignore("integer_division")
		_state.register_remote_assigned_player(_bot(bot), (bot + 1) % 3, (bot + 1) / 3)
	_seats = _drop_ins(DropInSeats.BOTH_SIDES)


func _bot(id: int) -> int:
	return NetworkManager.BOT_ID_BASE + id


func _drop_ins(sides: Array[int], is_closed: bool = false) -> DropInSeats:
	var made := DropInSeats.new(_state, sides, is_closed)
	made.is_held = func(peer_id: int) -> bool: return _held.has(peer_id)
	made.is_ready = func(peer_id: int) -> bool: return not _loading.has(peer_id)
	made.remove_bot = func(peer_id: int) -> void:
		_log.append("out %d" % (peer_id - NetworkManager.BOT_ID_BASE))
		_state.on_player_disconnected(peer_id)
	made.seat_player = func(peer_id: int, team_id: int, slot: int) -> void:
		_log.append("in %d at %d/%d" % [peer_id, team_id, slot])
		_state.register_remote_assigned_player(peer_id, slot, team_id)
	made.move_player = func(peer_id: int, team_id: int, slot: int) -> void:
		_log.append("%d to %d/%d" % [peer_id, team_id, slot])
		_state.try_swap_slot(peer_id, team_id, slot)
	made.seat_bot = func(team_id: int, slot: int) -> void:
		_log.append("bot at %d/%d" % [team_id, slot])
		_state.register_remote_assigned_player(_bot(9), slot, team_id)
	return made


func test_a_joiner_takes_a_bots_seat_at_the_whistle() -> void:
	assert_true(_seats.join_watching(JOINER, 0))
	assert_eq(_log, [] as Array[String], "not before it")
	_seats.hand_over()
	assert_eq(_log, ["out 2", "in 77 at 1/0"] as Array[String], "against the one human there is")
	_seats.hand_over()
	assert_eq(_log.size(), 2, "once")


func test_joiners_even_up_the_sides() -> void:
	_seats.join_watching(JOINER, 0)
	_seats.join_watching(SECOND, 0)
	_state.register_remote_assigned_player(5, 1, 0)  # a second human at home
	_seats.hand_over()
	assert_eq(_state.players[JOINER].team_id, 1)
	assert_eq(_state.players[SECOND].team_id, 1)


func test_somebody_still_loading_waits_for_the_next_one() -> void:
	_loading = [JOINER]
	_seats.join_watching(JOINER, 0)
	_seats.join_watching(SECOND, 0)
	_seats.hand_over()
	assert_false(_state.players.has(JOINER))
	assert_true(_state.players.has(SECOND), "and holds up nobody behind him")
	_loading.clear()
	_seats.hand_over()
	assert_true(_state.players.has(JOINER))


func test_a_penalized_bot_keeps_his_seat() -> void:
	_held = [_bot(2), _bot(3), _bot(4)]
	_seats.join_watching(JOINER, 0)
	_seats.hand_over()
	assert_eq(_state.players[JOINER].team_id, 0, "the other side has one to give")
	_held.append(_bot(0))
	_held.append(_bot(1))
	_seats.join_watching(SECOND, 0)
	_seats.hand_over()
	assert_false(_state.players.has(SECOND), "nobody can give his up")
	_held.clear()
	_seats.hand_over()
	assert_true(_state.players.has(SECOND), "until one can")


func test_one_who_leaves_while_waiting_takes_no_seat() -> void:
	_seats.join_watching(JOINER, 0)
	_seats.forget(JOINER)
	_seats.hand_over()
	assert_eq(_log, [] as Array[String])


func test_the_seats_on_offer_are_the_bots_less_those_spoken_for() -> void:
	assert_eq(_seats.open_seats(), 5)
	_held = [_bot(0)]
	assert_eq(_seats.open_seats(), 5, "a penalty runs out")
	_seats.join_watching(JOINER, 0)
	assert_eq(_seats.open_seats(), 4)
	_seats.hand_over()
	assert_eq(_seats.open_seats(), 4)


func test_with_every_seat_a_players_a_joiner_watches() -> void:
	for bot: int in 5:
		_state.register_remote_assigned_player(100 + bot, _state.players[_bot(bot)].team_slot,
				_state.players[_bot(bot)].team_id)
		_state.on_player_disconnected(_bot(bot))
	assert_false(_seats.join_watching(JOINER, 0))
	assert_eq(_seats.open_seats(), 0)
	assert_true(_seats.may_take_a_seat(JOINER), "he may still ask for one that empties")


func test_a_side_that_is_not_theirs_gives_up_no_seat() -> void:
	_seats = _drop_ins([0])
	assert_eq(_seats.open_seats(), 2)
	_seats.join_watching(JOINER, 0)
	_seats.hand_over()
	assert_eq(_state.players[JOINER].team_id, 0)
	assert_false(_drop_ins([]).join_watching(SECOND, 0), "a tournament's joiner only watches")


func test_a_closed_match_seats_nobody_new() -> void:
	_seats = _drop_ins(DropInSeats.BOTH_SIDES, true)
	assert_false(_seats.admits(STEAM))
	assert_false(_seats.join_watching(JOINER, STEAM))
	assert_false(_seats.may_take_a_seat(JOINER))
	assert_eq(_seats.open_seats(), 0)
	_seats.hand_over()
	assert_eq(_log, [] as Array[String])


func test_a_closed_match_takes_back_somebody_who_played_in_it() -> void:
	_seats = _drop_ins(DropInSeats.BOTH_SIDES, true)
	_seats.left_for_good(1, 0, STEAM)
	assert_true(_seats.join_watching(JOINER, STEAM))
	_seats.hand_over()
	assert_true(_state.players.has(JOINER))


func test_a_bot_takes_the_seat_of_one_who_left() -> void:
	_state.on_player_disconnected(HOST)
	_seats.left_for_good(0, 0)
	_seats.hand_over()
	assert_eq(_log, ["bot at 0/0"] as Array[String])
	_seats.hand_over()
	assert_eq(_log.size(), 1)


func test_a_seat_that_was_taken_or_is_kept_is_not_filled() -> void:
	_seats.left_for_good(0, 0)
	_state.on_player_disconnected(_bot(2))
	_state.reserve_slot(1, 0)
	_seats.left_for_good(1, 0)
	_seats.hand_over()
	assert_eq(_log, [] as Array[String])


func test_somebody_waiting_has_it_before_a_bot_does() -> void:
	_held = [_bot(0), _bot(1), _bot(2), _bot(3), _bot(4)]
	_state.on_player_disconnected(HOST)
	_seats.left_for_good(0, 0)
	_seats.join_watching(JOINER, 0)
	_seats.hand_over()
	assert_eq(_log, ["in 77 at 0/0"] as Array[String])


func _came_together(peers: Array[int]) -> void:
	for peer_id: int in peers:
		(NetworkManager.get("_peer_parties") as Dictionary)[peer_id] = 5
		(NetworkManager.get("_peer_party_sizes") as Dictionary)[peer_id] = peers.size()
		_seats.join_watching(peer_id, 0)


func test_a_party_shares_a_side() -> void:
	_came_together([JOINER, SECOND, 79])
	_seats.hand_over()
	for peer_id: int in [JOINER, SECOND, 79]:
		assert_eq(_state.players[peer_id].team_id, 1, "the only one with three to give")


func test_a_friend_who_loads_late_joins_the_others() -> void:
	_loading = [SECOND]
	_came_together([JOINER, SECOND])
	_seats.hand_over()
	var side: int = _state.players[JOINER].team_id
	_state.register_remote_assigned_player(200, 5, side)  # which now has more humans
	_loading.clear()
	_seats.hand_over()
	assert_eq(_state.players[SECOND].team_id, side)


func test_a_friend_waits_for_a_seat_on_their_side() -> void:
	_came_together([JOINER, SECOND, 79])
	_held = [_bot(4)]
	_seats.hand_over()
	assert_true(_state.players.has(SECOND))
	assert_false(_state.players.has(79), "the last one there is in the box")
	_held.clear()
	_seats.hand_over()
	assert_eq(_state.players[79].team_id, 1)


func test_a_party_no_side_can_take_is_split() -> void:
	_came_together([JOINER, SECOND, 79, 80])
	_seats.hand_over()
	for peer_id: int in [JOINER, SECOND, 79, 80]:
		assert_true(_state.players.has(peer_id))


func test_the_seats_on_offer_by_side() -> void:
	assert_eq([_seats.open_seats_on(0), _seats.open_seats_on(1)], [2, 3])
	for peer_id: int in 4:
		_seats.join_watching(300 + peer_id, 0)
	assert_eq([_seats.open_seats_on(0), _seats.open_seats_on(1)], [1, 1],
			"one is left, wherever the others go")


func test_a_player_moves_to_the_bots_seat_he_picked() -> void:
	_loading = [HOST]  # nothing says a host has loaded, and he is playing
	assert_true(_seats.ask_for(HOST, Vector2i(1, 1)))
	assert_eq(_log, [] as Array[String], "not before the whistle")
	_seats.hand_over()
	assert_eq(_log, ["out 3", "1 to 1/1", "bot at 0/0"] as Array[String])
	_seats.hand_over()
	assert_eq(_log.size(), 3, "once")


func test_picking_it_again_takes_it_back() -> void:
	_seats.ask_for(HOST, Vector2i(1, 1))
	_seats.ask_for(HOST, Vector2i(1, 1))
	_seats.hand_over()
	assert_eq(_log, [] as Array[String])


func test_an_empty_seat_is_not_asked_for() -> void:
	_state.on_player_disconnected(_bot(3))
	assert_false(_seats.ask_for(HOST, Vector2i(1, 1)))


func test_he_waits_for_a_bot_in_the_box_and_out_of_it_himself() -> void:
	for held: int in [_bot(3), HOST]:
		_held = [held]
		_seats.ask_for(HOST, Vector2i(1, 1))
		_seats.hand_over()
		assert_eq(_log, [] as Array[String])
		_seats.ask_for(HOST, Vector2i(1, 1))
	_seats.ask_for(HOST, Vector2i(1, 1))
	_held.clear()
	_seats.hand_over()
	assert_eq(_log.size(), 3)


func test_two_who_want_one_seat() -> void:
	_state.register_remote_assigned_player(SECOND, 1, 0)
	_state.on_player_disconnected(_bot(0))
	_seats.ask_for(HOST, Vector2i(1, 1))
	_seats.ask_for(SECOND, Vector2i(1, 1))
	_seats.hand_over()
	assert_eq(_log, ["out 3", "1 to 1/1", "bot at 0/0"] as Array[String])
	_seats.hand_over()
	assert_eq(_log.size(), 3, "the second is not kept waiting for it")


func test_a_joiner_may_pick_which_bot() -> void:
	_seats.join_watching(JOINER, 0)
	_seats.ask_for(JOINER, Vector2i(0, 2))
	_seats.hand_over()
	assert_eq(_log, ["out 1", "in 77 at 0/2"] as Array[String])


func test_a_joiner_can_have_the_seat_a_player_leaves_by_moving() -> void:
	_seats.join_watching(JOINER, 0)
	_seats.ask_for(HOST, Vector2i(1, 0))
	_seats.hand_over()
	assert_eq(_state.players[JOINER].team_id, 0)
	assert_eq(_state.players.size(), 6, "every seat has somebody")


func test_moving_to_a_seat_a_bot_was_to_fill_leaves_it_the_old_one() -> void:
	_state.on_player_disconnected(_bot(3))
	_seats.left_for_good(1, 1)
	_state.try_swap_slot(HOST, 1, 1)
	_seats.moved(HOST, Vector2i(0, 0), Vector2i(1, 1))
	_seats.hand_over()
	assert_eq(_log, ["bot at 0/0"] as Array[String])
