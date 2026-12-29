class_name PlayPopup
extends MenuModal

# The single entry point for playing a match: a standard game against bots, a
# custom game's lobby (offline until the host flips its visibility selector to
# Friends / Public), a season or a tournament, and the browser below to join
# someone else's open game. With Steam down only the browser is unavailable.

signal bots_pressed
# A custom game's lobby.
signal start_pressed
# Emitted with the Steam lobby id of the game the player chose to join.
signal join_pressed(lobby_id: int)
# The saved tournament's or season's next game, and the setup for a new one.
signal tournament_continue_pressed
signal tournament_new_pressed
signal season_continue_pressed
signal season_new_pressed

const _WIDTH: float = 1400.0
const _LIST_HEIGHT: float = 252.0
# With no Steam there is only a line saying so.
const _NO_LIST_HEIGHT: float = 56.0
const _EMBLEM_PX: float = 128.0
const _EMBLEM_IN_PX: float = 26.0
const _LEAGUE_GAP_PX: int = 6

var _bots_btn: PlayTile = null
var _start_btn: PlayTile = null
var _list_area: Control = null
var _list_box: MenuPlateList = null
var _status_label: Label = null
var _refresh_btn: Button = null
var _steam_label: Label = null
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

	_build_browser()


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
	_list_box.clear()
	# Joining another game would leave the party behind.
	var with_party: bool = GameManager.party.has_others()
	_show_browser(SteamManager.is_available and not with_party)
	if with_party:
		_steam_label.text = ""
		_set_status(tr(&"PLAY_PARTY_NOTE"))
	elif SteamManager.is_available:
		_steam_label.text = tr(&"PLAY_STEAM_AS") % SteamManager.persona_name
		_refresh_lobbies()
	else:
		_steam_label.text = tr(&"PLAY_STEAM_OFF")
		_set_status(tr(&"PLAY_STEAM_OFF_NOTE"))
	_show_over(background, _bots_btn)


# The open games on Steam, under a line naming who is signed in.
func _build_browser() -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override(&"separation", 14)
	_body.add_child(header)
	var heading := Label.new()
	heading.text = tr(&"PLAY_OPEN_GAMES")
	MenuStyle.apply_heading(heading, 26)
	header.add_child(heading)
	_steam_label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_steam_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_steam_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_steam_label)
	_refresh_btn = small_button(tr(&"PLAY_REFRESH"))
	_refresh_btn.pressed.connect(_refresh_lobbies)
	header.add_child(_refresh_btn)

	# The status sits where the games would, so the panel keeps its size.
	_list_area = Control.new()
	_body.add_child(_list_area)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_list_area.add_child(scroll)
	_list_box = MenuPlateList.new()
	scroll.add_child(_list_box)
	_status_label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_status_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_list_area.add_child(_status_label)


func _show_browser(on_steam: bool) -> void:
	_refresh_btn.visible = on_steam
	_list_area.custom_minimum_size.y = _LIST_HEIGHT if on_steam else _NO_LIST_HEIGHT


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


func _refresh_lobbies() -> void:
	_list_box.clear()
	_set_status(tr(&"PLAY_SEARCHING"))
	SteamManager.request_lobby_list()


func _on_lobby_list(lobbies: Array) -> void:
	if not visible:
		return
	_list_box.clear()
	_set_status(tr(&"PLAY_NO_GAMES") if lobbies.is_empty() else "")
	for lobby: Dictionary in lobbies:
		_list_box.add_plate(_lobby_plate(lobby))


# Pressing the plate joins that game.
func _lobby_plate(lobby: Dictionary) -> MenuPlate:
	var lobby_name: String = lobby.get("name", "")
	if lobby_name.is_empty():
		lobby_name = tr(&"PLAY_UNNAMED_GAME")
	var note: String = "%d / %d" % [int(lobby.get("members", 0)), int(lobby.get("max", 0))]
	var round_tag: String = lobby.get("tournament_round", "")
	if round_tag.is_valid_int():
		note = "%s   %s" % [tr(&"TOURNAMENT_LOBBY_TITLE")
				% TournamentCopy.round_name(round_tag.to_int()), note]
	var season_note: String = SeasonCopy.browser_note(lobby.get("season", ""))
	if not season_note.is_empty():
		note = "%s   %s" % [season_note, note]
	var plate := MenuPlate.new("", lobby_name, "", note)
	var lobby_id: int = int(lobby.get("lobby_id", 0))
	plate.pressed.connect(func() -> void:
		close()
		join_pressed.emit(lobby_id))
	return plate


func _set_status(text: String) -> void:
	_status_label.text = text


static func small_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override(&"font_size", 15)
	MenuStyle.apply_focus_ring(btn)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	return btn
