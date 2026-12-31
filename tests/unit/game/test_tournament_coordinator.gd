extends GutTest

# TournamentCoordinator — the tournament a session is playing and the one save
# behind it: what is stored and when, what a session can resume, and that one
# started game records exactly one result.

const _ALL_CLUBS: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
const _PLAYER_CLUB: int = 4
const _LENGTH: int = 6  # games in a season

var _stored: Variant = null
var _stored_season: Variant = null
var _store_count: int = 0


func before_each() -> void:
	_stored = null
	_stored_season = null
	_store_count = 0


func _coordinator() -> TournamentCoordinator:
	return TournamentCoordinator.new(
			func() -> Variant: return _stored,
			func(save: Dictionary) -> void:
				_stored = save
				_store_count += 1,
			func() -> Variant: return _stored_season,
			func(save: Dictionary) -> void: _stored_season = save)


func _draft() -> TournamentState:
	var draft := TournamentState.new()
	draft.player_club = _PLAYER_CLUB
	draft.bot_difficulty = BotSkillProfile.Difficulty.HARD
	return draft


# A coordinator with a fresh tournament drawn and its first game started.
func _started(rng_seed: int = 9) -> TournamentCoordinator:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_true(coordinator.begin_new(_draft(), rng_seed, _ALL_CLUBS))
	assert_true(coordinator.begin_match())
	return coordinator


# Records the score that has the player's club win or lose its next game.
func _play(coordinator: TournamentCoordinator, player_wins: bool) -> bool:
	var state: TournamentState = coordinator.active
	var at_home: bool = TournamentRules.home_club(state, TournamentRules.player_game(state)) \
			== state.player_club
	if at_home == player_wins:
		return coordinator.record_result(3, 1, false)
	return coordinator.record_result(1, 3, false)


func test_nothing_is_saved_or_active_to_begin_with() -> void:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_false(coordinator.is_active())
	assert_null(coordinator.saved())
	assert_false(coordinator.resume())


func test_a_new_tournament_is_drawn_stored_and_active() -> void:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_true(coordinator.begin_new(_draft(), 9, _ALL_CLUBS))
	assert_true(coordinator.is_active())
	assert_true(TournamentRules.is_valid(coordinator.active))
	assert_eq(coordinator.active.rng_seed, 9)
	assert_eq(coordinator.active.bot_difficulty, BotSkillProfile.Difficulty.HARD,
			"the draft's settings are the tournament's")
	assert_eq(_store_count, 1)
	assert_eq(coordinator.saved().to_dict(), coordinator.active.to_dict())


func test_a_club_outside_the_league_draws_nothing() -> void:
	var coordinator: TournamentCoordinator = _coordinator()
	var draft: TournamentState = _draft()
	draft.player_club = 99
	assert_false(coordinator.begin_new(draft, 9, _ALL_CLUBS))
	assert_false(coordinator.is_active())
	assert_eq(_store_count, 0)


func test_ending_the_session_keeps_the_save() -> void:
	var coordinator: TournamentCoordinator = _started()
	coordinator.end_session()
	assert_false(coordinator.is_active())
	assert_not_null(coordinator.saved())
	assert_true(coordinator.resume())
	assert_eq(coordinator.active.to_dict(), _stored)


func test_a_win_plays_out_the_rest_of_the_round_and_stores_it() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(_play(coordinator, true))
	var state: TournamentState = coordinator.active
	for game: int in range(4):
		assert_true(state.is_played(game), "every quarterfinal is decided")
	assert_false(state.is_played(4))
	assert_false(state.is_played(5), "the next round waits for the player")
	assert_eq(TournamentRules.status(state), TournamentRules.Status.IN_PROGRESS)
	assert_eq(TournamentRules.round_of(TournamentRules.player_game(state)), 1)
	assert_eq(_stored, state.to_dict())


func test_a_loss_plays_out_the_whole_bracket() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(_play(coordinator, false))
	var state: TournamentState = coordinator.active
	assert_eq(TournamentRules.status(state), TournamentRules.Status.ELIMINATED)
	assert_ne(TournamentRules.champion(state), TournamentRules.NO_CLUB)
	assert_ne(TournamentRules.champion(state), _PLAYER_CLUB)
	assert_eq(_stored, state.to_dict())


