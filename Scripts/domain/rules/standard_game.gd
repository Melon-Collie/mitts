class_name StandardGame
extends RefCounted

# The game a party plays without a custom lobby: fixed rules, the party together
# on the home side, and bots in every seat left over
# (docs/open-games-plan.md, Quick Play). What the leader picks is the size and how
# good the bots are. The next one starts by itself when it is over.

const RULE_SET: int = GameRules.RuleSet.NHL
const PARTY_SIDES: Array[int] = [0]


# One difficulty for every bot on the ice, goalies included.
static func config(team_size: int, difficulty: int, home_color_slot: int, away_color_slot: int,
		game_id: String) -> MatchConfig:
	var c := MatchConfig.new()
	c.game_id = game_id
	c.team_size = team_size
	c.rule_set = RULE_SET
	c.bot_difficulty = difficulty
	c.goalie_difficulty = difficulty
	c.home_color_slot = home_color_slot
	c.away_color_slot = away_color_slot
	c.goes_on = true
	return c


static func fits(players: int, team_size: int) -> bool:
	return players <= team_size


# The smallest game with room for them on one side, or the biggest there is.
static func size_for(players: int) -> int:
	for size: int in GameRules.TEAM_SIZE_OPTIONS:
		if fits(players, size):
			return size
	return GameRules.TEAM_SIZE_OPTIONS.back()


# The LobbySlotKeys nobody in `seats` (team id, slot) sits at.
static func bot_seats(seats: Array[Vector2i], team_size: int) -> Array[int]:
	var open: Array[int] = []
	for team_id: int in 2:
		for slot: int in team_size:
			if not seats.has(Vector2i(team_id, slot)):
				open.append(LobbySlotKey.encode(team_id, slot))
	return open
