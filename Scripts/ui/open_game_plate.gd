class_name OpenGamePlate
extends MenuPlate

# One game on the Open Games screen: its host and rules, then how it stands, who
# is in it, how far away it is and what pressing it does, in columns that line up
# down the list.

const _STATE_PX: float = 190.0
const _PLAYERS_PX: float = 150.0
const _PING_PX: float = 90.0
const _ACTION_PX: float = 80.0
const _FULL_ALPHA: float = 0.45


# `players`: how many are joining. A party goes where all of it can play.
func _init(game: OpenGame, players: int) -> void:
	super("", game.name if not game.name.is_empty() else tr(&"PLAY_UNNAMED_GAME"),
			LobbySettingsPanel.summary(game.team_size, game.num_periods, game.period_duration,
					game.rule_set, game.bot_difficulty))
	_add_column(_state_text(game), _STATE_PX)
	_add_column(tr(&"OPEN_GAME_PLAYERS") % [game.humans, game.seats()], _PLAYERS_PX)
	_add_column("" if game.ping_ms == OpenGame.UNKNOWN_PING
			else tr(&"OPEN_GAME_PING") % game.ping_ms, _PING_PX)
	_add_column(_action_text(game, players), _ACTION_PX)
	if not (game.fits(players) or (players == 1 and game.can_watch())):
		disabled = true
		focus_mode = Control.FOCUS_NONE
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = _FULL_ALPHA


func _add_column(text_in: String, width: float) -> void:
	var label: Label = _quiet_label(16, MenuStyle.NAME_FONT, text_in)
	label.custom_minimum_size.x = width
	_row.add_child(label)


func _state_text(game: OpenGame) -> String:
	if game.stage == OpenGame.Stage.LOBBY:
		return tr(&"OPEN_GAME_LOBBY")
	var when: String = tr(&"OPEN_GAME_OVER") if game.stage == OpenGame.Stage.OVER \
			else HudChrome.period_name(game.period, game.num_periods)
	return tr(&"OPEN_GAME_SCORE") % [when, game.home_score, game.away_score]


func _action_text(game: OpenGame, players: int) -> String:
	if game.fits(players):
		return tr(&"OPEN_GAME_JOIN")
	if players > 1:
		return tr(&"OPEN_GAME_NO_ROOM")
	return tr(&"OPEN_GAME_WATCH") if game.can_watch() else tr(&"OPEN_GAME_FULL")