func test_three_wins_take_the_cup() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(_play(coordinator, true))
	assert_true(coordinator.begin_match())
	assert_true(_play(coordinator, true))
	assert_true(coordinator.begin_match())
	assert_true(_play(coordinator, true))
	assert_eq(TournamentRules.status(coordinator.active), TournamentRules.Status.CHAMPION)
	assert_false(coordinator.begin_match(), "no game left to start")


func test_one_started_game_records_one_result() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(_play(coordinator, true))
	var after_first: Dictionary = coordinator.active.to_dict()
	assert_false(_play(coordinator, true), "a second game-over for the same game")
	assert_eq(coordinator.active.to_dict(), after_first)


func test_a_result_with_no_game_started_is_ignored() -> void:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_false(coordinator.record_result(3, 1, false), "no tournament")
	assert_true(coordinator.begin_new(_draft(), 9, _ALL_CLUBS))
	assert_false(coordinator.record_result(3, 1, false), "the lobby never started it")
	assert_eq(_store_count, 1, "only the draw was stored")


func test_a_level_score_leaves_the_game_to_be_played() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_false(coordinator.record_result(2, 2, false))
	assert_false(coordinator.active.is_played(TournamentRules.player_game(coordinator.active)))
	assert_true(_play(coordinator, true), "still awaiting its result")


func test_a_finished_tournament_is_saved_but_not_resumed() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(_play(coordinator, false))
	coordinator.end_session()
	assert_not_null(coordinator.saved(), "the menu can still say how it ended")
	assert_false(coordinator.resume())
	assert_false(coordinator.is_active())


func test_a_save_that_is_not_a_possible_bracket_reads_as_none() -> void:
	var coordinator: TournamentCoordinator = _started()
	coordinator.end_session()
	var broken: Dictionary = (_stored as Dictionary).duplicate(true)
	broken["player_club"] = 99
	_stored = broken
	assert_null(coordinator.saved())
	assert_false(coordinator.resume())
	_stored = "not a tournament"
	assert_null(coordinator.saved())


func test_the_roster_side_is_forgotten_with_the_session() -> void:
	var coordinator: TournamentCoordinator = _started()
	coordinator.roster_side = 1
	coordinator.roster_game = 2
	coordinator.end_session()
	assert_true(coordinator.resume())
	assert_eq(coordinator.roster_side, -1)
	assert_eq(coordinator.roster_game, TournamentRules.NO_GAME)


# ── A client's mirror ────────────────────────────────────────────────────────

func test_a_client_mirrors_the_hosts_bracket_without_storing_it() -> void:
	var host: TournamentCoordinator = _started()
	assert_true(_play(host, true))
	var stores_before: int = _store_count
	var client: TournamentCoordinator = _coordinator()
	watch_signals(client)
	client.adopt_remote(host.active.to_dict())
	assert_true(client.is_active())
	assert_eq(client.active.to_dict(), host.active.to_dict())
	assert_signal_emitted(client, "changed")
	assert_eq(_store_count, stores_before, "the save is the host's alone")


func test_an_empty_or_broken_copy_ends_the_clients_tournament() -> void:
	var host: TournamentCoordinator = _started()
	var client: TournamentCoordinator = _coordinator()
	client.adopt_remote(host.active.to_dict())
	client.adopt_remote({})
	assert_false(client.is_active(), "the host finished or left the tournament")
	var broken: Dictionary = host.active.to_dict()
	broken["player_club"] = 99
	client.adopt_remote(broken)
	assert_false(client.is_active())


func test_a_client_records_nothing() -> void:
	var host: TournamentCoordinator = _started()
	var client: TournamentCoordinator = _coordinator()
	client.adopt_remote(host.active.to_dict())
	assert_false(client.record_result(3, 1, false))
	assert_false(client.active.is_played(TournamentRules.player_game(client.active)))


# ── The cup ──────────────────────────────────────────────────────────────────

