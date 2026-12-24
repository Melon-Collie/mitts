class_name LobbyArenaBackdrop
extends ArenaBackdrop

# The arena behind the lobby panel, under a slowly drifting camera. The crowd
# re-tints as the lobby's team colors resolve, so color votes repaint the bowl
# live, and the roster sits on the benches as itself (set_benches).

# Camera path: a slow elliptical drift inside the bowl, matched to the rink's
# 60×26 footprint so the framing keeps a similar distance to the near boards
# all the way around. One lap ≈ 3.5 minutes — present, never distracting.
const _ORBIT_RADIUS_X: float = 16.0
const _ORBIT_RADIUS_Z: float = 22.0
const _ORBIT_HEIGHT: float = 8.5
const _ORBIT_SPEED: float = 0.03  # rad/s
const _LOOK_TARGET: Vector3 = Vector3(0.0, 1.2, 0.0)
const _CAMERA_FOV: float = 65.0

# Center-to-center spacing of seated players along the bench. 5 players
# (a full 5v5 side) at this spacing spans 4.2 m of the 6 m bench.
const _SEAT_SPACING: float = 1.05
# A figure faces −Z; the benches face the ice along −X.
const _FACE_THE_ICE: float = PI * 0.5

var _orbit_angle: float = 0.0

# [home, away] PlayerLooks in seat order, and the seated LockerMannequin of each,
# by _seat_keys: a figure is kept as long as somebody seated is drawn like it.
var _benches: Array = [[], []]
var _figures: Array[Dictionary] = [{}, {}]
# Somebody has no figure yet.
var _seats_open: bool = false


func _process(delta: float) -> void:
	super(delta)
	_seat_one()


func _move_camera(delta: float) -> void:
	_camera.fov = _CAMERA_FOV
	_orbit_angle = fmod(_orbit_angle + _ORBIT_SPEED * delta, TAU)
	_camera.position = Vector3(
			cos(_orbit_angle) * _ORBIT_RADIUS_X,
			_ORBIT_HEIGHT,
			sin(_orbit_angle) * _ORBIT_RADIUS_Z)
	_camera.look_at(_LOOK_TARGET)


# ── Benches ──────────────────────────────────────────────────────────────────

# [home, away], each an Array of PlayerLook in seat order (LobbyBench.benches).
func set_benches(benches: Array) -> void:
	_benches = benches
	_reseat()


func set_team_color_slots(home_slot: int, away_slot: int) -> bool:
	var changed: bool = super(home_slot, away_slot)
	if changed:
		_reseat()
	return changed


# Those who left get up and the rest slide along; whoever is new sits down as
# _seat_one gets to them.
func _reseat() -> void:
	_seats_open = true
	for team_id: int in 2:
		var keys: PackedStringArray = _seat_keys(team_id)
		var seated: Dictionary = _figures[team_id]
		for key: String in seated.keys():
			var at: int = keys.find(key)
			if at < 0:
				(seated[key] as LockerMannequin).queue_free()
				seated.erase(key)
			else:
				(seated[key] as LockerMannequin).position = _seat(team_id, at, keys.size())


func _seat_one() -> void:
	if not _seats_open or _stands == null or _home_slot < 0:
		return
	for team_id: int in 2:
		var keys: PackedStringArray = _seat_keys(team_id)
		for i: int in keys.size():
			if _figures[team_id].has(keys[i]):
				continue
			if FigurePacer.claim():
				var look: PlayerLook = _benches[team_id][i]
				var figure := LockerMannequin.new()
				figure.seated = true
				add_child(figure)
				figure.position = _seat(team_id, i, keys.size())
				figure.rotation.y = _FACE_THE_ICE
				figure.wear(look, TeamColorRegistry.get_colors(
						_home_slot if team_id == 0 else _away_slot, team_id))
				_figures[team_id][keys[i]] = figure
			return
	_seats_open = false


func _seat(team_id: int, index: int, count: int) -> Vector3:
	return _stands.bench_seat_center(team_id) + Vector3(0.0, 0.0,
			(float(index) - float(count - 1) * 0.5) * _SEAT_SPACING)


# One per seated look, unique within the team: everything its figure is drawn
# from, and which of several alike it is.
func _seat_keys(team_id: int) -> PackedStringArray:
	var keys: PackedStringArray = []
	var alike: Dictionary[String, int] = {}
	var club: int = _home_slot if team_id == 0 else _away_slot
	for look: PlayerLook in _benches[team_id]:
		var key: String = "%d/%s" % [club, look.figure_key()]
		alike[key] = alike.get(key, 0) + 1
		keys.append("%s/%d" % [key, alike[key]])
	return keys
