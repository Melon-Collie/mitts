class_name LobbyHostPicker
extends OptionButton

# Host only: whose machine plays this lobby's match, remembered between lobbies. A
# lobby nobody else can be in is the host's own, and so is every one from a build
# that has no server. A tournament or a season remembers it apart for playing alone,
# which starts out as the host's machine.

enum Where { SERVER, MINE }

var _custom: bool = true


func _init(custom: bool) -> void:
	_custom = custom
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
	select(Where.SERVER if not disabled and _prefers_server() else Where.MINE)


func _prefers_server() -> bool:
	if _custom:
		return PlayerPrefs.custom_on_server
	return PlayerPrefs.cup_on_server_alone if _is_alone() else PlayerPrefs.cup_on_server


func _on_selected(index: int) -> void:
	var on_server: bool = index == Where.SERVER
	if _custom:
		PlayerPrefs.custom_on_server = on_server
	elif _is_alone():
		PlayerPrefs.cup_on_server_alone = on_server
	else:
		PlayerPrefs.cup_on_server = on_server
	PlayerPrefs.save()


static func _is_alone() -> bool:
	return NetworkManager.connected_peer_ids().is_empty()
