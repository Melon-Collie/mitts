class_name PositionPopup
extends MenuModal

# Moving to another seat mid-match: both teams' rosters as the lobby shows them,
# an open seat taken by pressing it. The host can remove a player here too.

signal seat_picked(team_id: int, slot: int)
signal kick_requested(peer_id: int, player_name: String)

const _GAP_PX: int = 24

var _rosters: Array[LobbyRosterColumn] = []


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", _GAP_PX)
	_body.add_child(row)
	for team_id: int in 2:
		var roster := LobbyRosterColumn.new(team_id)
		roster.seat_pressed.connect(_on_seat_pressed.bind(team_id))
		roster.seat_acted.connect(_on_seat_acted.bind(team_id))
		_rosters.append(roster)
		row.add_child(roster)


func open(background: Control) -> void:
	_title.text = tr(&"PAUSE_MENU_POSITION")
	refresh()
	var first: Control = _rosters[0].open_seat()
	_show_over(background, first if first != null else _rosters[1].open_seat())


func refresh() -> void:
	var size: int = GameManager.get_team_size()
	var any_open: bool = false
	for team_id: int in 2:
		var club: int = maxi(HudChrome.team_club(team_id), 0)
		_rosters[team_id].show_club(club, TournamentCopy.club_name(club), "")
		var seats: Dictionary[int, LobbySeat] = {}
		for slot: int in size:
			seats[slot] = _seat_at(team_id, slot)
		_rosters[team_id].show_seats(seats, size)
		any_open = any_open or _rosters[team_id].open_seat() != null
	_note.text = _note_text(any_open)
	_note.visible = not _note.text.is_empty()


# The host refuses a seat change through a pause.
func _note_text(any_open: bool) -> String:
	if GameManager.is_match_paused():
		return tr(&"POSITION_PAUSED")
	return "" if any_open else tr(&"POSITION_FULL")


func _seat_at(team_id: int, slot: int) -> LobbySeat:
	var seat := LobbySeat.new()
	for entry: Dictionary in GameManager.get_slot_roster():
		if entry["team_id"] != team_id or entry["slot"] != slot:
			continue
		seat.peer_id = entry["peer_id"]
		seat.player_name = entry["player_name"]
		if seat.player_name.is_empty():
			seat.player_name = tr(&"SLOT_PLAYER")
		seat.number = entry["jersey_number"]
		seat.hand = 0 if entry["is_left_handed"] else 1
		seat.title_id = entry.get("title", "")
		seat.is_local = seat.peer_id == NetworkManager.local_peer_id()
		var record: PlayerRecord = GameManager.get_players().get(seat.peer_id) as PlayerRecord
		seat.kind = LobbySeat.Kind.BOT if record != null and record.is_bot \
				else LobbySeat.Kind.HUMAN
		if GameManager.party.may_remove() and not seat.is_local \
				and seat.peer_id in NetworkManager.connected_peer_ids():
			seat.action = LobbySeat.Action.KICK
		return seat
	seat.can_take = not GameManager.is_match_paused() and GameManager.tournament.may_seat(team_id)
	return seat


func _on_seat_pressed(slot: int, team_id: int) -> void:
	if _seat_at(team_id, slot).can_take:
		seat_picked.emit(team_id, slot)


func _on_seat_acted(slot: int, team_id: int) -> void:
	var seat: LobbySeat = _seat_at(team_id, slot)
	if seat.action == LobbySeat.Action.KICK:
		kick_requested.emit(seat.peer_id, seat.player_name)
