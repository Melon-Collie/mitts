class_name QuickPlaySearch
extends RefCounted

# Asks Steam what is being played and picks the game a party should go to
# (QuickPlayRules), or none.

# Steam answers in well under a second or not at all.
const _ANSWER_WITHIN_S: float = 4.0

# Null when there is none to go to.
var found: OpenGame = null
var _games: Array[OpenGame] = []
var _is_answered: bool = false


func find(team_size: int, turned_away: Array[String]) -> void:
	if not SteamManager.is_available:
		return
	SteamManager.lobby_list_received.connect(_on_list, CONNECT_ONE_SHOT)
	SteamManager.request_lobby_list()
	var tree := Engine.get_main_loop() as SceneTree
	var give_up_ms: int = Time.get_ticks_msec() + int(_ANSWER_WITHIN_S * 1000.0)
	while not _is_answered and Time.get_ticks_msec() < give_up_ms:
		await tree.process_frame
	if not _is_answered:
		SteamManager.lobby_list_received.disconnect(_on_list)
	# Counted now: a friend may have joined while it waited.
	var players: int = NetworkManager.connected_peer_ids().size() + 1
	found = QuickPlayRules.pick(_games, players, team_size, turned_away)


func _on_list(games: Array[OpenGame], _other_versions: int) -> void:
	_is_answered = true
	_games = games.filter(func(game: OpenGame) -> bool:
		return game.lobby_id != SteamManager.current_lobby_id)
