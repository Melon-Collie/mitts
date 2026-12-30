class_name PartyTransport
extends RefCounted

# How a party back from a server finds its leader's machine again: over the
# Steam lobby it never left. The loopback harness swaps in one of its own
# (PartyTrip.transport).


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


# Tells anyone who tries to join from outside that nobody is hosting.
func set_away(away: bool) -> void:
	SteamManager.set_lobby_data(SteamManager.LOBBY_KEY_AWAY, "1" if away else "")