func test_the_cup_is_won_once_on_the_final_and_not_before() -> void:
	var host: TournamentCoordinator = _started()
	watch_signals(host)
	assert_true(_play(host, true))
	assert_true(host.begin_match())
	assert_true(_play(host, true))
	assert_signal_not_emitted(host, "cup_won")
	assert_true(host.begin_match())
	assert_true(_play(host, true))
	assert_signal_emit_count(host, "cup_won", 1)


func test_losing_the_final_wins_no_cup() -> void:
	var host: TournamentCoordinator = _started()
	watch_signals(host)
	assert_true(_play(host, true))
	assert_true(host.begin_match())
	assert_true(_play(host, true))
	assert_true(host.begin_match())
	assert_true(_play(host, false))
	assert_signal_not_emitted(host, "cup_won")


func test_a_client_wins_the_cup_when_the_result_reaches_it() -> void:
	var host: TournamentCoordinator = _started()
	assert_true(_play(host, true))
	assert_true(host.begin_match())
	assert_true(_play(host, true))
	var client: TournamentCoordinator = _coordinator()
	client.adopt_remote(host.active.to_dict())
	watch_signals(client)
	assert_true(host.begin_match())
	assert_true(_play(host, true))
	client.adopt_remote(host.active.to_dict())
	assert_signal_emit_count(client, "cup_won", 1)


func test_a_cup_already_won_is_not_the_late_joiners() -> void:
	var host: TournamentCoordinator = _started()
	for i: int in 3:
		assert_true(host.begin_match())
		assert_true(_play(host, true))
	var client: TournamentCoordinator = _coordinator()
	watch_signals(client)
	client.adopt_remote(host.active.to_dict())
	client.adopt_remote(host.active.to_dict())
	assert_signal_not_emitted(client, "cup_won")


# ── Seats ────────────────────────────────────────────────────────────────────

func test_every_seat_is_open_outside_a_tournament() -> void:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_true(coordinator.may_seat(0))
	assert_true(coordinator.may_seat(1))


func test_humans_sit_only_on_the_side_the_lobby_seated_them() -> void:
	var coordinator: TournamentCoordinator = _started()
	assert_true(coordinator.may_seat(0), "no lobby has seated anyone yet")
	assert_true(coordinator.may_seat(1))
	coordinator.roster_side = 1
	assert_true(coordinator.may_seat(1))
	assert_true(coordinator.may_seat(GameRules.SPECTATOR_TEAM_ID))
	assert_false(coordinator.may_seat(0), "the opponent's side")


func test_changed_fires_when_a_result_lands() -> void:
	var coordinator: TournamentCoordinator = _started()
	watch_signals(coordinator)
	assert_true(_play(coordinator, true))
	assert_signal_emitted(coordinator, "changed")


# ── A season ─────────────────────────────────────────────────────────────────

func _season_started() -> TournamentCoordinator:
	var coordinator: TournamentCoordinator = _coordinator()
	assert_true(coordinator.begin_new_season(_draft(), _LENGTH, 9, _ALL_CLUBS))
	return coordinator


func _play_season_game(coordinator: TournamentCoordinator, player_wins: bool) -> void:
	assert_true(coordinator.begin_match())
	var home: int = SeasonRules.home_club(coordinator.season,
			SeasonRules.player_game(coordinator.season))
	if (home == _PLAYER_CLUB) == player_wins:
		assert_true(coordinator.record_result(9, 0, false))
	else:
		assert_true(coordinator.record_result(0, 9, false))


func test_a_new_season_leaves_the_saved_tournament_alone() -> void:
	var coordinator: TournamentCoordinator = _started()
	var cup: Dictionary = _stored
	coordinator.end_session()
	assert_true(coordinator.begin_new_season(_draft(), _LENGTH, 9, _ALL_CLUBS))
	assert_eq(_stored, cup)
	assert_not_null(coordinator.saved_season())
	assert_eq(coordinator.active.bot_difficulty, BotSkillProfile.Difficulty.HARD)
	coordinator.end_session()
	assert_null(coordinator.season)
	assert_true(coordinator.resume())
	assert_null(coordinator.season, "a tournament resumed is not a season")


func test_one_start_records_one_season_game() -> void:
	var coordinator: TournamentCoordinator = _season_started()
	assert_false(coordinator.record_result(2, 1, false), "nothing was started")
	_play_season_game(coordinator, true)
	assert_false(coordinator.record_result(2, 1, false))
	assert_eq(SeasonRules.rounds_played(coordinator.season), 1)
	assert_eq(_stored_season, coordinator.season.to_dict())


