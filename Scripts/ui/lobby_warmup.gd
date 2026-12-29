class_name LobbyWarmup
extends Node3D

# The lobby's players on the ice behind it, in the pregame skate: each a real
# Skater with a puck of his own. A player steps on at his bench when he joins,
# changes sweater and crosses to the other half when he changes sides, and goes
# off at the bench when he leaves.

const _SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const _PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
# Between two players stepping on: they come through one gate.
const _STEP_ON_EVERY_S: float = 0.45


class Player:
	var skater: Skater = null
	var puck: Puck = null
	var controller: WarmupController = null
	var club: int = -1
	var look: PlayerLook = null


# Keyed by who he is (_keyed), so a refresh that changes nobody changes nothing.
var _players: Dictionary[String, Player] = {}
var _going_off: Array[Player] = []
# Everyone on the ice, shared with each controller.
var _skaters: Array[Skater] = []
# By team: _time_s when its first man stepped on.
var _started_s: Array[float] = [0.0, 0.0]
# Key -> [PlayerLook, team, place in the spacing, players on that team, slot key].
var _roster: Dictionary[String, Array] = {}
var _clubs: Array[int] = [-1, -1]
var _no_match := WarmupController.NoMatch.new()
var _time_s: float = 0.0
var _next_step_on_s: float = 0.0


func _ready() -> void:
	add_child(_no_match)


# Slot key -> PlayerLook of everyone fielded, each club a TeamColorRegistry slot.
func set_players(looks: Dictionary[int, PlayerLook], home_club: int, away_club: int) -> void:
	_clubs = [home_club, away_club]
	_roster = _keyed(looks)
	for key: String in _players.keys():
		if _roster.has(key):
			_place(key)
		else:
			_players[key].controller.leaving = true
			_going_off.append(_players[key])
			_players.erase(key)


# Who is out for this slot key; null while nobody is.
func player_at(slot: int) -> Player:
	for key: String in _players:
		if _roster[key][4] == slot:
			return _players[key]
	return null


func _physics_process(delta: float) -> void:
	_time_s += delta
	for player: Player in _going_off:
		if player.controller.is_off():
			_going_off.erase(player)
			_remove(player)
			break
	if _players.size() < _roster.size() and _time_s >= _next_step_on_s and FigurePacer.claim():
		_step_on()
		_next_step_on_s = _time_s + _STEP_ON_EVERY_S


# The next player due, a side at a time while both have some to come.
func _step_on() -> void:
	var next: String = ""
	var fewest: int = PlayerRules.MAX_PER_TEAM + 1
	for key: String in _roster:
		var team_id: int = _roster[key][1]
		var on: int = _on_ice(team_id)
		if not _players.has(key) and on < fewest:
			fewest = on
			next = key
	if fewest == 0:
		_started_s[_roster[next][1]] = _time_s
	_players[next] = _spawn(_roster[next][0], _roster[next][1])
	_place(next)


func _on_ice(team_id: int) -> int:
	var on: int = 0
	for player: Player in _players.values():
		if player.controller.team_id == team_id:
			on += 1
	return on


func _spawn(look: PlayerLook, team_id: int) -> Player:
	var player := Player.new()
	var at: Vector2 = WarmupController.gate(team_id)
	player.puck = _PUCK_SCENE.instantiate() as Puck
	player.puck.position = Vector3(at.x, 0.0, at.y)
	add_child(player.puck)
	player.puck.set_server_mode(true)

	player.skater = _SKATER_SCENE.instantiate() as Skater
	player.skater.is_left_handed = look.is_left_handed
	player.skater.position = Vector3(at.x, GameRules.FACEOFF_SPAWN_HEIGHT, at.y)
	add_child(player.skater)
	player.skater.set_world_hud_hidden(true)
	player.skater.set_tape_config(StickTapeConfig.from_code(look.tape_code))
	player.skater.set_gear_style(GearStyleConfig.from_code(look.gear_style_code))
	player.skater.set_skin_tone(look.skin_tone)

	player.controller = WarmupController.new()
	add_child(player.controller)
	player.controller.setup(player.skater, player.puck, _no_match)
	player.controller.apply_attributes(look.attributes)
	player.controller.set_style(look.player_name.hash())
	player.controller.on_ice = _skaters
	_skaters.append(player.skater)
	# Off the bench, facing the ice.
	player.controller.face(Vector2.LEFT)
	player.puck.set_carrier(player.skater)
	player.controller.on_puck_picked_up_network()
	return player


# His side, his spot in its spacing, and its sweater.
func _place(key: String) -> void:
	var player: Player = _players[key]
	var look: PlayerLook = _roster[key][0]
	player.look = look
	var team_id: int = _roster[key][1]
	var changes_side: bool = player.controller.team_id != team_id
	player.controller.team_id = team_id
	player.controller.time_s = _time_s - _started_s[team_id]
	player.controller.place_index = _roster[key][2]
	player.controller.place_count = _roster[key][3]
	if changes_side or player.club != _clubs[team_id]:
		player.club = _clubs[team_id]
		player.skater.set_uniform(TeamColorRegistry.get_colors(player.club, team_id))
		player.skater.set_jersey_info(look.player_name, look.jersey_number)


func _remove(player: Player) -> void:
	_skaters.erase(player.skater)
	player.controller.queue_free()
	player.puck.queue_free()
	player.skater.queue_free()


# Everyone by what his skater is drawn from, numbered where several are alike.
static func _keyed(looks: Dictionary[int, PlayerLook]) -> Dictionary[String, Array]:
	var slots: Array[int] = []
	slots.assign(looks.keys())
	slots.sort()
	var counts: Array[int] = [0, 0]
	var alike: Dictionary[String, int] = {}
	var roster: Dictionary[String, Array] = {}
	for slot: int in slots:
		var team_id: int = LobbySlotKey.team_id(slot)
		var key: String = looks[slot].figure_key()
		alike[key] = alike.get(key, 0) + 1
		roster["%s/%d" % [key, alike[key]]] = [looks[slot], team_id, counts[team_id], 0, slot]
		counts[team_id] += 1
	for entry: Array in roster.values():
		entry[3] = counts[entry[1]]
	return roster
