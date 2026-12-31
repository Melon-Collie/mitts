class_name OpenGame
extends RefCounted

# One game on the Open Games screen: what its host tells the Steam lobby about it
# (to_text), and what everyone else reads back (from_text). Anyone can write a
# Steam lobby's data, so a listing is read strictly and one that says something
# impossible is no listing at all.

enum Stage { LOBBY, PLAYING, OVER }

const UNKNOWN_PING: int = -1
const _MAX_NAME: int = 48
const _MAX_PERIODS: int = 9
const _MAX_PERIOD_S: float = 3600.0
# Past any score or overtime a match reaches.
const _MAX_COUNT: int = 999
# Every server is Edgegap's and is under this name. Without the check a listing
# could send whoever joins it to any machine its writer likes.
const _SERVER_ADDRESS: String = "^[a-z0-9.-]+\\.edgegap\\.net:[0-9]{1,5}\\z"
# A player's machine, by his SteamID64: Steam connects to him, not to an address.
const _PLAYER_ADDRESS: String = "steam:%d"
const _PLAYER: String = "^steam:(7656[0-9]{13})\\z"

var team_size: int = GameRules.DEFAULT_TEAM_SIZE
var rule_set: int = GameRules.DEFAULT_RULE_SET
var num_periods: int = GameRules.NUM_PERIODS
var period_duration: float = GameRules.PERIOD_DURATION
var bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL
var stage: int = Stage.LOBBY
# Past num_periods in overtime.
var period: int = 1
var home_score: int = 0
var away_score: int = 0
var humans: int = 0
# Places on the ice someone joining now would be given, and in the gallery.
var open_seats: int = 0
var watch_seats: int = 0
# How many joining together could play on each side.
var side_seats: Array[int] = [0, 0]
# The next game starts by itself when this one is over.
var goes_on: bool = false

# What the listing does not say: the reader finds these out about the lobby.
var lobby_id: int = 0
var name: String = ""
var ping_ms: int = UNKNOWN_PING
# Where it is played (game_address).
var address: String = ""


func seats() -> int:
	return team_size * 2


func can_play() -> bool:
	return open_seats > 0


# Whether a party of this many could all play.
func fits(players: int) -> bool:
	return open_seats >= players


func fits_on_a_side(players: int) -> bool:
	return side_seats.max() >= players


func can_watch() -> bool:
	return watch_seats > 0


func to_text() -> String:
	return JSON.stringify({
		"size": team_size, "rules": rule_set, "periods": num_periods,
		"length": period_duration, "bots": bot_difficulty, "stage": stage, "period": period,
		"score": [home_score, away_score], "humans": humans, "open": open_seats,
		"watch": watch_seats, "sides": side_seats, "goes_on": goes_on,
	})


# Null for anything a host of this build would not have written.
static func from_text(text: String) -> OpenGame:
	# The instance parser returns its error; JSON.parse_string logs one.
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return null
	var d: Dictionary = json.data
	var score: Variant = d.get("score")
	var sides: Variant = d.get("sides")
	for pair: Variant in [score, sides]:
		if not pair is Array or (pair as Array).size() != 2:
			return null
	var game := OpenGame.new()
	game.team_size = _whole(d.get("size"), GameRules.TEAM_SIZE_OPTIONS.max())
	game.rule_set = _whole(d.get("rules"), GameRules.RULE_SET_NAMES.size() - 1)
	game.num_periods = _whole(d.get("periods"), _MAX_PERIODS)
	game.period_duration = _whole(d.get("length"), int(_MAX_PERIOD_S))
	game.bot_difficulty = _whole(d.get("bots"), BotSkillProfile.Difficulty.size() - 1)
	game.stage = _whole(d.get("stage"), Stage.size() - 1)
	game.period = _whole(d.get("period"), _MAX_COUNT)
	game.home_score = _whole((score as Array)[0], _MAX_COUNT)
	game.away_score = _whole((score as Array)[1], _MAX_COUNT)
	if not GameRules.TEAM_SIZE_OPTIONS.has(game.team_size):
		return null
	game.humans = _whole(d.get("humans"), game.seats())
	game.open_seats = _whole(d.get("open"), game.seats())
	game.watch_seats = _whole(d.get("watch"), GameRules.MAX_SPECTATORS)
	game.side_seats = [_whole((sides as Array)[0], game.team_size),
			_whole((sides as Array)[1], game.team_size)]
	if not d.get("goes_on") is bool:
		return null
	game.goes_on = d["goes_on"]
	for read: float in [game.side_seats[0], game.side_seats[1],
			game.rule_set, game.num_periods, game.period_duration,
			game.bot_difficulty, game.stage, game.period, game.home_score, game.away_score,
			game.humans, game.open_seats, game.watch_seats]:
		if read < 0.0:
			return null
	return game


# `raw` if it is where a game can be: one of our servers, or a player's machine. Else "".
static func game_address(raw: String) -> String:
	if player_at(raw) != 0:
		return raw
	return raw if RegEx.create_from_string(_SERVER_ADDRESS).search(raw) != null else ""


# The address of the game this player hosts, "" for no SteamID.
static func player_address(steam_id: int) -> String:
	return game_address(_PLAYER_ADDRESS % steam_id)


# The SteamID of whoever hosts at `where`, 0 for a server.
static func player_at(where: String) -> int:
	var found: RegExMatch = RegEx.create_from_string(_PLAYER).search(where)
	return found.get_string(1).to_int() if found != null else 0


# A name to set on one line, whatever its host called it.
static func clean_name(raw: String) -> String:
	var out: String = ""
	for i: int in raw.length():
		out += raw[i] if raw.unicode_at(i) >= 32 else " "
	return out.strip_edges().left(_MAX_NAME)


# The order of the screen: games to play in, then ones to watch, then full ones;
# within each the ones with the most people, then the nearest.
static func comes_before(a: OpenGame, b: OpenGame) -> bool:
	if a._rank() != b._rank():
		return a._rank() < b._rank()
	if a.humans != b.humans:
		return a.humans > b.humans
	if a.ping_ms != b.ping_ms:
		if a.ping_ms == UNKNOWN_PING or b.ping_ms == UNKNOWN_PING:
			return b.ping_ms == UNKNOWN_PING
		return a.ping_ms < b.ping_ms
	return a.lobby_id < b.lobby_id


func _rank() -> int:
	if can_play():
		return 0
	return 1 if can_watch() else 2


# -1 for anything but a number from 0 to `most`.
static func _whole(value: Variant, most: int) -> int:
	if not (value is float or value is int):
		return -1
	var number: float = value
	return int(number) if number >= 0.0 and number <= most else -1
