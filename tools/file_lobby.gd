extends PartyTransport

# Steam's lobbies for processes on one machine: a directory a lobby, with a file for
# each member, the oldest of whom is its leader, and one for each piece of its data.
# A player's machine is a loopback port worked out from his SteamID.

const FIRST_ID: int = 76561197960265729
# Clear of the scenario's own port, its server and the stand-in it is asked of.
const _PLAYER_PORTS: int = 20

var _root: String = ""
var _port: int = 0
var _lobby: int = 0
var _made: int = 0


func _init(out: String, port: int) -> void:
	super()
	_root = out.path_join("lobbies")
	_port = port
	NetworkManager.session_reset.connect(_on_session_reset)


func is_open() -> bool:
	return _lobby != 0


func members() -> int:
	return _member_files().size()


func party_id() -> int:
	return _lobby


func leader() -> int:
	var files: PackedStringArray = _member_files()
	return files[0].get_slice("_", 2).to_int() if not files.is_empty() else 0


func is_leader() -> bool:
	return is_open() and leader() == SteamManager.steam_id


func host() -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_server(_port_of(SteamManager.steam_id),
			GameRules.MAX_CONNECTIONS) == OK else null


func join() -> MultiplayerPeer:
	return _client("127.0.0.1", _port_of(leader())) if leader() != 0 else null


func may_dial(_address: String) -> bool:
	return true


func dial(address: String) -> MultiplayerPeer:
	var player: int = OpenGame.player_at(address)
	if player != 0:
		return _client("127.0.0.1", _port_of(player))
	return _client(address.get_slice(":", 0), address.get_slice(":", 1).to_int())


func enter(lobby_id: int) -> String:
	leave()
	if not DirAccess.dir_exists_absolute(_dir(lobby_id)):
		return "no lobby %d" % lobby_id
	_join(lobby_id)
	return ""


func is_away() -> bool:
	return read("away") == "1"


func set_away(away: bool) -> void:
	write("away", "1" if away else "")


func server() -> PackedStringArray:
	return [read("server"), read("invite")]


func let_friends_in(address: String, invite: String) -> void:
	if not is_open():
		make()
	if is_leader():
		set_away(true)
		write("invite", invite)
		write("server", address)


func list(listing: String, address: String) -> void:
	let_friends_in(address, "")
	if is_leader():
		write("listing", listing)


func unlist() -> void:
	write("listing", "")


func come_home() -> void:
	unlist()
	write("server", "")
	write("invite", "")


func send_on(lobby_id: int) -> void:
	write("sent_on", str(lobby_id))


func sent_on() -> int:
	return read("sent_on").to_int()


func make() -> int:
	_made += 1
	var id: int = (SteamManager.steam_id - FIRST_ID + 1) * 1000 + _made
	DirAccess.make_dir_recursive_absolute(_dir(id))
	_join(id)
	return id


func leave() -> void:
	for file: String in _member_files():
		if file.get_slice("_", 2).to_int() == SteamManager.steam_id:
			DirAccess.remove_absolute(_dir(_lobby).path_join(file))
	_lobby = 0


# The path of this player's own place in it, for whoever clears up after a crash.
func own_file() -> String:
	for file: String in _member_files():
		if file.get_slice("_", 2).to_int() == SteamManager.steam_id:
			return _dir(_lobby).path_join(file)
	return ""


func read(key: String) -> String:
	return read_from(_lobby, key)


# Only its leader's word reaches a Steam lobby.
func write(key: String, value: String) -> void:
	if is_leader():
		write_to(_lobby, key, value)


func read_from(lobby_id: int, key: String) -> String:
	var path: String = _dir(lobby_id).path_join(key)
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func write_to(lobby_id: int, key: String, value: String) -> void:
	var path: String = _dir(lobby_id).path_join(key)
	# In one step, for a reader in another process.
	var file: FileAccess = FileAccess.open(path + "~%d" % SteamManager.steam_id, FileAccess.WRITE)
	file.store_string(value)
	file.close()
	DirAccess.rename_absolute(path + "~%d" % SteamManager.steam_id, path)


# The first lobby `player` leads, or 0.
func lobby_of(player: int) -> int:
	for name: String in DirAccess.get_directories_at(_root):
		var files: PackedStringArray = _files_in(name.to_int())
		if not files.is_empty() and files[0].get_slice("_", 2).to_int() == player:
			return name.to_int()
	return 0


# The first one on the list, or 0.
func listed() -> int:
	for name: String in DirAccess.get_directories_at(_root):
		if not read_from(name.to_int(), "listing").is_empty() \
				and not _files_in(name.to_int()).is_empty():
			return name.to_int()
	return 0


func _join(lobby_id: int) -> void:
	_lobby = lobby_id
	FileAccess.open(_dir(lobby_id).path_join("member_%d_%d" % [
			int(Time.get_unix_time_from_system() * 1000.0), SteamManager.steam_id]),
			FileAccess.WRITE).close()


func _member_files() -> PackedStringArray:
	return _files_in(_lobby)


func _files_in(lobby_id: int) -> PackedStringArray:
	var out := PackedStringArray()
	if lobby_id == 0 or not DirAccess.dir_exists_absolute(_dir(lobby_id)):
		return out
	for file: String in DirAccess.get_files_at(_dir(lobby_id)):
		if file.begins_with("member_"):
			out.append(file)
	out.sort()
	return out


func _dir(lobby_id: int) -> String:
	return _root.path_join(str(lobby_id))


func _port_of(player: int) -> int:
	return _port + _PLAYER_PORTS + player - FIRST_ID


func _client(address: String, port: int) -> MultiplayerPeer:
	var peer := ENetMultiplayerPeer.new()
	return peer if peer.create_client(address, port) == OK else null


# As NetworkManager leaves Steam's when a session ends, and the trip's own changes of
# machine keep it.
func _on_session_reset() -> void:
	if not GameManager.party.trip.get("_dropping"):
		leave()
