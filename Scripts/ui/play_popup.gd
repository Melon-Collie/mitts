class_name PlayPopup
extends MenuModal

# The single entry point for playing a match: Start Game opens the unified
# lobby (offline until the host flips its visibility selector to Friends /
# Public), and the browser below joins someone else's open game. Start Game
# never needs Steam — with Steam down, only browsing/joining is unavailable.

# Start Game pressed — the menu tears down the current session and enters the
# lobby scene as an offline host.
signal start_pressed
# Emitted with the Steam lobby id of the game the player chose to join.
signal join_pressed(lobby_id: int)
# The saved tournament's next game, and the setup for a new one.
signal tournament_continue_pressed
signal tournament_new_pressed

const _WIDTH: float = 1000.0
const _LIST_HEIGHT: float = 252.0
# With no Steam there is only a line saying so.
const _NO_LIST_HEIGHT: float = 56.0
const _CUP_PX: float = 128.0
const _CUP_IN_PX: float = 26.0

var _start_btn: PlayTile = null
var _list_area: Control = null
var _list_box: MenuPlateList = null
var _status_label: Label = null
var _refresh_btn: Button = null
var _steam_label: Label = null
var _tournament_tile: PlayTile = null
var _tournament_new_btn: Button = null
var _tournament_in_progress: bool = false


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_title.text = tr(&"MENU_PLAY")
	_body.custom_minimum_size.x = _WIDTH

	var tiles := HBoxContainer.new()
	tiles.add_theme_constant_override(&"separation", 14)
	_body.add_child(tiles)
	_start_btn = PlayTile.new(tr(&"LOBBY_START"))
	_start_btn.set_line(tr(&"PLAY_START_NOTE"))
	_start_btn.set_ground(CenterIceArt.new(), MenuStyle.ON_TEAL)
	_start_btn.pressed.connect(func() -> void:
		close()
		start_pressed.emit())
	tiles.add_child(_start_btn)
	var tournament := VBoxContainer.new()
	tournament.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tournament.add_theme_constant_override(&"separation", 8)
	tiles.add_child(tournament)
	_tournament_tile = PlayTile.new(tr(&"TOURNAMENT_TITLE"))
	_tournament_tile.pressed.connect(_on_tournament_pressed)
	tournament.add_child(_tournament_tile)
	_tournament_new_btn = _small_button(tr(&"TOURNAMENT_NEW"))
	_tournament_new_btn.pressed.connect(func() -> void:
		close()
		tournament_new_pressed.emit())
	tournament.add_child(_tournament_new_btn)

	_build_browser()


func _ready() -> void:
	SteamManager.lobby_list_received.connect(_on_lobby_list)


func open(background: Control) -> void:
	_refresh_tournament()
	_list_box.clear()
	_show_browser(SteamManager.is_available)
	if SteamManager.is_available:
		_steam_label.text = tr(&"PLAY_STEAM_AS") % SteamManager.persona_name
		_refresh_lobbies()
	else:
		_steam_label.text = tr(&"PLAY_STEAM_OFF")
		_set_status(tr(&"PLAY_STEAM_OFF_NOTE"))
	_show_over(background, _start_btn)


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
	_refresh_btn = _small_button(tr(&"PLAY_REFRESH"))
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


# Continues the saved tournament when one is in progress and sets up a new one
# otherwise; the note says where the save stands.
func _refresh_tournament() -> void:
	var saved: TournamentState = GameManager.tournament.saved()
	_tournament_in_progress = saved != null \
			and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS
	_tournament_new_btn.visible = _tournament_in_progress
	var line: String = tr(&"PLAY_TOURNAMENT_NOTE") if saved == null \
			else TournamentCopy.status_line(saved)
	_tournament_tile.set_line(tr(&"TOURNAMENT_CONTINUE") % line if _tournament_in_progress else line)
	_dress_tournament(saved)


# In the colors of the club still playing for the cup, or behind the cup itself:
# gold when the last one was won.
func _dress_tournament(saved: TournamentState) -> void:
	if _tournament_in_progress:
		var band := SleeveBanner.new(SleeveStripes.new(_BAND_SLEEVE_PX), _BAND_STRIPE_PX)
		band.set_club(saved.player_club)
		_tournament_tile.set_ground(band, band.ink())
		return
	var ground := ColorRect.new()
	ground.color = MenuStyle.SURFACE_ELEV
	ground.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var cup := CupEmblem.new(_CUP_PX)
	cup.set_won(saved != null
			and TournamentRules.status(saved) == TournamentRules.Status.CHAMPION)
	cup.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	cup.offset_left = -_CUP_IN_PX - _CUP_PX
	cup.offset_right = -_CUP_IN_PX
	cup.offset_top = -_CUP_PX * 0.5
	cup.offset_bottom = _CUP_PX * 0.5
	ground.add_child(cup)
	_tournament_tile.set_ground(ground, MenuStyle.TEXT_TITLE)


func _on_tournament_pressed() -> void:
	close()
	if _tournament_in_progress:
		tournament_continue_pressed.emit()
	else:
		tournament_new_pressed.emit()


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
	var plate := MenuPlate.new("", lobby_name, "", note)
	var lobby_id: int = int(lobby.get("lobby_id", 0))
	plate.pressed.connect(func() -> void:
		close()
		join_pressed.emit(lobby_id))
	return plate


func _set_status(text: String) -> void:
	_status_label.text = text


static func _small_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override(&"font_size", 15)
	MenuStyle.apply_focus_ring(btn)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	return btn
