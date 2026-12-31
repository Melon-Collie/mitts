class_name OpenGamesPopup
extends MenuModal

# The public games anyone can join, over the Play popup. Pressing one joins it, with
# the party if there is one.

signal join_pressed(game: OpenGame)

const _WIDTH: float = 1400.0
const _LIST_HEIGHT: float = 602.0

var _list_box: MenuPlateList = null
var _status_label: Label = null
var _others_label: Label = null
var _refresh_btn: Button = null


func _init() -> void:
	super()
	layer = 22
	_close_on_outside_click()
	_title.text = tr(&"PLAY_OPEN_GAMES")
	_body.custom_minimum_size.x = _WIDTH

	# The status sits where the games would, so the panel keeps its size.
	var area := Control.new()
	area.custom_minimum_size.y = _LIST_HEIGHT
	_body.add_child(area)
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	area.add_child(scroll)
	_list_box = MenuPlateList.new()
	scroll.add_child(_list_box)
	_status_label = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_status_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	area.add_child(_status_label)

	var foot := HBoxContainer.new()
	_body.add_child(foot)
	_others_label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_others_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	foot.add_child(_others_label)
	_refresh_btn = PlayPopup.small_button(tr(&"PLAY_REFRESH"))
	_refresh_btn.pressed.connect(_refresh)
	foot.add_child(_refresh_btn)


func _ready() -> void:
	SteamManager.lobby_list_received.connect(_on_lobby_list)


func open(background: Control) -> void:
	_note.text = tr(&"PLAY_STEAM_AS") % SteamManager.persona_name
	_show_over(background, _refresh_btn)
	_refresh()


func _refresh() -> void:
	_list_box.clear()
	_others_label.text = ""
	_status_label.text = tr(&"PLAY_SEARCHING")
	SteamManager.request_lobby_list()


func _on_lobby_list(games: Array[OpenGame], other_versions: int) -> void:
	if not visible:
		return
	_list_box.clear()
	_status_label.text = tr(&"PLAY_NO_GAMES") if games.is_empty() else ""
	_others_label.text = "" if other_versions == 0 \
			else tr(&"OPEN_GAMES_OTHER_VERSIONS") % other_versions
	var players: int = NetworkManager.connected_peer_ids().size() + 1
	var fits: Callable = func(game: OpenGame) -> bool: return game.fits(players)
	var is_too_full: Callable = func(game: OpenGame) -> bool: return not game.fits(players)
	for game: OpenGame in games.filter(fits) + games.filter(is_too_full):
		var plate := OpenGamePlate.new(game, players)
		plate.pressed.connect(func() -> void:
			close()
			join_pressed.emit(game))
		_list_box.add_plate(plate)
