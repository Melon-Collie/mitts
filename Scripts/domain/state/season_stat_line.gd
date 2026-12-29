class_name SeasonStatLine
extends RefCounted
## What one skater, goalie or club has done: over a season as a row of
## SeasonStats, or in one game as a line of its box score.

enum Kind { SKATER, GOALIE, CLUB }

# Indexes into `counts`. It is the save and wire order, so a new one goes at the
# end. A club's are its team's totals, and only a goalie or a club has the
# *_AGAINST ones.
enum Stat {
	GAMES, GOALS, ASSISTS, SHOTS, HITS, BLOCKS, TAKEAWAYS, GAME_WINNERS, PIM_SECONDS,
	PP_GOALS, PP_CHANCES, SHOTS_AGAINST, GOALS_AGAINST, WINS, SHUTOUTS, PP_GOALS_AGAINST,
	KILLS_FACED,
}

# `person` of a player nobody plays, and of the season's own player. A guest's is
# their Steam id.
const BOT: int = 0
const HOST: int = -1

var kind: Kind = Kind.SKATER
var club: int = -1
var person: int = BOT
var player_name: String = ""
var number: int = 0
var slot: int = 0  # a skater's lineup slot (PlayerRules.POSITION_NAMES)
var counts := PackedInt32Array()


func _init(line_kind: Kind = Kind.SKATER, of_club: int = -1) -> void:
	kind = line_kind
	club = of_club
	counts.resize(Stat.size())


func count(stat: Stat) -> int:
	return counts[stat]


func add(stat: Stat, amount: int = 1) -> void:
	counts[stat] += amount


func points() -> int:
	return counts[Stat.GOALS] + counts[Stat.ASSISTS]


func per_game(stat: Stat) -> float:
	return counts[stat] / float(maxi(counts[Stat.GAMES], 1))


# Of the shots faced, the share stopped; 0 with none faced.
func save_share() -> float:
	return 1.0 - _share(Stat.GOALS_AGAINST, Stat.SHOTS_AGAINST) \
			if counts[Stat.SHOTS_AGAINST] > 0 else 0.0


# Of the shots taken, the share that went in.
func shooting_share() -> float:
	return _share(Stat.GOALS, Stat.SHOTS)


func power_play_share() -> float:
	return _share(Stat.PP_GOALS, Stat.PP_CHANCES)


func penalty_kill_share() -> float:
	return 1.0 - _share(Stat.PP_GOALS_AGAINST, Stat.KILLS_FACED) \
			if counts[Stat.KILLS_FACED] > 0 else 0.0


# Whether `other` is the same player or club. A person goes by who they are, so
# changing a name mid-season keeps the row; a bot has only his name.
func is_same(other: SeasonStatLine) -> bool:
	if kind != other.kind or club != other.club or person != other.person:
		return false
	return person != BOT or player_name == other.player_name


# Adds a game to a season's row, which takes its latest name, number and slot.
func add_line(game: SeasonStatLine) -> void:
	player_name = game.player_name
	number = game.number
	slot = game.slot
	for stat: int in counts.size():
		counts[stat] += game.counts[stat]


func to_array() -> Array:
	return [kind, club, person, player_name, number, slot, counts.duplicate()]


# Null for anything that is not a row.
static func from_variant(value: Variant) -> SeasonStatLine:
	if not value is Array or (value as Array).size() != 7:
		return null
	var raw: Array = value
	for i: int in [0, 1, 2, 4, 5]:
		if not raw[i] is int:
			return null
	if raw[0] < 0 or raw[0] >= Kind.size() or not raw[3] is String \
			or not raw[6] is PackedInt32Array:
		return null
	var line := SeasonStatLine.new(raw[0] as Kind, raw[1])
	line.person = raw[2]
	line.player_name = raw[3]
	line.number = clampi(raw[4], 0, 99)
	line.slot = clampi(raw[5], 0, PlayerRules.POSITION_NAMES.size() - 1)
	var stored: PackedInt32Array = raw[6]
	for stat: int in mini(stored.size(), line.counts.size()):
		line.counts[stat] = maxi(stored[stat], 0)
	return line


func _share(part: Stat, whole: Stat) -> float:
	return counts[part] / float(maxi(counts[whole], 1))
