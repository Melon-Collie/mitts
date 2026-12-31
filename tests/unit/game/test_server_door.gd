extends GutTest

# Who a dedicated server lets in (DedicatedServer), closed and open.

const LEADER: int = 101
const WATCHER: int = 102
const STRANGER: int = 999

var _server: DedicatedServer = null


func after_each() -> void:
	_server.free()
	NetworkManager.reset()


# Never in the tree, so it reads no launch config and listens to nobody.
func _door(open: bool, stage: DedicatedServer.Stage) -> void:
	var config: MatchConfig = MatchConfig.from_dict({"team_size": 3, "open": open,
			"leader": str(LEADER), "watchers": [str(WATCHER)],
			"seats": [{"team": 0, "slot": 0, "steam_id": str(LEADER)}]})
	assert_eq(config.problem(), "")
	_server = DedicatedServer.new()
	_server.set("_config", config)
	_server.set("_attendance", ServerAttendance.new(config, 0.0))
	_server.set("_stage", stage)


func _is_let_in(steam_id: int, peer_id: int = 20, invite: String = "") -> bool:
	return (_server.call("_refuse", peer_id, steam_id, invite) as String).is_empty()


func test_a_closed_match_is_for_those_it_names() -> void:
	_door(false, DedicatedServer.Stage.PLAYING)
	assert_true(_is_let_in(LEADER, 11))
	assert_true(_is_let_in(WATCHER, 12))
	assert_false(_is_let_in(STRANGER))


func test_an_open_match_takes_anyone_once_it_is_on() -> void:
	_door(true, DedicatedServer.Stage.PLAYING)
	assert_true(_is_let_in(STRANGER))
	assert_false(_is_let_in(0), "but he has to be somebody")


func test_an_open_match_starts_with_those_it_names() -> void:
	_door(true, DedicatedServer.Stage.WAITING)
	assert_false(_is_let_in(STRANGER))
	assert_true(_is_let_in(LEADER, 11))


func test_nobody_comes_into_one_that_is_closing() -> void:
	_door(true, DedicatedServer.Stage.CLOSING)
	assert_false(_is_let_in(STRANGER))
	assert_false(_is_let_in(LEADER, 11))


func test_whoever_was_put_out_stays_out() -> void:
	_door(true, DedicatedServer.Stage.PLAYING)
	(_server.get("_removed") as Dictionary)[STRANGER] = true
	assert_false(_is_let_in(STRANGER))


# There is no HUD on a server to do it.
func test_a_server_counts_the_end_of_game_votes() -> void:
	_door(false, DedicatedServer.Stage.POSTGAME)
	_server.call("_count_votes")
	NetworkManager.rematch_vote_changed.emit(11, RematchVoteRules.Choice.REMATCH)
	var votes: HudRematchVotes = _server.get("_votes")
	assert_eq(votes.get("_votes"), {11: RematchVoteRules.Choice.REMATCH} as Dictionary[int, int])
	assert_true(votes.resolved.is_connected(Callable(_server, "_on_vote_resolved")))


# The steam ids of the parties they came with, 0 alone.
func _arrive(steam_id: int, peer_id: int, party: int = 0) -> void:
	_is_let_in(steam_id, peer_id)
	(NetworkManager.get("_peer_steam_ids") as Dictionary)[peer_id] = steam_id
	(NetworkManager.get("_peer_parties") as Dictionary)[peer_id] = party


func _listers(peers: Array[int]) -> Array[int]:
	return peers.filter(func(peer_id: int) -> bool: return _server.call("_may_list", peer_id))


func test_one_guest_keeps_the_game_listed_once_its_own_players_have_left() -> void:
	_door(true, DedicatedServer.Stage.PLAYING)
	_arrive(LEADER, 11)
	_arrive(201, 21, 202)
	_arrive(202, 22, 202)
	_arrive(203, 23)
	assert_eq(_listers([11, 21, 22, 23]), [11] as Array[int])
	_server.call("_on_peer_left", 11)
	assert_eq(_listers([21, 22, 23]), [22] as Array[int], "a friend has no lobby of his own")
	_server.call("_on_peer_left", 21)
	assert_eq(_listers([22, 23]), [22] as Array[int], "and he keeps it")
	_server.call("_on_peer_left", 22)
	assert_eq(_listers([23]), [23] as Array[int])


func test_a_friend_shows_the_invite_to_a_match_that_is_not_open() -> void:
	_door(false, DedicatedServer.Stage.PLAYING)
	(_server.get("_config") as MatchConfig).invite_code = "a1"
	assert_true(_is_let_in(STRANGER, 20, "a1"))
	assert_false(_is_let_in(STRANGER, 20, "b2"))
	assert_false(_is_let_in(STRANGER))
	_server.set("_stage", DedicatedServer.Stage.WAITING)
	assert_false(_is_let_in(STRANGER, 20, "a1"), "once it is on")


# A closed door for the next game of `tournament`, with its leader there.
func _cup_door() -> void:
	_door(false, DedicatedServer.Stage.WAITING)
	(_server.get("_config") as MatchConfig).cup = true
	NetworkManager.is_dedicated_server = true
	NetworkManager._peer_steam_ids[11] = LEADER
	NetworkManager._peer_steam_ids[12] = WATCHER


func _tournament() -> Dictionary:
	var draft := TournamentState.new()
	draft.player_club = 4
	draft.rng_seed = 9
	draft.clubs_by_seed = TournamentRules.draw(9, 4, [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11])
	return draft.to_dict()


func test_a_server_takes_the_tournament_from_its_leader_alone() -> void:
	_cup_door()
	_server.call("_on_cup_handed_over", 12, _tournament())
	assert_false(GameManager.tournament.is_active())
	_server.call("_on_cup_handed_over", 11, _tournament())
	assert_true(GameManager.tournament.is_active())


func test_a_leader_who_comes_back_does_not_undo_what_was_played() -> void:
	_cup_door()
	_server.call("_on_cup_handed_over", 11, _tournament())
	var playing: TournamentState = GameManager.tournament.active
	_server.call("_on_cup_handed_over", 11, _tournament())
	assert_same(GameManager.tournament.active, playing)
