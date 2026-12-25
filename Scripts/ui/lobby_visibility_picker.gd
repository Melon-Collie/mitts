class_name LobbyVisibilityPicker
extends VBoxContainer

# Host only: who can get into this lobby at all. Offline is a bots-only session
# with no Steam lobby and no peer; Friends and Public attach the Steam transport
# (async) and differ only in Steam lobby type. Offline is locked out while human
# peers are connected: the host removes them from the roster first, deliberately,
# never as a side effect of this.

signal changed
signal came_online

enum Access { OFFLINE, FRIENDS, PUBLIC }

const _NAME_KEYS: Array[StringName] = [
	&"LOBBY_OFFLINE", &"LOBBY_FRIENDS", &"LOBBY_PUBLIC",
]

var _access: Access = Access.OFFLINE
# What was asked for while the Steam lobby is being made.
var _wanted: Access = Access.OFFLINE
var _picker: OptionButton = null
var _hint: Label = null


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override(&"separation", 2)
	_picker = OptionButton.new()
	_picker.custom_minimum_size = Vector2(150, 32)
	_picker.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_picker.add_theme_font_size_override(&"font_size", 14)
	_picker.add_theme_stylebox_override(&"focus", MenuStyle.focus_ring_box())
	SoundManager.wire_button(_picker)
	_picker.item_selected.connect(_on_selected)
	add_child(_picker)
	_hint = Label.new()
	_hint.add_theme_font_size_override(&"font_size", 11)
	_hint.add_theme_color_override(&"font_color", MenuStyle.TEXT_DIM)
	add_child(_hint)


func _ready() -> void:
	for access: int in _NAME_KEYS.size():
		_picker.add_item(tr(_NAME_KEYS[access]), access)
	# A lobby reopened after a match has whatever the session already has.
	if not NetworkManager.is_offline_mode:
		_access = Access.PUBLIC if SteamManager.is_lobby_public else Access.FRIENDS
	_picker.select(_access)
	refresh()


# Which choices are open now, and what the current one means. Joins and leaves
# change both.
func refresh() -> void:
	var steam_ok: bool = SteamManager.is_available
	var humans_connected: bool = not NetworkManager.connected_peer_ids().is_empty()
	_picker.set_item_disabled(Access.FRIENDS, not steam_ok)
	_picker.set_item_disabled(Access.PUBLIC, not steam_ok)
	_picker.set_item_disabled(Access.OFFLINE, humans_connected)
	if not steam_ok:
		_hint.text = tr(&"LOBBY_HINT_NO_STEAM")
	elif humans_connected:
		_hint.text = tr(&"LOBBY_HINT_CONNECTED")
	elif _access == Access.OFFLINE:
		_hint.text = tr(&"LOBBY_HINT_OFFLINE")
	elif _access == Access.FRIENDS:
		_hint.text = tr(&"LOBBY_HINT_FRIENDS")
	else:
		_hint.text = tr(&"LOBBY_HINT_PUBLIC")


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
		_hint.text = tr(&"LOBBY_HINT_CREATING")
		NetworkManager.host_lobby_ready.connect(_on_attached, CONNECT_ONE_SHOT)
		NetworkManager.host_lobby_failed.connect(_on_attach_failed, CONNECT_ONE_SHOT)
		NetworkManager.attach_online(index == Access.PUBLIC)
		return
	SteamManager.set_lobby_visibility(index == Access.PUBLIC)
	_access = index as Access
	refresh()


func _on_attached() -> void:
	if NetworkManager.host_lobby_failed.is_connected(_on_attach_failed):
		NetworkManager.host_lobby_failed.disconnect(_on_attach_failed)
	_access = _wanted
	_picker.disabled = false
	refresh()
	came_online.emit()
	changed.emit()


func _on_attach_failed(reason: String) -> void:
	if NetworkManager.host_lobby_ready.is_connected(_on_attached):
		NetworkManager.host_lobby_ready.disconnect(_on_attached)
	_access = Access.OFFLINE
	_picker.disabled = false
	_picker.select(Access.OFFLINE)
	refresh()
	_hint.text = reason
