class_name PartyTransport
extends RefCounted

# The party's Steam lobby, which it keeps wherever it plays: how its members find
# each other's machines, and what the lobby tells a friend who joins it. The
# loopback harness swaps in one of its own (PartyTrip.transport).

# What a lobby still being made is for: a listing, a server's address and its
# invite, in that order.
var _wanted: PackedStringArray = []


func _init() -> void:
	SteamManager.lobby_created.connect(_on_lobby_created)
	SteamManager.lobby_create_failed.connect(_forget_wanted.unbind(1))
	NetworkManager.session_reset.connect(_forget_wanted)


# Whether there is a party to go back to; a player alone may have no lobby.
func is_open() -> bool:
	return SteamManager.current_lobby_id != 0


# How many are in it, this player included.
func members() -> int:
	return SteamManager.lobby_member_steam_ids().size()


# Shared by everyone in it, and by nobody else. 0 for none.
func party_id() -> int:
	return SteamManager.current_lobby_id


# His SteamID. Steam's answer and not the one from before a trip: a leader who goes
# passes the lobby on.
func leader() -> int:
	return SteamManager.lobby_owner()


func is_leader() -> bool:
	return is_open() and leader() == SteamManager.steam_id


func host() -> MultiplayerPeer:
	return NetworkManager.steam_host_peer()


func join() -> MultiplayerPeer:
	return NetworkManager.steam_client_peer(leader()) if leader() != 0 else null


# Whether `address` is somewhere a game can be. Whoever hosts this machine names it,
# and he may be a stranger.
func may_dial(address: String) -> bool:
	return not OpenGame.game_address(address).is_empty()


# A connection to whoever plays the game at `address`: a server, or a player's
# machine (OpenGame.player_address). Steam connects two players by their SteamIDs,
# in the same lobby or not.
func dial(address: String) -> MultiplayerPeer:
	var player: int = OpenGame.player_at(address)
	if player != 0:
		return NetworkManager.steam_client_peer(player)
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_client(address.get_slice(":", 0),
			address.get_slice(":", 1).to_int()) == OK else null


# Into a friend's lobby, leaving none behind: "" once in it, or why not. A caller who
# has moved on in the meantime gets whatever answer there is.
func enter(lobby_id: int) -> String:
	if not SteamManager.is_available:
		return tr(&"JOIN_NEEDS_STEAM")
	var answers: Array[String] = []
	var on_joined: Callable = func(_id: int, _owner: int) -> void: answers.append("")
	var on_failed: Callable = func(why: String) -> void: answers.append(why)
	SteamManager.lobby_joined.connect(on_joined)
	SteamManager.lobby_join_failed.connect(on_failed)
	SteamManager.join_lobby(lobby_id)
	while answers.is_empty() and SteamManager.is_waiting_for_lobby():
		await (Engine.get_main_loop() as SceneTree).process_frame
	SteamManager.lobby_joined.disconnect(on_joined)
	SteamManager.lobby_join_failed.disconnect(on_failed)
	return answers[0] if not answers.is_empty() else tr(&"PARTY_TRIP_LOST")


# Whether the party is at somebody else's machine, as its leader last said: nobody is
# hosting the lobby itself.
func is_away() -> bool:
	return not _read(SteamManager.LOBBY_KEY_AWAY).is_empty()


func set_away(away: bool) -> void:
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_AWAY, "1" if away else "")


# The address of the game the party is at and the invite it asks for, "" for none.
func server() -> PackedStringArray:
	return [OpenGame.game_address(_read(SteamManager.LOBBY_KEY_SERVER)),
			_read(SteamManager.LOBBY_KEY_INVITE)]


# Leader: whoever joins the lobby follows the party to the game at `address`. One who
# has no lobby gets one, or his friends would have nothing to join.
func let_friends_in(address: String, invite: String) -> void:
	if not is_open():
		_make_one("", address, invite)
	elif is_leader():
		set_away(true)
		SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_INVITE, invite)
		SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SERVER, address)


# Puts the game being played at `address` on the Open Games screen. Every player
# there is told what to list, and only a lobby's owner can.
func list(listing: String, address: String) -> void:
	if not is_open():
		_make_one(listing, address, "")
		return
	var game: OpenGame = OpenGame.from_text(listing)
	if game == null or not is_leader():
		return
	let_friends_in(address, "")
	SteamManager.publish_game(game)
	if not SteamManager.is_lobby_public:
		SteamManager.set_lobby_visibility(true)


# Off the Open Games screen. Friends can still follow the party to its game.
func unlist() -> void:
	SteamManager.set_lobby_visibility(false)


# Leader, home again: a friend who joins now finds the party on his machine.
func come_home() -> void:
	unlist()
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SERVER, "")
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_INVITE, "")


# Leader: the whole party is off to a friend's lobby.
func send_on(lobby_id: int) -> void:
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SENT_ON, str(lobby_id))


# The lobby its leader has taken it to, or 0.
func sent_on() -> int:
	return _read(SteamManager.LOBBY_KEY_SENT_ON).to_int()


func _read(key: String) -> String:
	return SteamManager.lobby_data(SteamManager.current_lobby_id, key)


func _make_one(listing: String, address: String, invite: String) -> void:
	var is_asked_for: bool = not _wanted.is_empty()
	if is_asked_for and listing.is_empty():
		listing = _wanted[0]
	_wanted = [listing, address, invite]
	if not is_asked_for:
		SteamManager.create_lobby(GameRules.MAX_CONNECTIONS, false)


func _forget_wanted() -> void:
	_wanted.clear()


func _on_lobby_created(_lobby_id: int) -> void:
	if _wanted.is_empty():
		return
	var wanted: PackedStringArray = _wanted.duplicate()
	_wanted.clear()
	let_friends_in(wanted[1], wanted[2])
	if not wanted[0].is_empty():
		list(wanted[0], wanted[1])
