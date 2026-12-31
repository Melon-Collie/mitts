class_name MatchConfig
extends RefCounted

# A match started without a lobby: its rules and who sits where, for a dedicated
# server (docs/dedicated-server-plan.md) or a StandardGame on a player's machine,
# which seats its own party. A server's is JSON a backend wrote, so enums go
# by name and a SteamID goes as a string: a SteamID64 is past the 2^53 a JSON
# number holds exactly.

class Seat extends RefCounted:
	var team_id: int = 0
	var team_slot: int = 0
	# 0 for a bot.
	var steam_id: int = 0

	func is_bot() -> bool:
		return steam_id == 0

	func slot_key() -> int:
		return LobbySlotKey.encode(team_id, team_slot)


const _RULE_SETS: Dictionary[String, int] = {
	"off": GameRules.RuleSet.OFF,
	"arcade": GameRules.RuleSet.ARCADE,
	"nhl": GameRules.RuleSet.NHL,
}
# Bots and goalies share the three names; their enums are held equal by
# test_match_config.gd.
const _DIFFICULTIES: Dictionary[String, int] = {
	"easy": BotSkillProfile.Difficulty.EASY,
	"normal": BotSkillProfile.Difficulty.NORMAL,
	"hard": BotSkillProfile.Difficulty.HARD,
}

# Empty until the server mints one.
var game_id: String = ""
var team_size: int = GameRules.DEFAULT_TEAM_SIZE
var rule_set: int = GameRules.DEFAULT_RULE_SET
var num_periods: int = GameRules.NUM_PERIODS
var period_duration: float = GameRules.PERIOD_DURATION
var ot_enabled: bool = GameRules.OT_ENABLED
var ot_duration: float = GameRules.OT_DURATION
var fighting: bool = GameRules.FIGHTING_ENABLED
var bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL
var goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL
var home_color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
var away_color_slot: int = TeamColorRegistry.DEFAULT_AWAY_SLOT
var seats: Array[Seat] = []
# The player who may take the ones named here home, by SteamID; 0 for nobody.
var leader: int = 0
# Whether anyone else may join too, and if they do, whether a bot gives them a seat.
var open: bool = false
var late_joiners: bool = true
# What a friend of those named here has to show to join a match that is not open; ""
# if nobody else may.
var invite_code: String = ""
# Whether this is the next game of the leader's tournament or season, which he
# hands over once he is there (TournamentCoordinator.play_for_leader).
var cup: bool = false
# Whether the next game starts by itself when this one is over (Quick Play).
var goes_on: bool = false
# SteamIDs of those who came to watch.
var watchers: Array[int] = []
# What the host changed about each side; empty for both clubs' own.
var team_options: Array[TeamOptions] = []

# What is wrong with the source this was read from; "" when nothing is.
var _problem: String = ""


# Reads a config, taking the default for any key that is absent. A key that is
# present and wrong is a problem(), never a silent default: a server that
# started the wrong match would report nothing.
static func from_dict(d: Dictionary) -> MatchConfig:
	var c := MatchConfig.new()
	c.game_id = str(d.get("game_id", ""))
	c.team_size = int(d.get("team_size", c.team_size))
	c.num_periods = int(d.get("num_periods", c.num_periods))
	c.period_duration = float(d.get("period_duration", c.period_duration))
	c.ot_enabled = bool(d.get("ot_enabled", c.ot_enabled))
	c.ot_duration = float(d.get("ot_duration", c.ot_duration))
	c.fighting = bool(d.get("fighting", c.fighting))
	c.home_color_slot = int(d.get("home_color_slot", c.home_color_slot))
	c.away_color_slot = int(d.get("away_color_slot", c.away_color_slot))
	c.rule_set = c._named(d, "rule_set", _RULE_SETS, c.rule_set)
	c.bot_difficulty = c._named(d, "bot_difficulty", _DIFFICULTIES, c.bot_difficulty)
	c.goalie_difficulty = c._named(d, "goalie_difficulty", _DIFFICULTIES, c.goalie_difficulty)
	c.leader = str(d.get("leader", "0")).to_int()
	c.open = bool(d.get("open", c.open))
	c.late_joiners = bool(d.get("late_joiners", c.late_joiners))
	c.invite_code = str(d.get("invite_code", c.invite_code))
	c.cup = bool(d.get("cup", c.cup))
	c.goes_on = bool(d.get("goes_on", c.goes_on))
	var watching: Variant = d.get("watchers", [])
	if watching is Array:
		for steam_id: Variant in watching as Array:
			c.watchers.append(str(steam_id).to_int())
	else:
		c._note("watchers is not a list")
	var options: Variant = d.get("team_options", [])
	if options is Array:
		c.team_options.assign((options as Array).map(TeamOptions.from_variant))
	else:
		c._note("team_options is not a list")
	var listed: Variant = d.get("seats", [])
	if listed is Array:
		for entry: Variant in listed as Array:
			c._read_seat(entry)
	else:
		c._note("seats is not a list")
	if bool(d.get("fill_bots", false)):
		c.fill_with_bots()
	c._check()
	if c.cup and (c.leader == 0 or c.human_seats().is_empty()):
		c._note("a cup game has no leader")
	return c


