class_name PartyTransport
extends RefCounted

# How a party back from a server finds its leader's machine again: over the
# Steam lobby it never left. The loopback harness swaps in one of its own
# (PartyTrip.transport).

# A listing and its server's address, waiting for a lobby to be listed under.
var _unlisted: PackedStringArray = []


func _init() -> void:
	SteamManager.lobby_created.connect(_on_lobby_created)
	SteamManager.lobby_create_failed.connect(_forget_listing.unbind(1))
	NetworkManager.session_reset.connect(_forget_listing)


# Whether there is a party to go back to; a player alone has no lobby.
func is_open() -> bool:
	return SteamManager.current_lobby_id != 0


# Steam's answer and not the one from before the trip: a leader who quit in the
# meantime has passed the lobby on.
func is_leader() -> bool:
	return SteamManager.lobby_owner() == SteamManager.steam_id


func host() -> MultiplayerPeer:
	return NetworkManager.steam_host_peer()


func join() -> MultiplayerPeer:
	var leader: int = SteamManager.lobby_owner()
	return NetworkManager.steam_client_peer(leader) if leader != 0 else null


# Whether the party is at a server, as its leader last said.
func is_away() -> bool:
	return SteamManager.is_party_away(SteamManager.current_lobby_id)


func leave() -> void:
	SteamManager.leave_lobby()


# Puts the game being played at `server` on the Open Games screen. Every player
# there is told what to list, and only the lobby's owner can. A leader who came
# alone has no lobby, so one is made.
func list(listing: String, server: String, leads: bool) -> void:
	if not is_open():
		if leads:
			var is_asked_for: bool = not _unlisted.is_empty()
			_unlisted = [listing, server]
			if not is_asked_for:
				SteamManager.create_lobby(GameRules.MAX_CONNECTIONS, false)
		return
	var game: OpenGame = OpenGame.from_text(listing)
	if game == null or not is_leader():
		return
	set_away(true)
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SERVER, server)
	SteamManager.publish_game(game)
	if not SteamManager.is_lobby_public:
		SteamManager.set_lobby_visibility(true)


# Lets whoever joins the lobby follow the party to `server`, for a game that is not
# on the list.
func let_friends_in(server: String, invite: String) -> void:
	if is_open() and is_leader():
		SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_INVITE, invite)
		SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SERVER, server)


func unlist() -> void:
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_SERVER, "")
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_INVITE, "")
	SteamManager.set_lobby_visibility(false)


func _forget_listing() -> void:
	_unlisted.clear()


func _on_lobby_created(_lobby_id: int) -> void:
	if _unlisted.is_empty():
		return
	var waiting: PackedStringArray = _unlisted.duplicate()
	_unlisted.clear()
	list(waiting[0], waiting[1], true)


# Tells anyone who tries to join from outside that nobody is hosting.
func set_away(away: bool) -> void:
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_AWAY, "1" if away else "")