func test_a_season_resumes_where_it_was_left() -> void:
	var coordinator: TournamentCoordinator = _season_started()
	_play_season_game(coordinator, true)
	coordinator.set_tactics({"kept": true})
	coordinator.end_session()
	assert_true(coordinator.resume_season())
	assert_eq(SeasonRules.rounds_played(coordinator.season), 1)
	assert_false(coordinator.active.tactics.is_empty(), "its tactics last the season")


func test_a_season_is_played_through_its_playoffs_to_the_cup() -> void:
	var coordinator: TournamentCoordinator = _season_started()
	watch_signals(coordinator)
	for _i: int in _LENGTH:
		_play_season_game(coordinator, true)
	assert_eq(SeasonRules.status(coordinator.season), SeasonRules.Status.PLAYOFFS)
	assert_signal_not_emitted(coordinator, "cup_won")
	for _i: int in TournamentRules.ROUND_COUNT:
		assert_true(coordinator.begin_match())
		assert_true(_play(coordinator, true))
	assert_signal_emit_count(coordinator, "cup_won", 1)
	assert_eq(SeasonRules.status(coordinator.saved_season()), SeasonRules.Status.CHAMPION)
	assert_false(coordinator.begin_match())
	coordinator.end_session()
	assert_false(coordinator.resume_season(), "it is over")


func test_a_season_that_misses_the_playoffs_has_no_game_left() -> void:
	var coordinator: TournamentCoordinator = _season_started()
	for _i: int in _LENGTH:
		_play_season_game(coordinator, false)
	assert_eq(SeasonRules.status(coordinator.season), SeasonRules.Status.MISSED)
	assert_false(coordinator.begin_match())


func test_a_client_mirrors_a_season_and_its_cup() -> void:
	var host: TournamentCoordinator = _season_started()
	var client := TournamentCoordinator.new(Callable(), Callable(), Callable(), Callable())
	watch_signals(client)
	for _i: int in _LENGTH:
		_play_season_game(host, true)
		client.adopt_remote(host.to_wire())
		assert_eq(client.season.to_dict(), host.season.to_dict())
	for _i: int in TournamentRules.ROUND_COUNT:
		assert_true(host.begin_match())
		assert_true(_play(host, true))
		client.adopt_remote(host.to_wire())
	assert_signal_emit_count(client, "cup_won", 1)
	host.end_session()
	client.adopt_remote(host.to_wire())
	assert_null(client.season)
	assert_false(client.is_active())


func test_a_season_remembers_which_replay_each_game_is() -> void:
	var host: TournamentCoordinator = _season_started()
	for i: int in _LENGTH + 1:
		var next: SeasonGame = SeasonSchedule.next_game(host.season)
		assert_true(host.begin_match())
		var at_home: bool = next.home == _PLAYER_CLUB
		assert_true(host.record_result(9 if at_home else 0, 0 if at_home else 9, false, [],
				"game-%d" % i))
	var client := TournamentCoordinator.new(Callable(), Callable(), Callable(), Callable())
	client.adopt_remote(host.to_wire())
	for season: SeasonState in [host.season, host.saved_season(), client.season]:
		var games: Array[SeasonGame] = SeasonSchedule.player_games(season)
		for i: int in _LENGTH + 1:
			assert_eq(games[i].game_id, "game-%d" % i)
		assert_eq(games[_LENGTH + 1].game_id, "", "the semifinal is still to play")


func test_a_season_stored_without_game_ids_still_loads() -> void:
	var coordinator: TournamentCoordinator = _season_started()
	_play_season_game(coordinator, true)
	(_stored_season as Dictionary).erase("game_ids")
	assert_eq(SeasonRules.rounds_played(coordinator.saved_season()), 1)


