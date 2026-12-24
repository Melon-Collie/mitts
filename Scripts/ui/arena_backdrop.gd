class_name ArenaBackdrop
extends Node3D

# The real RinkArena scene (rink, stands, crowd, lights) live behind a menu, in
# two teams' colors, with a camera the subclass moves. No match is on: the
# jumbotron is pinned to its attract screen. PlayerPrefs.apply_video() is
# re-applied once the arena lands so the user's Video options carry into it.

const ARENA_SCENE_PATH: String = "res://Scenes/RinkArena.tscn"

var _camera: Camera3D = null
var _stands: ArenaStands = null
var _jumbotron: Jumbotron = null
var _home_slot: int = -1
var _away_slot: int = -1


func _ready() -> void:
	var arena: Node3D = (load(ARENA_SCENE_PATH) as PackedScene).instantiate() as Node3D
	add_child(arena)
	_stands = arena.find_child("ArenaStands", false, false) as ArenaStands
	_jumbotron = arena.find_child("Jumbotron", false, false) as Jumbotron
	if _jumbotron != null:
		_jumbotron.lock_attract()
	_camera = Camera3D.new()
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_camera)
	_move_camera(0.0)
	_camera.current = true
	# Deferred: apply_video reads the main loop's current_scene, which isn't
	# assigned yet while that scene's children are still in _ready().
	PlayerPrefs.call_deferred(&"apply_video")


func _process(delta: float) -> void:
	_move_camera(delta)


# Subclass: where the camera is `delta` on from the last call.
func _move_camera(_delta: float) -> void:
	pass


# Re-tint the crowd, benches and jumbotron; true when the colors changed.
# ArenaStands.setup() is a full bowl rebuild, so the same pair does nothing.
func set_team_color_slots(home_slot: int, away_slot: int) -> bool:
	if home_slot == _home_slot and away_slot == _away_slot:
		return false
	_home_slot = home_slot
	_away_slot = away_slot
	var home: Dictionary = TeamColorRegistry.get_colors(home_slot, 0)
	var away: Dictionary = TeamColorRegistry.get_colors(away_slot, 1)
	if _stands != null:
		_stands.setup(home.primary, home.secondary, away.primary, away.secondary)
	if _jumbotron != null:
		_jumbotron.set_team_colors(home.primary, home.secondary, away.primary, away.secondary)
	return true
