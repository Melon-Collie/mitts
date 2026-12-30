class_name ServerAttendance
extends RefCounted

# Who a server's match is for and who of them is there. Seats are the config's,
# players are known by SteamID, and times are seconds on the caller's clock.

enum Step { WAIT, START, GIVE_UP }

# With somebody there, how long the rest get to load and connect.
const STRAGGLER_S: float = 20.0
# With nobody there. The players are told the address while the server boots.
const NOBODY_S: float = 120.0

var _seats: Dictionary[int, MatchConfig.Seat] = {}
var _peers: Dictionary[int, int] = {}
var _opened_s: float = 0.0
var _first_here_s: float = -1.0


func _init(seats: Array[MatchConfig.Seat], now_s: float) -> void:
	for seat: MatchConfig.Seat in seats:
		_seats[seat.steam_id] = seat
	_opened_s = now_s


# Null for anyone the match is not for.
func seat_of(steam_id: int) -> MatchConfig.Seat:
	return _seats.get(steam_id, null)


# Returns the connection this one takes over from, or 0: a player who lost his
# connection can be back on a new one before the old one has timed out.
func arrive(steam_id: int, peer_id: int, now_s: float) -> int:
	var before: int = _peers.get(steam_id, 0)
	_peers[steam_id] = peer_id
	if _first_here_s < 0.0:
		_first_here_s = now_s
	return before


func leave(peer_id: int, now_s: float) -> void:
	var steam_id: Variant = _peers.find_key(peer_id)
	if steam_id == null:
		return
	_peers.erase(steam_id)
	if _peers.is_empty():
		_first_here_s = -1.0
		_opened_s = now_s


# SteamID -> peer id.
func present() -> Dictionary[int, int]:
	return _peers


func is_empty() -> bool:
	return _peers.is_empty()


func step(now_s: float) -> Step:
	if _peers.size() == _seats.size():
		return Step.START
	if _peers.is_empty():
		return Step.GIVE_UP if now_s - _opened_s >= NOBODY_S else Step.WAIT
	return Step.START if now_s - _first_here_s >= STRAGGLER_S else Step.WAIT
