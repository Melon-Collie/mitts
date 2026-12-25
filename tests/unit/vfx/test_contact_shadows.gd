extends GutTest

# The shade IceRingField puts on the ice under everyone standing on it: who gets
# one, where, and that the shader has room for them all.

const _SHADER_PATH: String = "res://Shaders/ice.gdshader"

var _material: ShaderMaterial = null
var _field: IceRingField = null


func before_each() -> void:
	_material = ShaderMaterial.new()
	_material.shader = load(_SHADER_PATH) as Shader
	_field = IceRingField.new()
	_field.setup(_material)
	add_child_autofree(_field)


func after_each() -> void:
	SkaterShadows.set_enabled(true)


func _skater_at(at: Vector3) -> Skater:
	var skater: Skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = at
	skater.reset_physics_interpolation()
	return skater


func _count() -> int:
	_field._push_contacts()
	return _material.get_shader_parameter(&"contact_count")


func test_a_skater_and_a_goalie_each_stand_on_one() -> void:
	_skater_at(Vector3(3.0, 0.0, -7.0))
	var scene_root := Node3D.new()
	add_child_autofree(scene_root)
	var puck: Puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	scene_root.add_child(puck)
	var spawner := ActorSpawner.new()
	spawner.setup(scene_root)
	spawner.spawn_single_goalie(puck, GameRules.GOAL_LINE_Z, true)
	assert_eq(_count(), 2)
	var pool: Vector4 = (_material.get_shader_parameter(&"contact_pos") as PackedVector4Array)[0]
	assert_almost_eq(pool.x, 3.0, 0.01)
	assert_almost_eq(pool.y, -7.0, 0.01)


func test_a_ghost_casts_none() -> void:
	var skater: Skater = _skater_at(Vector3.ZERO)
	skater.is_ghost = true
	assert_eq(_count(), 0)


func test_the_player_shadows_setting_turns_them_off() -> void:
	_skater_at(Vector3.ZERO)
	SkaterShadows.set_enabled(false)
	assert_eq(_count(), 0)


func test_the_shader_array_holds_every_contact() -> void:
	var src: String = FileAccess.get_file_as_string(_SHADER_PATH)
	assert_string_contains(src, "uniform vec4 contact_pos[%d];" % IceRingField.MAX_CONTACTS)
	assert_gte(IceRingField.MAX_CONTACTS, 5 * 2 + 2, "a full 5v5 and both goalies")
