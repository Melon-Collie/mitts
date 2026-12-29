class_name TournamentCoordinator
extends RefCounted
## The tournament or season a session is playing, and the one save behind each.
##
## A season is a schedule in front of a tournament: `season` is non-null while one
## is being played, and `active` is then its playoffs, which hold the club, the
## match settings and the tactics from its first day.
##
## `active` is non-null from the moment a tournament's lobby opens until the
## session ends (GameManager ends it on every NetworkManager reset), so any
## match played while it is set is the player's next tournament game. The save
## outlives the session and is what `resume` picks up.
##
## The host owns both. A client's `active` is a mirror of the host's
## (`adopt_remote`), never stored and never recorded into.

signal changed
# The player's club won the final in this session: on the host as the result is
# recorded, on a client as the host's copy of it arrives.
signal cup_won

var active: TournamentState = null
# Null when the session is a tournament of its own.
var season: SeasonState = null

# The side (0 or 1) the player's club holds in the lobby roster as it stands,
# -1 before the session's first lobby has seated anyone. The club changes sides
# between games, and the lobby reads this to know which seats were its own.
var roster_side: int = -1
# The game that roster was seated for (LobbyTournamentMode.roster_key), so a
# lobby reopened on the same game (one abandoned, or the last of a finished
# tournament) keeps its bots.
var roster_game: int = TournamentRules.NO_GAME

var _load_save: Callable   # () -> Variant, the dictionary last stored
var _store_save: Callable  # (Dictionary) -> void
var _load_season: Callable   # as _load_save, for the season's own save
var _store_season: Callable
# Set when the lobby starts a game and cleared when its result is recorded, so
# one start records one result however many times a game-over is reported.
var _awaiting_result: bool = false


func _init(load_save: Callable, store_save: Callable, load_season: Callable,
		store_season: Callable) -> void:
	_load_save = load_save
	_store_save = store_save
	_load_season = load_season
	_store_season = store_season


func is_active() -> bool:
	return active != null


# The stored tournament, in progress or finished, or null when there is none or
# what is stored is not a possible bracket.
func saved() -> TournamentState:
	var state: TournamentState = TournamentState.from_variant(_load_save.call())
	return state if TournamentRules.is_valid(state) else null


# As `saved`, for the season.
func saved_season() -> SeasonState:
	var stored: Variant = _load_season.call()
	var state: SeasonState = SeasonState.from_variant(stored)
	if not SeasonRules.is_valid(state):
		return null
	if not SeasonState.has_stats(stored):
		SeasonRules.rebuild_stats(state)
	return state


# The games whose replays outlast the purge: the saved season's, until another
# replaces it, and those of the season this session is playing, which on a client
# is the host's.
func kept_game_ids() -> Array[String]:
	var ids: Array[String] = []
	for kept: SeasonState in [season, saved_season()]:
		if kept != null:
			ids.append_array(kept.game_ids())
	return ids


# Draws a bracket for `draft` (its player_club and match settings are the
# caller's), stores it over any earlier save and makes it the session's.
func begin_new(draft: TournamentState, rng_seed: int, all_clubs: Array[int]) -> bool:
	draft.rng_seed = rng_seed
	draft.clubs_by_seed = TournamentRules.draw(rng_seed, draft.player_club, all_clubs)
	if not TournamentRules.is_valid(draft):
		return false
	_set_active(draft)
	_store()
	return true


# Makes the stored tournament the session's. False when there is none, or it is
# already over.
func resume() -> bool:
	var state: TournamentState = saved()
	if state == null or TournamentRules.status(state) != TournamentRules.Status.IN_PROGRESS:
		return false
	_set_active(state)
	return true


# Draws a schedule of `length` games a club for `draft` (as begin_new's), stores
# it over any earlier season and makes it the session's.
func begin_new_season(draft: TournamentState, length: int, rng_seed: int,
		all_clubs: Array[int]) -> bool:
	var state := SeasonState.new()
	state.rng_seed = rng_seed
	state.length = length
	state.cup = draft
	state.clubs = SeasonRules.draw(rng_seed, draft.player_club, all_clubs)
	state.clear_results()
	if not SeasonRules.is_valid(state):
		return false
	_set_active(state.cup, state)
	_store()
	return true


