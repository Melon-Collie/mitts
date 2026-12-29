class_name LobbyTournamentMode
extends Node
## What the lobby does differently while the session is a tournament: the
## bracket picks the two clubs and the match settings, humans sit only on the
## player's side, and the opponent is always a full team of bots. LobbyManager
## asks; this never touches the lobby's own state.

# A replay to watch, picked on one of the session's boards.
@warning_ignore("unused_signal")
signal watch_pressed(path: String)

var _state: TournamentState = null
# The game this lobby is for: the player's next, or their last once it is over.
var _game: int = TournamentRules.NO_GAME
var _overlay: BracketOverlay = null


# Null outside a tournament.
static func for_session() -> LobbyTournamentMode:
	if not GameManager.tournament.is_active():
		return null
	if GameManager.tournament.season != null:
		return LobbySeasonMode.for_season(GameManager.tournament.season)
	return for_state(GameManager.tournament.active)


static func for_state(tournament: TournamentState) -> LobbyTournamentMode:
	var mode := LobbyTournamentMode.new()
	mode._take_state(tournament)
	return mode


func _ready() -> void:
	_overlay = BracketOverlay.new()
	add_child(_overlay)


func _take_state(tournament: TournamentState) -> void:
	_state = tournament
	_game = TournamentRules.player_game(_state)
	if _game == TournamentRules.NO_GAME:
		_game = TournamentRules.last_player_game(_state)


# No game left to play: the player's club is out or has the cup.
func is_over() -> bool:
	return TournamentRules.player_game(_state) == TournamentRules.NO_GAME


func state() -> TournamentState:
	return _state


func home_club() -> int:
	return TournamentRules.home_club(_state, _game)


func away_club() -> int:
	return TournamentRules.away_club(_state, _game)


# The side the player's club takes: 0 at home, 1 away.
func club_side() -> int:
	return 0 if home_club() == _state.player_club else 1


func may_seat(team_id: int) -> bool:
	return team_id == club_side() or team_id == GameRules.SPECTATOR_TEAM_ID


func header_text() -> String:
	if is_over():
		return tr(&"TOURNAMENT_TITLE")
	return tr(&"TOURNAMENT_LOBBY_TITLE") % TournamentCopy.round_name(TournamentRules.round_of(_game))


# Host: tells the public game browser which round this lobby is playing. A
# no-op until the lobby is online.
func advertise() -> void:
	if not NetworkManager.is_host:
		return
	SteamManager.set_lobby_data(_lobby_data_key(), "" if is_over() else _tag())


func stop_advertising() -> void:
	if NetworkManager.is_host:
		SteamManager.set_lobby_data(_lobby_data_key(), "")


func _lobby_data_key() -> String:
	return SteamManager.LOBBY_KEY_TOURNAMENT_ROUND


func _tag() -> String:
	return str(TournamentRules.round_of(_game))


# What there is to look at from the lobby: each one's name, and what opens it
# over the control it is given.
func boards() -> Dictionary[StringName, Callable]:
	return {&"TOURNAMENT_BRACKET": open_bracket}


# The one the lobby opens on: the draw the first time, the round just played
# after that.
func open_first_board(background: Control) -> void:
	open_bracket(background)


# What the lobby puts over its bar: its rosters, as they are or as part of more.
func frame(rosters: Control) -> Control:
	return rosters


# How many of the guests who will skate are ready.
func show_ready(_ready_count: int, _guests: int) -> void:
	pass


# Whether the lobby can be left for a replay as it stands.
func offer_replays(_offered: bool) -> void:
	pass


# What the host's one loud button does.
func start_text() -> String:
	return tr(&"TOURNAMENT_FINISH") if is_over() else tr(&"LOBBY_START")


func open_bracket(background: Control) -> void:
	_overlay.open(_state, background)


# How long the match settings, and a change to the club's own options, last.
func settings_note() -> String:
	return tr(&"LOBBY_SETTINGS_TOURNAMENT")


func options_note() -> String:
	return tr(&"TEAM_OPTIONS_LAST_CUP")


# Names the game the lobby is for among the session's.
func roster_key() -> int:
	return _game


# Overwrites the parts of a game-start config the bracket decides. Overtime is
# forced on: every one of these games has a winner.
func apply_to_config(config: Dictionary) -> void:
	config["home_color_slot"] = home_club()
	config["away_color_slot"] = away_club()
	config["num_periods"] = _state.num_periods
	config["period_duration"] = _state.period_duration
	config["ot_enabled"] = true
	config["rule_set"] = _state.rule_set
	config["team_size"] = _state.team_size
	config["fighting"] = _state.fighting


# Host. The bots seated on the player's side keep their seats, moved to the side
# the club has now, so its line stays together through the cup; every other bot
# seat is emptied for the new opponent. The caller refills the open seats. A
# lobby reopened on the game it last seated changes nothing.
func carry_bot_teammates() -> void:
	var coordinator: TournamentCoordinator = GameManager.tournament
	if coordinator.roster_game == roster_key():
		return
	coordinator.roster_game = roster_key()
	var side: int = club_side()
	var slots: Dictionary[int, bool] = {}
	var identities: Dictionary[int, Dictionary] = {}
	for key: int in NetworkManager.pending_bot_slots:
		if LobbySlotKey.team_id(key) != coordinator.roster_side:
			continue
		var moved: int = LobbySlotKey.encode(side, LobbySlotKey.slot(key))
		slots[moved] = true
		if NetworkManager.pending_bot_identities.has(key):
			identities[moved] = NetworkManager.pending_bot_identities[key]
	NetworkManager.pending_bot_slots = slots
	NetworkManager.pending_bot_identities = identities
	coordinator.roster_side = side


# A club as this lobby names it: its seed, then its name.
func club_label(club: int) -> String:
	return TournamentCopy.seeded_club(_state, club)
