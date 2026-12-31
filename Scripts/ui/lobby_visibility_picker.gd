class_name LobbyVisibilityPicker
extends HBoxContainer

# Host only: who can get into this lobby at all. Offline is a bots-only session
# with no Steam lobby and no peer; Friends and Public attach the Steam transport
# (async) and differ only in Steam lobby type. Offline is locked out while human
# peers are connected: the host removes them from the roster first, deliberately,
# never as a side effect of this. A season's or a tournament's lobby cannot be
# made Public: strangers would fill the player's own club. The line beside the
# picker is empty unless there is something to report: no Steam, a lobby being
# made, or why one was not.

signal changed

enum Access { OFFLINE, FRIENDS, PUBLIC }

const _NAME_KEYS: Array[StringName] = [
	&"LOBBY_OFFLINE", &"LOBBY_FRIENDS", &"LOBBY_PUBLIC",
]

var _access: Access = Access.OFFLINE
# What was asked for while the Steam lobby is being made.
var _wanted: Access = Access.OFFLINE
var _offers_public: bool = false
var _picker: OptionButton = null
var _hint: Label = null


func _init(offers_public: bool) -> void:
	_offers_public = offers_public
	add_theme_constant_override(&"separation", 14)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_picker = OptionButton.new()
	_picker.custom_minimum_size = Vector2(150, 44)
	_picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_picker.add_theme_font_size_override(&"font_size", 14)
	_picker.add_theme_stylebox_override(&"focus", MenuStyle.focus_ring_box())
	SoundManager.wire_button(_picker)
	_picker.item_selected.connect(_on_selected)
	add_child(_picker)
	_hint = Label.new()
	_hint.add_theme_font_size_override(&"font_size", 12)
	_hint.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_hint)


func _ready() -> void:
	for access: int in Access.PUBLIC + (1 if _offers_public else 0):
		_picker.add_item(tr(_NAME_KEYS[access]), access)
	refresh()


# What the session has, and which choices are open now. Joins and leaves change it,
# and so does a party that is back from a server.
func refresh() -> void:
	# While a lobby is being made the picker shows what was asked for.
	if not _picker.disabled:
		_access = Access.OFFLINE if NetworkManager.is_offline_mode \
				else Access.PUBLIC if SteamManager.is_lobby_public else Access.FRIENDS
		_picker.select(_access)
	var steam_ok: bool = SteamManager.is_available
	var humans_connected: bool = not NetworkManager.connected_peer_ids().is_empty()
	_picker.set_item_disabled(Access.FRIENDS, not steam_ok)
	if _offers_public:
		_picker.set_item_disabled(Access.PUBLIC, not steam_ok)
	_picker.set_item_disabled(Access.OFFLINE, humans_connected)
	_picker.set_item_tooltip(Access.OFFLINE,
			tr(&"LOBBY_HINT_CONNECTED") if humans_connected else "")
	_say("" if steam_ok else tr(&"LOBBY_HINT_NO_STEAM"))


func _say(line: String) -> void:
	_hint.text = line
	_hint.tooltip_text = line


func _on_selected(index: int) -> void:
	if index == _access:
		return
	if index == Access.OFFLINE:
		# Its item is disabled while human peers are connected; a join may have
		# landed between the click and here.
		if not NetworkManager.connected_peer_ids().is_empty():
			_picker.select(_access)
			refresh()
			return
		NetworkManager.detach_online()
		_access = Access.OFFLINE
		refresh()
		changed.emit()
		return
	if _access == Access.OFFLINE:
		# Locked until the result lands, so a second pick can't race the create.
		_wanted = index as Access
		_picker.disabled = true
		_say(tr(&"LOBBY_HINT_CREATING"))
		NetworkManager.host_lobby_ready.connect(_on_attached, CONNECT_ONE_SHOT)
		NetworkManager.host_lobby_failed.connect(_on_attach_failed, CONNECT_ONE_SHOT)
		NetworkManager.attach_online(index == Access.PUBLIC)
		return
	SteamManager.set_lobby_visibility(index == Access.PUBLIC)
	_access = index as Access
	refresh()
	changed.emit()


func _on_attached() -> void:
	if NetworkManager.host_lobby_failed.is_connected(_on_attach_failed):
		NetworkManager.host_lobby_failed.disconnect(_on_attach_failed)
	_access = _wanted
	_picker.disabled = false
	refresh()
	changed.emit()


func _on_attach_failed(reason: String) -> void:
	if NetworkManager.host_lobby_ready.is_connected(_on_attached):
		NetworkManager.host_lobby_ready.disconnect(_on_attached)
	_access = Access.OFFLINE
	_picker.disabled = false
	_picker.select(Access.OFFLINE)
	refresh()
	_say(reason)
