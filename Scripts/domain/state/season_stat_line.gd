class_name SeasonStatLine
extends RefCounted
## One player's numbers, for a game or added up over many: a skater's, or a
## goalie's. `key` says whose, so a man's games add up whatever he is called.

const GOALIE_POSITION: String = "G"
# The season's own player. The save is theirs alone, so they need no other name
# in it.
const OWNER_KEY: String = "owner"

const _COUNT: int = 15

var key: String = ""
var club: int = TournamentRules.NO_CLUB
var player_name: String = ""
var number: int = 0
var position: String = ""  # PlayerRules.POSITION_NAMES, or GOALIE_POSITION
var is_human: bool = false

var games: int = 0
var goals: int = 0
var assists: int = 0
var shots: int = 0  # on goal
var hits: int = 0
var blocks: int = 0
var takeaways: int = 0
# A goalie's.
var wins: int = 0
var losses: int = 0  # in regulation
var overtime_losses: int = 0
var shots_against: int = 0
var goals_against: int = 0
var shutouts: int = 0
# What his club did in front of him.
var team_goals: int = 0
var team_shots: int = 0


static func bot_key(of_club: int, bot_name: String) -> String:
	return "%d:%s" % [of_club, bot_name]


static func goalie_key(of_club: int) -> String:
	return "%d:%s" % [of_club, GOALIE_POSITION]


static func for_skater(whose: String, of_club: int, named: String, wearing: int,
		slot: int) -> SeasonStatLine:
	var line := SeasonStatLine.new()
	line.key = whose
	line.club = of_club
	line.player_name = named
	line.number = wearing
	line.position = PlayerRules.position_name(slot)
	line.games = 1
	return line


# A goalie's line for one game that ended `scored` to `conceded` for his club,
# which took `taken` shots and gave up `faced`.
static func for_goalie(of_club: int, named: String, wearing: int, taken: int, faced: int,
		scored: int, conceded: int, overtime: bool) -> SeasonStatLine:
	var line := SeasonStatLine.new()
	line.key = goalie_key(of_club)
	line.club = of_club
	line.player_name = named
	line.number = wearing
	line.position = GOALIE_POSITION
	line.games = 1
	line.shots_against = maxi(faced, conceded)
	line.goals_against = conceded
	line.wins = 1 if scored > conceded else 0
	line.overtime_losses = 1 if scored < conceded and overtime else 0
	line.losses = 1 if scored < conceded and not overtime else 0
	line.shutouts = 1 if conceded == 0 else 0
	line.team_goals = scored
	line.team_shots = maxi(taken, scored)
	return line


func is_goalie() -> bool:
	return position == GOALIE_POSITION


func points() -> int:
	return goals + assists


func saves() -> int:
	return shots_against - goals_against


# Adds a later game's line. Who he is comes from the latest: a player can change
# their name, number or position between games.
func add(game: SeasonStatLine) -> void:
	player_name = game.player_name
	number = game.number
	position = game.position
	var sums: Array[int] = _counts()
	var more: Array[int] = game._counts()
	for i: int in sums.size():
		sums[i] += more[i]
	_take_counts(sums)


func to_array() -> Array:
	return [key, club, player_name, number, position, is_human, PackedInt32Array(_counts())]


# Null for anything that is not a line.
static func from_variant(value: Variant) -> SeasonStatLine:
	if not value is Array or (value as Array).size() != 7:
		return null
	var raw: Array = value
	if not raw[0] is String or not raw[1] is int or not raw[2] is String or not raw[3] is int \
			or not raw[4] is String or not raw[5] is bool or not raw[6] is PackedInt32Array:
		return null
	if (raw[6] as PackedInt32Array).size() != _COUNT:
		return null
	var line := SeasonStatLine.new()
	line.key = raw[0]
	line.club = raw[1]
	line.player_name = raw[2]
	line.number = raw[3]
	line.position = raw[4]
	line.is_human = raw[5]
	var counts: Array[int] = []
	counts.assign(Array(raw[6] as PackedInt32Array))
	line._take_counts(counts)
	return line


# The one list of what is counted, in the order it is stored.
func _counts() -> Array[int]:
	return [games, goals, assists, shots, hits, blocks, takeaways, wins, losses,
			overtime_losses, shots_against, goals_against, shutouts, team_goals,
			team_shots]


func _take_counts(counts: Array[int]) -> void:
	games = counts[0]
	goals = counts[1]
	assists = counts[2]
	shots = counts[3]
	hits = counts[4]
	blocks = counts[5]
	takeaways = counts[6]
	wins = counts[7]
	losses = counts[8]
	overtime_losses = counts[9]
	shots_against = counts[10]
	goals_against = counts[11]
	shutouts = counts[12]
	team_goals = counts[13]
	team_shots = counts[14]
