class_name DropInSeats
extends RefCounted

# Host: the seats of a match under way. Who joined it and is watching until a bot
# gives them one, who has asked for a bot's, and which ones a player has left for good. Nothing changes hands
# in live play: `hand_over` does all of it at a whistle, before anyone is placed
# for the faceoff.

const BOTH_SIDES: Array[int] = [0, 1]
const _NO_SIDE: int = -1

# What a hand-over does, each the owner's:
# (peer_id) -> bool: this bot has to stay where he is
var is_held: Callable = Callable()
# (peer_id) -> bool: this spectator has loaded the match
var is_ready: Callable = Callable()
# (peer_id)
var remove_bot: Callable = Callable()
# (peer_id, team_id, team_slot)
var seat_player: Callable = Callable()
# (peer_id, team_id, team_slot)
var move_player: Callable = Callable()
# (team_id, team_slot)
var seat_bot: Callable = Callable()

var _state: GameStateMachine = null
# The sides a joiner may wait for a seat on.
var _sides: Array[int] = []
var _is_closed: bool = false
var _waiting: Array[int] = []
# Whose seat, and the bot's he has asked for.
var _asked: Dictionary[int, Vector2i] = {}
var _left: Array[Vector2i] = []
# Peers who joined a closed match, and the steam ids who may play in it anyway
# because they already have.
var _only_watching: Dictionary[int, bool] = {}
var _has_played: Dictionary[int, bool] = {}


# `is_closed`: whoever joins now only watches.
func _init(state: GameStateMachine, sides: Array[int], is_closed: bool) -> void:
	_state = state
	_sides = sides
	_is_closed = is_closed


func admits(steam_id: int) -> bool:
	return not _is_closed or _has_played.has(steam_id)


# A joiner found no empty seat, or may not have one. True if he is to play from a
# whistle on, false if he only watches.
func join_watching(peer_id: int, steam_id: int) -> bool:
	if not admits(steam_id):
		_only_watching[peer_id] = true
		return false
	if _seats(true).size() <= _waiting.size():
		return false
	_waiting.append(peer_id)
	return true


# Whether a spectator may move into a seat of his own choosing.
func may_take_a_seat(peer_id: int) -> bool:
	return not _only_watching.has(peer_id)


# A player picked this seat. True if a bot has it: it is his at the next whistle,
# unless he picks it again, which is taking it back.
func ask_for(peer_id: int, seat: Vector2i) -> bool:
	if not NetworkManager.is_bot_peer(_peer_in(seat)):
		return false
	if _asked.get(peer_id, Vector2i(-1, -1)) == seat:
		_asked.erase(peer_id)
	else:
		_asked[peer_id] = seat
	return true


# He moved to an empty seat. One a bot was going to fill leaves his old one to it.
func moved(peer_id: int, from: Vector2i, to: Vector2i) -> void:
	_asked.erase(peer_id)
	if to in _left:
		_left.erase(to)
		_left.append(from)


# He has a seat, or has gone.
func forget(peer_id: int) -> void:
	_waiting.erase(peer_id)
	_asked.erase(peer_id)
	_only_watching.erase(peer_id)


# A player has left this seat and it is not being kept for him. `steam_id` 0 for
# one who may not play again.
func left_for_good(team_id: int, team_slot: int, steam_id: int = 0) -> void:
	_left.append(Vector2i(team_id, team_slot))
	if steam_id != 0:
		_has_played[steam_id] = true


# How many people could join now and play.
func open_seats() -> int:
	return 0 if _is_closed else maxi(_seats(true).size() - _waiting.size(), 0)


