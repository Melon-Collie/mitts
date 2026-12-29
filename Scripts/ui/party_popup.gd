class_name PartyPopup
extends MenuModal

# The party: inviting friends into this free play, who is here, and leaving. The
# leader presses a player to remove him.

signal invite_pressed
signal leave_pressed
signal kick_picked(peer_id: int, player_name: String)

const _WIDTH: float = 640.0
const _OFF_ALPHA: float = 0.4

var _plates: MenuPlateList = null
# While the Steam lobby is being made, or why it was not.
var _status: String = ""


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_plates = MenuPlateList.new()
	_plates.custom_minimum_size.x = _WIDTH
	_body.add_child(_plates)


func open(background: Control) -> void:
	_title.text = tr(&"MENU_PARTY")
	_status = ""
	_rebuild()
	_show_over(background, _first_usable())


func say(status: String) -> void:
	_status = status
	refresh()


# The party changed under the open popup. The pad keeps to the list.
func refresh() -> void:
	if not visible:
		return
	var had_focus: bool = _plates.is_ancestor_of(ControllerNav.focus_owner(self)) \
			if ControllerNav.focus_owner(self) != null else false
	_rebuild()
	_note.visible = not _note.text.is_empty()
	if had_focus:
		ControllerNav.grab_focus(_first_usable())


func _rebuild() -> void:
	_plates.clear()
	_note.text = _note_text()
	var party: PartySession = GameManager.party
	var invite := MenuPlate.new("+", tr(&"PARTY_INVITE"), tr(&"PARTY_INVITE_LINE"))
	invite.disabled = not SteamManager.is_available
	invite.modulate.a = _OFF_ALPHA if invite.disabled else 1.0
	invite.pressed.connect(invite_pressed.emit)
	_plates.add_plate(invite)
	if not party.is_open():
		return
	for member: Dictionary in party.members():
		_plates.add_plate(_member_plate(member))
	var leave := MenuPlate.new("", tr(&"PARTY_LEAVE"), tr(&"PARTY_LEAVE_LEADER_LINE")
			if party.is_leader() and party.has_others() else tr(&"PARTY_LEAVE_LINE"))
	leave.pressed.connect(leave_pressed.emit)
	_plates.add_plate(leave)


func _note_text() -> String:
	if not SteamManager.is_available:
		return tr(&"PARTY_NEEDS_STEAM")
	if not _status.is_empty():
		return _status
	return "" if GameManager.party.has_others() else tr(&"PARTY_NOTE")


func _member_plate(member: Dictionary) -> MenuPlate:
	var peer_id: int = member["peer_id"]
	var player_name: String = member["player_name"]
	var is_local: bool = peer_id == NetworkManager.local_peer_id()
	var note: String = tr(&"PARTY_LEADER") if peer_id == 1 else ""
	var line: String = tr(&"PARTY_YOU") if is_local else ""
	var removable: bool = GameManager.party.is_leader() and not is_local
	if removable:
		line = tr(&"PARTY_REMOVE_LINE")
	var plate := MenuPlate.new("%d" % member["jersey_number"], player_name, line, note)
	plate.disabled = not removable
	if removable:
		plate.pressed.connect(func() -> void: kick_picked.emit(peer_id, player_name))
	return plate


func _first_usable() -> Button:
	for plate: Node in _plates.get_children():
		if not (plate as Button).disabled:
			return plate as Button
	return _close_btn