static func from_json(text: String) -> MatchConfig:
	# The instance parser returns its error; JSON.parse_string logs one.
	var json := JSON.new()
	if json.parse(text) == OK and json.data is Dictionary:
		return from_dict(json.data as Dictionary)
	return unusable("the config is not a JSON object")


# A config that could not be read at all, carrying why.
static func unusable(why: String) -> MatchConfig:
	var c := MatchConfig.new()
	c._note(why)
	return c


func problem() -> String:
	return _problem


func bot_seats() -> Array[Seat]:
	var out: Array[Seat] = []
	for seat: Seat in seats:
		if seat.is_bot():
			out.append(seat)
	return out


func human_seats() -> Array[Seat]:
	var out: Array[Seat] = []
	for seat: Seat in seats:
		if not seat.is_bot():
			out.append(seat)
	return out


func seat_player(team_id: int, team_slot: int, steam_id: int) -> void:
	if steam_id <= 0:
		_note("seat %d/%d has no SteamID" % [team_id, team_slot])
		return
	var seat := Seat.new()
	seat.team_id = team_id
	seat.team_slot = team_slot
	seat.steam_id = steam_id
	seats.append(seat)


func seat_bot(team_id: int, team_slot: int) -> void:
	var seat := Seat.new()
	seat.team_id = team_id
	seat.team_slot = team_slot
	seats.append(seat)


# Whether somebody it does not name may join it.
func lets_in(invite: String) -> bool:
	return open or (not invite_code.is_empty() and invite == invite_code)


func add_watcher(steam_id: int) -> void:
	if steam_id <= 0:
		_note("a watcher has no SteamID")
		return
	watchers.append(steam_id)


func fill_with_bots() -> void:
	var taken: Dictionary[int, bool] = {}
	for seat: Seat in seats:
		taken[seat.slot_key()] = true
	for team_id: int in 2:
		for team_slot: int in clampi(team_size, 0, PlayerRules.MAX_PER_TEAM):
			if not taken.has(LobbySlotKey.encode(team_id, team_slot)):
				seat_bot(team_id, team_slot)


# From the dictionary a match start carries, as to_game_start makes one.
func take_settings(d: Dictionary) -> void:
	num_periods = d.num_periods
	period_duration = d.period_duration
	ot_enabled = d.ot_enabled
	ot_duration = d.ot_duration
	home_color_slot = d.home_color_slot
	away_color_slot = d.away_color_slot
	rule_set = d.rule_set
	team_size = d.team_size
	fighting = d.fighting
	game_id = d.game_id


# The dictionary a match start carries (NetworkManager.send_game_start).
func to_game_start() -> Dictionary:
	return {
		"num_periods": num_periods,
		"period_duration": period_duration,
		"ot_enabled": ot_enabled,
		"ot_duration": ot_duration,
		"home_color_slot": home_color_slot,
		"away_color_slot": away_color_slot,
		"rule_set": rule_set,
		"team_size": team_size,
		"fighting": fighting,
		"game_id": game_id,
	}


