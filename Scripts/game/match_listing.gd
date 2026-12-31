class_name MatchListing
extends RefCounted

# Host: keeps a match's row on the Open Games screen true while it is played.
# The lobby writes its own (LobbyManager). A match nobody can see listed (a
# party's, an offline one) writes to a lobby that is not in the list, or to none.
# A server has no Steam, so an open match there tells its players (PartyTrip).

var _state: GameStateMachine = null
var _bot_difficulty: int = 0
# () -> int
var _spectator_count: Callable = Callable()
# Null for a match nobody can join.
var _drop_ins: DropInSeats = null
var _queued: bool = false


func _init(state: GameStateMachine, registry: PlayerRegistry, bot_difficulty: int,
		spectator_count: Callable, drop_ins: DropInSeats) -> void:
	_state = state
	_bot_difficulty = bot_difficulty
	_spectator_count = spectator_count
	_drop_ins = drop_ins
	registry.player_added.connect(_on_player)
	registry.player_removed.connect(_on_player)
	NetworkManager.peer_joined.connect(_on_peer)
	NetworkManager.peer_disconnected.connect(_on_peer)
	GameManager.phase_changed.connect(_on_phase)
	GameManager.score_changed.connect(_on_score)
	GameManager.game_reset.connect(publish_soon)
	publish_soon()


# At the end of the frame: a player coming or going is several changes, and the
# signals fire in the middle of them.
func publish_soon() -> void:
	if _queued:
		return
	_queued = true
	_publish.call_deferred()


func listing() -> OpenGame:
	var game := OpenGame.new()
	game.team_size = _state.team_size
	game.rule_set = _state.rule_set
	game.num_periods = _state.num_periods
	game.period_duration = _state.period_duration
	game.bot_difficulty = _bot_difficulty
	game.stage = OpenGame.Stage.OVER if _state.current_phase == GamePhase.Phase.GAME_OVER \
			else OpenGame.Stage.PLAYING
	game.period = _state.current_period
	game.home_score = _state.scores[0]
	game.away_score = _state.scores[1]
	for peer_id: int in _state.players:
		if not NetworkManager.is_bot_peer(peer_id):
			game.humans += 1
	game.goes_on = NetworkManager.goes_on
	if _drop_ins != null:
		game.open_seats = _drop_ins.open_seats()
		game.side_seats = [_drop_ins.open_seats_on(0), _drop_ins.open_seats_on(1)]
	game.watch_seats = maxi(GameRules.MAX_SPECTATORS - int(_spectator_count.call()), 0)
	return game


func _publish() -> void:
	_queued = false
	if not NetworkManager.is_dedicated_server:
		SteamManager.publish_game(listing())
	elif NetworkManager.match_config.open:
		NetworkManager.send_listing(listing().to_text())


func _on_player(_record: PlayerRecord) -> void:
	publish_soon()


func _on_peer(_peer_id: int) -> void:
	publish_soon()


func _on_phase(_phase: GamePhase.Phase) -> void:
	publish_soon()


func _on_score(_home: int, _away: int) -> void:
	publish_soon()
