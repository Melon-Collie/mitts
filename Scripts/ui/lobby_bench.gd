class_name LobbyBench
extends RefCounted

# Who sits on the lobby backdrop's benches, and as whom: one PlayerLook per
# fielded slot, humans and bots, in slot order. The host reads a human's build
# and cosmetics from NetworkManager's join-time copy; a client keeps what the
# host's roster relayed, keyed by peer rather than slot because a slot swap
# rebuilds the slot's entry from its lettering alone.

var _peer_looks: Dictionary[int, PlayerLook] = {}


# Client: one roster entry's look (LobbyManager's roster array, cosmetics after
# its first seven fields).
func remember(entry: Array) -> void:
	var look := PlayerLook.new()
	look.cosmetics_from_wire(entry, 7)
	_peer_looks[int(entry[0])] = look


# A seated peer's whole look: the slot entry's lettering on the build and
# cosmetics the host holds for that peer.
func look_for(entry: Dictionary) -> PlayerLook:
	var peer_id: int = entry.peer_id
	var look: PlayerLook = _peer_looks.get(peer_id, PlayerLook.new())
	if NetworkManager.is_host:
		look.attributes = NetworkManager.get_peer_attributes(peer_id)
		look.skin_tone = NetworkManager.get_peer_skin_tone(peer_id)
		look.tape_code = NetworkManager.get_peer_tape_code(peer_id)
		look.gear_style_code = NetworkManager.get_peer_gear_style(peer_id)
		look.title_id = NetworkManager.get_peer_title(peer_id)
		look.pose_code = NetworkManager.get_peer_poses(peer_id)
	look.player_name = entry.player_name
	look.jersey_number = entry.get("jersey_number", 10)
	look.is_left_handed = entry.is_left_handed
	return look


# Slot key -> PlayerLook of every fielded slot, humans and bots. Slots beyond the
# live team size aren't fielded.
func looks_by_slot(lobby_slots: Dictionary, team_size: int) -> Dictionary[int, PlayerLook]:
	var looks: Dictionary[int, PlayerLook] = {}
	for k: int in lobby_slots:
		if LobbySlotKey.is_spectator(k) or LobbySlotKey.slot(k) >= team_size:
			continue
		looks[k] = look_for(lobby_slots[k])
	var bot_id: int = 0
	for bot_key: int in NetworkManager.pending_bot_slots:
		if not NetworkManager.pending_bot_slots[bot_key]:
			continue
		if LobbySlotKey.is_spectator(bot_key) or LobbySlotKey.slot(bot_key) >= team_size:
			continue
		looks[bot_key] = PlayerLook.for_bot(NetworkManager.pending_bot_identities.get(bot_key, {}),
				bot_id, LobbySlotKey.slot(bot_key))
		bot_id += 1
	return looks


# looks_by_slot as [home, away], each an Array of PlayerLook in slot order.
static func benches(looks: Dictionary[int, PlayerLook]) -> Array:
	var keys: Array[int] = looks.keys()
	keys.sort()
	var out: Array = [[], []]
	for key: int in keys:
		out[LobbySlotKey.team_id(key)].append(looks[key])
	return out