# What from_dict reads back into the same match. A bot's seat is written out, so
# `fill_bots` is never needed.
func to_dict() -> Dictionary:
	var listed: Array[Dictionary] = []
	for seat: Seat in seats:
		var entry: Dictionary = {"team": seat.team_id, "slot": seat.team_slot}
		if seat.is_bot():
			entry["bot"] = true
		else:
			entry["steam_id"] = str(seat.steam_id)
		listed.append(entry)
	var d: Dictionary = to_game_start()
	d["rule_set"] = _RULE_SETS.find_key(rule_set)
	d["bot_difficulty"] = _DIFFICULTIES.find_key(bot_difficulty)
	d["goalie_difficulty"] = _DIFFICULTIES.find_key(goalie_difficulty)
	d["leader"] = str(leader)
	d["open"] = open
	d["late_joiners"] = late_joiners
	d["invite_code"] = invite_code
	d["cup"] = cup
	d["goes_on"] = goes_on
	d["watchers"] = watchers.map(func(steam_id: int) -> String: return str(steam_id))
	d["team_options"] = team_options.map(
			func(side: TeamOptions) -> Dictionary: return side.to_dict())
	d["seats"] = listed
	return d


func _named(d: Dictionary, key: String, names: Dictionary[String, int], fallback: int) -> int:
	if not d.has(key):
		return fallback
	var given: String = str(d[key]).to_lower()
	if names.has(given):
		return names[given]
	_note("%s '%s' is not one of %s" % [key, d[key], ", ".join(names.keys())])
	return fallback


func _read_seat(entry: Variant) -> void:
	if not entry is Dictionary:
		_note("a seat is not an object")
		return
	var e: Dictionary = entry
	if not e.has("team") or not e.has("slot"):
		_note("a seat names no team or no slot")
		return
	var seat := Seat.new()
	seat.team_id = int(e.team)
	seat.team_slot = int(e.slot)
	var is_bot: bool = bool(e.get("bot", false))
	if not is_bot:
		# to_int reads the digits; int() of a String would go through a float.
		seat.steam_id = str(e.get("steam_id", "")).to_int()
		if seat.steam_id <= 0:
			_note("seat %d/%d is neither a bot nor a SteamID" % [seat.team_id, seat.team_slot])
			return
	seats.append(seat)


func _check() -> void:
	if not team_size in GameRules.TEAM_SIZE_OPTIONS:
		_note("team_size %d is not one of %s" % [team_size, GameRules.TEAM_SIZE_OPTIONS])
	if num_periods < 1:
		_note("num_periods is below 1")
	if period_duration <= 0.0:
		_note("period_duration is not positive")
	if ot_enabled and ot_duration <= 0.0:
		_note("ot_duration is not positive")
	var seen_seats: Dictionary[int, bool] = {}
	var seen_players: Dictionary[int, bool] = {}
	for seat: Seat in seats:
		if seat.team_id < 0 or seat.team_id > 1 or seat.team_slot < 0 \
				or seat.team_slot >= team_size:
			_note("seat %d/%d is not on a %dv%d sheet" % [
					seat.team_id, seat.team_slot, team_size, team_size])
			continue
		if seen_seats.has(seat.slot_key()):
			_note("seat %d/%d is listed twice" % [seat.team_id, seat.team_slot])
		seen_seats[seat.slot_key()] = true
		if seat.is_bot():
			continue
		if seen_players.has(seat.steam_id):
			_note("SteamID %d holds two seats" % seat.steam_id)
		seen_players[seat.steam_id] = true
	for steam_id: int in watchers:
		if steam_id <= 0:
			_note("a watcher has no SteamID")
		elif seen_players.has(steam_id):
			_note("SteamID %d is named twice" % steam_id)
		seen_players[steam_id] = true
	if leader != 0 and not seen_players.has(leader):
		_note("the leader %d is not in the match" % leader)


# Keeps the first problem: the later ones usually follow from it.
func _note(what: String) -> void:
	if _problem.is_empty():
		_problem = what
