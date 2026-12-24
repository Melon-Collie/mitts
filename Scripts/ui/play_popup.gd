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

const _WIDTH: float = 660.0
const _TILE_HEIGHT: float = 128.0
const _LIST_HEIGHT: float = 200.0

var _start_btn: Button = null
var _list_box: VBoxContainer = null
var _status_label: Label = null
var _refresh_btn: Button = null
var _steam_label: Label = null
var _tournament_note: Label = null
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
	_start_btn = _tile(tiles, tr(&"LOBBY_START"), tr(&"PLAY_START_NOTE"), true)
	_start_btn.pressed.connect(func() -> void:
		close()
		start_pressed.emit())
	var tournament: Button = _tile(tiles, tr(&"TOURNAMENT_TITLE"), "", false)
	tournament.pressed.connect(_on_tournament_pressed)
	_tournament_note = tournament.get_child(0).get_child(1) as Label

	_tournament_new_btn = _small_button(tr(&"TOURNAMENT_NEW"))
	_tournament_new_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_tournament_new_btn.pressed.connect(func() -> void:
		close()
		tournament_new_pressed.emit())
	_body.add_child(_tournament_new_btn)

	_build_browser()


func _ready() -> void:
	SteamManager.lobby_list_received.connect(_on_lobby_list)


func open(background: Control) -> void:
	_refresh_tournament()
	_clear_list()
	_refresh_btn.disabled = not SteamManager.is_available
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
	MenuStyle.apply_heading(heading, 22)
	header.add_child(heading)
	_steam_label = LobbyRosterRow.label(14, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_steam_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_steam_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	header.add_child(_steam_label)
	_refresh_btn = _small_button(tr(&"PLAY_REFRESH"))
	_refresh_btn.pressed.connect(_refresh_lobbies)
	header.add_child(_refresh_btn)

	# The status sits where the games would, so the panel keeps its size.
	var area := Control.new()
	area.custom_minimum_size.y = _LIST_HEIGHT
	_body.add_child(area)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	area.add_child(scroll)
	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override(&"separation", 8)
	scroll.add_child(_list_box)
	_status_label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_status_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	area.add_child(_status_label)


# Continues the saved tournament when one is in progress and sets up a new one
# otherwise; the note says where the save stands.
func _refresh_tournament() -> void:
	var saved: TournamentState = GameManager.tournament.saved()
	_tournament_in_progress = saved != null \
			and TournamentRules.status(saved) == TournamentRules.Status.IN_PROGRESS
	_tournament_new_btn.visible = _tournament_in_progress
	_tournament_note.text = tr(&"PLAY_TOURNAMENT_NOTE") if saved == null \
			else TournamentCopy.status_line(saved)
	if _tournament_in_progress:
		_tournament_note.text = tr(&"TOURNAMENT_CONTINUE") % _tournament_note.text


func _on_tournament_pressed() -> void:
	close()
	if _tournament_in_progress:
		tournament_continue_pressed.emit()
	else:
		tournament_new_pressed.emit()


func _refresh_lobbies() -> void:
	_clear_list()
	_set_status(tr(&"PLAY_SEARCHING"))
	SteamManager.request_lobby_list()


func _on_lobby_list(lobbies: Array) -> void:
	if not visible:
		return
	_clear_list()
	_set_status(tr(&"PLAY_NO_GAMES") if lobbies.is_empty() else "")
	for lobby: Dictionary in lobbies:
		_list_box.add_child(_lobby_plate(lobby))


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
	var plate := MenuPlate.new("", lobby_name, note)
	var lobby_id: int = int(lobby.get("lobby_id", 0))
	plate.pressed.connect(func() -> void:
		close()
		join_pressed.emit(lobby_id))
	return plate


func _clear_list() -> void:
	for child: Node in _list_box.get_children():
		_list_box.remove_child(child)
		child.queue_free()


func _set_status(text: String) -> void:
	_status_label.text = text


# One of the two big choices: a title over a line about it.
static func _tile(parent: HBoxContainer, title: String, note: String, primary: bool) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size.y = _TILE_HEIGHT
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if primary:
		btn.theme_type_variation = &"ButtonPrimary"
	MenuStyle.apply_focus_ring(btn)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	parent.add_child(btn)
	var lines: VBoxContainer = LobbyRosterRow.column()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.offset_left = 22.0
	lines.offset_right = -22.0
	btn.add_child(lines)
	var heading: Label = LobbyRosterRow.label(34,
			MenuStyle.ON_TEAL if primary else MenuStyle.TEXT_TITLE, MenuStyle.display_font_spaced())
	heading.uppercase = true
	heading.text = title
	lines.add_child(heading)
	var line: Label = LobbyRosterRow.label(15,
			Color(MenuStyle.ON_TEAL, 0.8) if primary else MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	line.text = note
	line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lines.add_child(line)
	return btn


static func _small_button(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override(&"font_size", 15)
	MenuStyle.apply_focus_ring(btn)
	MenuStyle.wire_hover_scale(btn)
	SoundManager.wire_button(btn)
	return btn
