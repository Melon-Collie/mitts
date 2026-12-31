class_name QuickPlayRules

# Which open game Quick Play puts a party in. How good its bots are is left out:
# telling games apart by it would split a small pool further.

const ANY_SIZE: int = 0
# Past this a carrier's own stick starts to feel late.
const MAX_PING_MS: int = 120


# The one with the most people of those that fit, then the nearest; null for none.
# `turned_away` holds the servers that would not take the party a moment ago.
static func pick(games: Array[OpenGame], players: int, team_size: int,
		turned_away: Array[String] = []) -> OpenGame:
	var best: OpenGame = null
	for game: OpenGame in games:
		if not fits(game, players, team_size) \
				or (not game.server.is_empty() and game.server in turned_away):
			continue
		if best == null or OpenGame.comes_before(game, best):
			best = game
	return best


static func fits(game: OpenGame, players: int, team_size: int) -> bool:
	return (team_size == ANY_SIZE or game.team_size == team_size) \
			and game.rule_set == StandardGame.RULE_SET \
			and _is_worth_joining(game) \
			and game.fits_on_a_side(players) \
			and (game.ping_ms == OpenGame.UNKNOWN_PING or game.ping_ms <= MAX_PING_MS)


# A lobby may never start, and a game in its last period is nearly over. One that
# is over is worth it only if the next starts by itself.
static func _is_worth_joining(game: OpenGame) -> bool:
	match game.stage:
		OpenGame.Stage.PLAYING:
			return game.period < game.num_periods
		OpenGame.Stage.OVER:
			return game.goes_on
	return false
