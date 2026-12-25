class_name LobbySpotlight
extends Node3D

# Picks one of the lobby's skaters out: the house comes down, a follow spot finds
# him, and his number and name ride over his head.

# From the camera's side of him, so the light is on what the camera sees.
const _LAMP_FROM := Vector3(5.0, 11.0, 0.0)
const _LAMP_ENERGY: float = 9.0
const _LAMP_RANGE: float = 22.0
const _LAMP_ANGLE: float = 9.5
const _HOUSE_LEVEL: float = 0.4
const _FADE_S: float = 0.3
const _SWING_RATE: float = 12.0
# The tag hangs this far over the ice, clear of a tall player's helmet.
const _TAG_HEIGHT_M: float = 2.0
const _TAG_GAP_PX: float = 6.0
# Over the ice and under the lobby's own UI.
const _TAG_LAYER: int = 5

var _house: ArenaHouseLights = null
var _lamp: SpotLight3D = null
var _tag: LobbyNameTag = null
var _skater: Skater = null
var _shown: float = 0.0
var _swing := Glide.new(_SWING_RATE)


# `house` null leaves the building's lights alone.
func _init(house: ArenaHouseLights) -> void:
	_house = house
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_lamp = SpotLight3D.new()
	_lamp.spot_range = _LAMP_RANGE
	_lamp.spot_angle = _LAMP_ANGLE
	_lamp.spot_angle_attenuation = 0.4
	_lamp.spot_attenuation = 0.5
	_lamp.visible = false
	add_child(_lamp)
	var layer := CanvasLayer.new()
	layer.layer = _TAG_LAYER
	add_child(layer)
	_tag = LobbyNameTag.new()
	_tag.visible = false
	layer.add_child(_tag)


# Once per drawn frame, after the camera has moved. `player` null is nobody.
func follow(player: LobbyWarmup.Player, camera: Camera3D, delta: float) -> void:
	if player != null:
		if player.skater != _skater:
			_turn_to(player.skater)
		_tag.show_player(player.look, player.club)
	_shown = move_toward(_shown, 1.0 if player != null else 0.0, delta / _FADE_S)
	if not is_instance_valid(_skater):
		_skater = null
		_shown = 0.0
	var on: bool = _shown > 0.0
	_lamp.visible = on
	_tag.visible = on
	if _house != null:
		_house.dim_to(lerpf(1.0, _HOUSE_LEVEL, _shown))
	if not on:
		_skater = null
		return
	var at: Vector3 = _skater.render_transform().origin
	_lamp.light_energy = _LAMP_ENERGY * _shown
	_lamp.look_at_from_position(at + _LAMP_FROM, at + _swing.step(delta))
	_place_tag(Vector3(at.x, _TAG_HEIGHT_M, at.z), camera)


func _turn_to(skater: Skater) -> void:
	if is_instance_valid(_skater):
		_swing.hand_over(skater.render_transform().origin - _skater.render_transform().origin)
	else:
		_swing.settle()
	_skater = skater


func _place_tag(over: Vector3, camera: Camera3D) -> void:
	_tag.visible = not camera.is_position_behind(over)
	if not _tag.visible:
		return
	_tag.modulate.a = _shown
	_tag.reset_size()
	var at: Vector2 = camera.unproject_position(over)
	_tag.position = at - Vector2(_tag.size.x * 0.5, _tag.size.y + _TAG_GAP_PX)
