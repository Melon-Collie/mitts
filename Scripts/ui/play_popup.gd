class_name PlayPopup
extends MenuModal

# The single entry point for playing a match: a standard game against bots, a
# custom game's lobby (offline until the host flips its visibility selector to
# Friends / Public), a season or a tournament, and the way to the open games of
# others (OpenGamesPopup), which is all that needs Steam.

signal bots_pressed
# A custom game's lobby.
signal start_pressed
signal games_pressed
# The saved tournament's or season's next game, and the setup for a new one.
signal tournament_continue_pressed
signal tournament_new_pressed
signal season_continue_pressed
signal season_new_pressed

const _WIDTH: float = 1400.0
const _SHUT_ALPHA: float = 0.55
const _EMBLEM_PX: float = 128.0
const _EMBLEM_IN_PX: float = 26.0
const _LEAGUE_GAP_PX: int = 6

var _bots_btn: PlayTile = null
var _start_btn: PlayTile = null
var _games_plate: MenuPlate = null
var _tournament_run: PlayRunTile = null
var _season_run: PlayRunTile = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_title.text = tr(&"MENU_PLAY")
	_body.custom_minimum_size.x = _WIDTH

	var games: HBoxContainer = _add_tiles()
	_bots_btn = PlayTile.new(tr(&"PLAY_BOTS"))
	_bots_btn.set_line(tr(&"PLAY_BOTS_NOTE"))
	_bots_btn.set_ground(CenterIceArt.new(), MenuStyle.ON_TEAL)
	_bots_btn.pressed.connect(bots_pressed.emit)
	games.add_child(_bots_btn)
	_start_btn = PlayTile.new(tr(&"PLAY_CUSTOM"))
	_start_btn.set_line(tr(&"PLAY_CUSTOM_NOTE"))
	var plain := ColorRect.new()
	plain.color = MenuStyle.SURFACE_ELEV
	plain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_btn.set_ground(plain, MenuStyle.TEXT_TITLE)
	_start_btn.pressed.connect(func() -> void:
		close()
		start_pressed.emit())
	games.add_child(_start_btn)
	var tiles: HBoxContainer = _add_tiles()
	_season_run = _add_run(tiles, tr(&"SEASON_TITLE"), tr(&"SEASON_NEW"),
			season_continue_pressed, season_new_pressed)
	_tournament_run = _add_run(tiles, tr(&"TOURNAMENT_TITLE"), tr(&"TOURNAMENT_NEW"),
			tournament_continue_pressed, tournament_new_pressed)

	_games_plate = MenuPlate.new("", tr(&"PLAY_OPEN_GAMES"), tr(&"PLAY_OPEN_GAMES_NOTE"))
	_games_plate.pressed.connect(games_pressed.emit)
	var games_list := MenuPlateList.new()
	games_list.add_plate(_games_plate)
	_body.add_child(games_list)


func _add_tiles() -> HBoxContainer:
	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override(&"separation", 14)
	_body.add_child(tiles)
	return tiles


func _add_run(tiles: HBoxContainer, title: String, new_text: String, continues: Signal,
		starts: Signal) -> PlayRunTile:
	var run := PlayRunTile.new(title, new_text)
	run.continue_pressed.connect(func() -> void:
		close()
		continues.emit())
	run.new_pressed.connect(func() -> void:
		close()
		starts.emit())
	tiles.add_child(run)
	return run


func _ready() -> void:
	SteamManager.lobby_list_received.connect(_on_lobby_list)


func open(background: Control) -> void:
	_refresh_runs()
	_show_over(background, _bots_btn)
	_refresh_games()


func _refresh_games() -> void:
	_games_plate.set_note("")
	if not SteamManager.is_available:
		_offer_games(false, tr(&"PLAY_STEAM_OFF_NOTE"))
	elif GameManager.party.has_others():
		# Joining another game would leave the party behind.
		_offer_games(false, tr(&"PLAY_PARTY_NOTE"))
	else:
		_offer_games(true, tr(&"PLAY_OPEN_GAMES_NOTE"))
		SteamManager.request_lobby_list()


func _offer_games(offered: bool, line: String) -> void:
	_games_plate.set_line(line)
	_games_plate.disabled = not offered
	_games_plate.focus_mode = Control.FOCUS_ALL if offered else Control.FOCUS_NONE
	_games_plate.mouse_filter = Control.MOUSE_FILTER_STOP if offered \
			else Control.MOUSE_FILTER_IGNORE
	_games_plate.modulate.a = 1.0 if offered else _SHUT_ALPHA


func _on_lobby_list(games: Array[OpenGame], _other_versions: int) -> void:
	if visible and not _games_plate.disabled:
		_games_plate.set_note(tr(&"PLAY_GAMES_NONE") if games.is_empty()
				else tr(&"PLAY_GAMES_COUNT") % games.size())


# Each tile continues what is under way and sets up a new one otherwise; its line
# says where the save stands.
func _refresh_runs() -> void:
	var cup: TournamentState = GameManager.tournament.saved()
	if cup != null and TournamentRules.status(cup) == TournamentRules.Status.IN_PROGRESS:
		_tournament_run.show_under_way(TournamentCopy.status_line(cup), cup.player_club)
	else:
		# Gold when the last one was won.
		var emblem := CupEmblem.new(_EMBLEM_PX)
		emblem.set_won(cup != null
				and TournamentRules.status(cup) == TournamentRules.Status.CHAMPION)
		_tournament_run.show_idle(tr(&"PLAY_TOURNAMENT_NOTE") if cup == null
				else TournamentCopy.status_line(cup), emblem, _EMBLEM_PX, _EMBLEM_IN_PX)
	var season: SeasonState = GameManager.tournament.saved_season()
	if season != null and not SeasonRules.is_over(season):
		_season_run.show_under_way(SeasonCopy.status_line(season), season.cup.player_club)
	else:
		_season_run.show_idle(tr(&"PLAY_SEASON_NOTE") if season == null
				else SeasonCopy.status_line(season), _league_emblem(), _EMBLEM_PX, _EMBLEM_IN_PX)


# A few of the clubs, two by two.
static func _league_emblem() -> Control:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid.add_theme_constant_override(&"h_separation", _LEAGUE_GAP_PX)
	grid.add_theme_constant_override(&"v_separation", _LEAGUE_GAP_PX)
	for club: int in TeamColorRegistry.get_all_slots().slice(0, 4):
		grid.add_child(ClubCrest.new((_EMBLEM_PX - _LEAGUE_GAP_PX) * 0.5, club))
	return grid


static func small_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override(&"font_size", 15)
	MenuStyle.apply_focus_ring(btn)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	return btn