func hand_over() -> void:
	for peer_id: int in _asked.keys():
		_give_what_he_asked_for(peer_id)
	for peer_id: int in _waiting.duplicate():
		if not is_ready.call(peer_id):
			continue
		var free: Array[Vector2i] = _seats(false)
		if free.is_empty():
			break
		var side: int = _side_for_party_of(peer_id)
		if side == _NO_SIDE:
			side = PlayerRules.assign_team(_humans_on(0), _humans_on(1))
		elif _on_side(free, side) == 0:
			# With his friends once a bot there is out of the box.
			continue
		var seat: Vector2i = DropInRules.pick(free, side, PlayerRules.preferred_slot(
				NetworkManager.get_peer_position(peer_id), _state.team_size))
		var bot: int = _peer_in(seat)
		if bot != 0:
			remove_bot.call(bot)
		_waiting.erase(peer_id)
		seat_player.call(peer_id, seat.x, seat.y)
	var left: Array[Vector2i] = _left
	_left = []
	for seat: Vector2i in left:
		if _peer_in(seat) == 0 and not _state.is_slot_reserved(seat.x, seat.y):
			seat_bot.call(seat.x, seat.y)


func _give_what_he_asked_for(peer_id: int) -> void:
	var seat: Vector2i = _asked[peer_id]
	var holder: int = _peer_in(seat)
	if _state.is_slot_reserved(seat.x, seat.y) \
			or (holder != 0 and not NetworkManager.is_bot_peer(holder)):
		_asked.erase(peer_id)
		return
	var is_watching: bool = not _state.players.has(peer_id)
	if is_held.call(holder) or is_held.call(peer_id) \
			or (is_watching and not is_ready.call(peer_id)):
		return
	forget(peer_id)
	if holder != 0:
		remove_bot.call(holder)
	if is_watching:
		seat_player.call(peer_id, seat.x, seat.y)
		return
	var from := Vector2i(_state.players[peer_id].team_id, _state.players[peer_id].team_slot)
	move_player.call(peer_id, seat.x, seat.y)
	_left.append(from)


# How many could join together and play on this side.
func open_seats_on(team_id: int) -> int:
	return mini(_on_side(_seats(true), team_id), open_seats())


# The side he is to share with those he came with; _NO_SIDE for one who came
# alone, for a party no side can take, and for the host's own friends, who may have
# come to play against him.
func _side_for_party_of(peer_id: int) -> int:
	var party: int = NetworkManager.get_peer_party(peer_id)
	if party == 0 or not GameManager.party.is_visitor(peer_id):
		return _NO_SIDE
	var friends: Array[int] = [0, 0]
	for other: int in _state.players:
		if NetworkManager.get_peer_party(other) == party:
			friends[_state.players[other].team_id] += 1
	var room: Array[int] = [_on_side(_seats(true), 0), _on_side(_seats(true), 1)]
	return DropInRules.side_for_party(NetworkManager.get_peer_party_size(peer_id), room, friends,
			_humans_on(0), _humans_on(1))


static func _on_side(seats: Array[Vector2i], team_id: int) -> int:
	return seats.filter(func(seat: Vector2i) -> bool: return seat.x == team_id).size()


# Every seat a joiner could have on his sides, empty or a bot's.
func _seats(with_held: bool) -> Array[Vector2i]:
	var seats: Array[Vector2i] = []
	for team_id: int in _sides:
		for slot: int in _state.team_size:
			var seat := Vector2i(team_id, slot)
			var peer_id: int = _peer_in(seat)
			if peer_id == 0:
				if not _state.is_slot_reserved(team_id, slot):
					seats.append(seat)
			elif NetworkManager.is_bot_peer(peer_id) \
					and (with_held or not is_held.call(peer_id)):
				seats.append(seat)
	return seats


# 0 when nobody is.
func _peer_in(seat: Vector2i) -> int:
	for peer_id: int in _state.players:
		var player: Dictionary = _state.players[peer_id]
		if player.team_id == seat.x and player.team_slot == seat.y:
			return peer_id
	return 0


func _humans_on(team_id: int) -> int:
	var count: int = 0
	for peer_id: int in _state.players:
		if _state.players[peer_id].team_id == team_id and not NetworkManager.is_bot_peer(peer_id):
			count += 1
	return count
