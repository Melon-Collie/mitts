class_name SeasonState
extends RefCounted
## One season's stored facts: the league, how many games each club plays, and
## the score of every one played, with every player's numbers added up. The table
## and who is through are read off the results by SeasonRules and never stored.
## `to_dict` is both the save format and
## the wire format.

const VERSION: int = 1
const UNPLAYED: int = -1
const MAX_SCORE: int = 254

const _BYTES_A_GAME: int = 3  # home, away, overtime
const _UNPLAYED_BYTE: int = 255

# Drew the schedule, and seeds every simulated game.
var rng_seed: int = 0
# The clubs (TeamColorRegistry slots) in the order the schedule was drawn.
var clubs: Array[int] = []
# Regular-season games a club.
var length: int = 0
# The playoffs. It holds the player's club and the match settings from the day
# the season is created; its field stays empty until the regular season is over.
var cup := TournamentState.new()
# Every player's numbers, the regular season's and the playoffs'.
var stats := SeasonStatBook.new()
var playoff_stats := SeasonStatBook.new()

# A season runs to hundreds of games, so scores are packed: every one of them is
# in each save and in each copy sent to a client.
var _results := PackedByteArray()
# The session game id of each game the player played, which names its replay on
# whichever machine recorded it. By regular-season game, the playoffs' numbered
# on from those. A season stored before these were kept has none for its games.
var _game_ids: Dictionary[int, String] = {}


# Empties the results of a season whose clubs and length are set.
func clear_results() -> void:
	_results.resize(game_count() * _BYTES_A_GAME)
	_results.fill(_UNPLAYED_BYTE)


func games_a_round() -> int:
	return floori(clubs.size() / 2.0)


func game_count() -> int:
	return length * games_a_round()


func is_played(game: int) -> bool:
	return game >= 0 and (game + 1) * _BYTES_A_GAME <= _results.size() \
			and _results[game * _BYTES_A_GAME] != _UNPLAYED_BYTE


func home_score(game: int) -> int:
	return _results[game * _BYTES_A_GAME] if is_played(game) else UNPLAYED


func away_score(game: int) -> int:
	return _results[game * _BYTES_A_GAME + 1] if is_played(game) else UNPLAYED


func went_to_overtime(game: int) -> bool:
	return is_played(game) and _results[game * _BYTES_A_GAME + 2] != 0


# A raw write: whether the result is a legal one is SeasonRules' question.
func set_result(game: int, home: int, away: int, overtime: bool) -> void:
	if game < 0 or game >= game_count():
		return
	_results[game * _BYTES_A_GAME] = clampi(home, 0, MAX_SCORE)
	_results[game * _BYTES_A_GAME + 1] = clampi(away, 0, MAX_SCORE)
	_results[game * _BYTES_A_GAME + 2] = 1 if overtime else 0


# Empty for a game nobody played, or one from before ids were kept.
func game_id(game: int) -> String:
	return _game_ids.get(game, "")


func game_ids() -> Array[String]:
	return _game_ids.values()


func playoff_game_id(cup_game: int) -> String:
	return game_id(game_count() + cup_game)


func set_game_id(game: int, id: String) -> void:
	if not id.is_empty():
		_game_ids[game] = id


func set_playoff_game_id(cup_game: int, id: String) -> void:
	set_game_id(game_count() + cup_game, id)


func to_dict() -> Dictionary:
	return {
		"season_version": VERSION,
		"rng_seed": rng_seed,
		"clubs": clubs.duplicate(),
		"length": length,
		"results": _results.duplicate(),
		"cup": cup.to_dict(),
		"stats": stats.to_array(),
		"playoff_stats": playoff_stats.to_array(),
		"game_ids": _game_ids.duplicate(),
	}


# Whether a stored or sent dictionary is meant as a season rather than a
# tournament.
static func is_season(value: Variant) -> bool:
	return value is Dictionary and (value as Dictionary).has("season_version")


# Whether a season's dictionary holds its players' numbers. One stored before a
# season kept any reads as a season with empty books.
static func has_stats(value: Variant) -> bool:
	return is_season(value) and (value as Dictionary).has("stats")


# Null for anything that is not a season of this version and shape; whether the
# season it describes is a possible one is SeasonRules.is_valid's question.
static func from_variant(value: Variant) -> SeasonState:
	if not is_season(value):
		return null
	var raw: Dictionary = value
	if not _is_number(raw["season_version"]) or int(raw["season_version"]) != VERSION:
		return null
	var raw_clubs: Variant = raw.get("clubs")
	var raw_results: Variant = raw.get("results")
	var raw_length: Variant = raw.get("length")
	if not raw_clubs is Array or not raw_results is PackedByteArray or not _is_number(raw_length):
		return null
	var state := SeasonState.new()
	for club: Variant in (raw_clubs as Array):
		if not _is_number(club):
			return null
		state.clubs.append(int(club))
	state.length = int(raw_length)
	if (raw_results as PackedByteArray).size() != state.game_count() * _BYTES_A_GAME:
		return null
	state._results = (raw_results as PackedByteArray).duplicate()
	state.rng_seed = int(raw.get("rng_seed", 0))
	state.cup = TournamentState.from_variant(raw.get("cup"))
	state.stats = SeasonStatBook.from_variant(raw.get("stats", []))
	state.playoff_stats = SeasonStatBook.from_variant(raw.get("playoff_stats", []))
	if state.cup == null or state.stats == null or state.playoff_stats == null:
		return null
	var raw_ids: Variant = raw.get("game_ids")
	if raw_ids is Dictionary:
		for game: Variant in (raw_ids as Dictionary):
			var id: Variant = raw_ids[game]
			if _is_number(game) and id is String:
				state.set_game_id(int(game), id)
	return state


static func _is_number(value: Variant) -> bool:
	return value is int or value is float