func resume_season() -> bool:
	var state: SeasonState = saved_season()
	if state == null or SeasonRules.is_over(state):
		return false
	_set_active(state.cup, state)
	return true


# The systems the player's club plays for the rest of the cup
# (AITeamTactics.to_dict), or empty for its own.
func set_tactics(tactics: Dictionary) -> void:
	if active == null:
		return
	active.tactics = tactics
	_store()
	changed.emit()


# Leaves the tournament without touching its save.
func end_session() -> void:
	if active == null:
		return
	_set_active(null)


# What a client is sent: the season or the tournament, or the empty dictionary
# for neither.
func to_wire() -> Dictionary:
	if season != null:
		return season.to_dict()
	return active.to_dict() if active != null else {}


# Client: takes the host's copy as the session's. Anything that is not a possible
# season or bracket, the empty dictionary included, means there is none.
func adopt_remote(data: Variant) -> void:
	# A copy that is already won when it first arrives (a lobby joined after the
	# final) is someone else's cup.
	var was_in_final: bool = active != null \
			and TournamentRules.player_game(active) == TournamentRules.FINAL
	if SeasonState.is_season(data):
		var sent: SeasonState = SeasonState.from_variant(data)
		season = sent if SeasonRules.is_valid(sent) else null
		active = season.cup if season != null else null
	else:
		var state: TournamentState = TournamentState.from_variant(data)
		season = null
		active = state if TournamentRules.is_valid(state) else null
	changed.emit()
	if was_in_final and active != null \
			and TournamentRules.status(active) == TournamentRules.Status.CHAMPION:
		cup_won.emit()


# Whether a human may take a seat on `team_id`. In a tournament the humans all
# sit on the player's side; anywhere else, and before a lobby has seated
# anyone, every seat is open.
func may_seat(team_id: int) -> bool:
	if active == null or roster_side == -1:
		return true
	return team_id == roster_side or team_id == GameRules.SPECTATOR_TEAM_ID


# The lobby is starting the player's next game. False when there is none to play.
func begin_match() -> bool:
	_awaiting_result = _in_regular_season() or (active != null
			and TournamentRules.player_game(active) != TournamentRules.NO_GAME)
	return _awaiting_result


# The final score of the game `begin_match` started, home being side 0. Plays
# out the rest of the round, and the rest of the bracket once the player's club
# is out, then stores the lot. A season keeps `lines`, what everybody in it did,
# and `game_id`, which its replay is found by.
func record_result(home_score: int, away_score: int, overtime: bool,
		lines: Array[SeasonStatLine] = [], game_id: String = "") -> bool:
	if active == null or not _awaiting_result:
		return false
	var in_cup: bool = not _in_regular_season()
	var recorded: bool = false
	# The game being recorded: once it is, these name the next one.
	var season_game: int = SeasonRules.player_game(season) if not in_cup else SeasonRules.NO_GAME
	var cup_game: int = TournamentRules.player_game(active) if in_cup else TournamentRules.NO_GAME
	if not in_cup:
		recorded = SeasonRules.record(season, home_score, away_score, overtime, lines)
	elif season != null:
		recorded = SeasonRules.record_playoff(season, home_score, away_score, overtime, lines)
	else:
		recorded = TournamentRules.record_and_play_on(active, home_score, away_score, overtime)
	if not recorded:
		return false
	_awaiting_result = false
	if season != null and in_cup:
		season.set_playoff_game_id(cup_game, game_id)
	elif season != null:
		season.set_game_id(season_game, game_id)
	_store()
	changed.emit()
	if in_cup and TournamentRules.status(active) == TournamentRules.Status.CHAMPION:
		cup_won.emit()
	return true


func _in_regular_season() -> bool:
	return season != null and SeasonRules.status(season) == SeasonRules.Status.REGULAR


func _set_active(state: TournamentState, of_season: SeasonState = null) -> void:
	active = state
	season = of_season
	roster_side = -1
	roster_game = TournamentRules.NO_GAME
	_awaiting_result = false
	changed.emit()


func _store() -> void:
	if season != null:
		_store_season.call(season.to_dict())
	else:
		_store_save.call(active.to_dict())