func test_a_seasons_replays_are_kept_until_another_replaces_it() -> void:
	var host: TournamentCoordinator = _season_started()
	assert_true(host.kept_game_ids().is_empty())
	host.begin_match()
	assert_true(host.record_result(3, 1, false, [], "first"))
	var client := TournamentCoordinator.new(func() -> Variant: return null, Callable(),
			func() -> Variant: return null, Callable())
	client.adopt_remote(host.to_wire())
	assert_has(client.kept_game_ids(), "first", "a guest's own recording too, while in it")
	host.end_session()
	assert_has(host.kept_game_ids(), "first", "with another mode being played")
	host.begin_new_season(_draft(), _LENGTH, 10, _ALL_CLUBS)
	assert_true(host.kept_game_ids().is_empty())


# A save with a game to play, the leader's coordinator with nothing in session.
func _leader_with(of_season: bool) -> TournamentCoordinator:
	var leader: TournamentCoordinator = _coordinator()
	if of_season:
		leader.begin_new_season(_draft(), _LENGTH, 9, _ALL_CLUBS)
	else:
		leader.begin_new(_draft(), 9, _ALL_CLUBS)
	leader.end_session()
	return leader


# What a server that has nothing saved plays of it.
func _server_for(leader: TournamentCoordinator, of_season: bool) -> TournamentCoordinator:
	var server := TournamentCoordinator.new(func() -> Variant: return null,
			func(_save: Dictionary) -> void: fail_test("a server stores nothing"),
			func() -> Variant: return null,
			func(_save: Dictionary) -> void: fail_test("a server stores nothing"))
	assert_true(server.play_for_leader(leader.saved_wire(of_season), 1))
	return server


func test_a_server_plays_the_leaders_game_and_he_stores_the_result() -> void:
	var leader: TournamentCoordinator = _leader_with(false)
	var server: TournamentCoordinator = _server_for(leader, false)
	assert_true(server.may_seat(1))
	assert_false(server.may_seat(0), "humans keep to the side they came on")
	leader.adopt_remote(server.to_wire(), true)
	assert_eq(TournamentRules.player_game(leader.saved()), TournamentRules.player_game(server.active))
	assert_true(_play(server, true))
	assert_false(server.record_result(3, 1, false), "one start, one result")
	leader.adopt_remote(server.to_wire(), true)
	assert_eq(leader.saved().to_dict(), server.active.to_dict())
	leader.end_session()
	assert_true(leader.resume(), "the next round is his to play anywhere")


func test_a_season_on_a_server_is_the_same() -> void:
	var leader: TournamentCoordinator = _leader_with(true)
	var server: TournamentCoordinator = _server_for(leader, true)
	var game: int = SeasonRules.player_game(server.season)
	_play_season_game(server, true)
	leader.adopt_remote(server.to_wire(), true)
	assert_eq(leader.saved_season().to_dict(), server.season.to_dict())
	assert_ne(SeasonRules.player_game(leader.saved_season()), game)


func test_a_friend_at_the_server_stores_nothing() -> void:
	var server: TournamentCoordinator = _server_for(_leader_with(false), false)
	_play(server, true)
	_stored = null
	_coordinator().adopt_remote(server.to_wire())
	assert_null(_stored)


func test_only_the_saved_tournament_is_stored_over() -> void:
	var leader: TournamentCoordinator = _leader_with(false)
	var before: Dictionary = _stored
	var other: TournamentCoordinator = TournamentCoordinator.new(func() -> Variant: return null,
			func(_save: Dictionary) -> void: pass, func() -> Variant: return null,
			func(_save: Dictionary) -> void: pass)
	other.begin_new(_draft(), 10, _ALL_CLUBS)
	leader.adopt_remote(other.to_wire(), true)
	assert_eq(_stored, before)
	leader.adopt_remote({}, true)
	assert_eq(_stored, before)


func test_a_server_turns_down_what_has_no_game_left() -> void:
	var leader: TournamentCoordinator = _started()
	_play(leader, false)
	leader.end_session()
	for data: Dictionary in [leader.saved_wire(false), {}]:
		assert_false(_coordinator().play_for_leader(data, 0))


func test_a_finished_tournament_reopens_for_its_lobby() -> void:
	var leader: TournamentCoordinator = _started()
	_play(leader, false)
	leader.end_session()
	assert_false(leader.resume())
	assert_true(leader.reopen(false))
	assert_false(leader.reopen(true), "there is no season")
	assert_false(leader.is_active())
