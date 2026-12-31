class_name LobbyHostPicker
extends OptionButton

# Host only: whose machine plays this lobby's match, remembered between lobbies. A
# lobby nobody else can be in is the host's own, and so is every one from a build
# that has no server.

enum Where { SERVER, MINE }


func _init() -> void:
	custom_minimum_size = Vector2(190, 44)
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_theme_font_size_override(&"font_size", 14)
	add_theme_stylebox_override(&"focus", MenuStyle.focus_ring_box())
	SoundManager.wire_button(self)
	add_item(tr(&"LOBBY_ON_SERVER"), Where.SERVER)
	add_item(tr(&"LOBBY_ON_MINE"), Where.MINE)
	tooltip_text = tr(&"LOBBY_HOST_NOTE")
	item_selected.connect(_on_selected)
	refresh()


func wants_server() -> bool:
	return not disabled and selected == Where.SERVER


func refresh() -> void:
	disabled = NetworkManager.is_offline_mode or MatchServers.version().is_empty()
	select(Where.MINE if disabled or not PlayerPrefs.custom_on_server else Where.SERVER)


func _on_selected(index: int) -> void:
	PlayerPrefs.custom_on_server = index == Where.SERVER
	PlayerPrefs.save()
