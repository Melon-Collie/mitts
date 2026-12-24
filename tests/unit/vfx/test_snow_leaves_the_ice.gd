extends GutTest

# Snow thrown by the skates starts on the ice. The skater's origin rides
# GameRules.FACEOFF_SPAWN_HEIGHT above it, so an emitter placed off
# `skater.global_position` throws its snow from his waist.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const FRAME_S: float = 1.0 / 60.0
const TOLERANCE_M: float = 0.001


func _braking_skater() -> Skater:
	var skater: Skater = SKATER_SCENE.instantiate() as Skater
	add_child_autofree(skater)
	skater.global_position = Vector3(0.0, GameRules.FACEOFF_SPAWN_HEIGHT, 0.0)
	skater.velocity = Vector3(0.0, 0.0, -6.0)
	skater.is_braking = true
	return skater


func _spraying(skater: Skater) -> Array[CPUParticles3D]:
	var out: Array[CPUParticles3D] = []
	for child: Node in skater.get_node("VFX").get_children():
		var emitter: CPUParticles3D = child as CPUParticles3D
		if emitter != null and emitter.emitting:
			out.append(emitter)
	return out


func test_a_hockey_stop_sprays_from_the_ice_under_the_skates() -> void:
	var skater: Skater = _braking_skater()
	var vfx: SkaterVFX = skater.get_node("VFX") as SkaterVFX
	vfx._process(FRAME_S)
	var stop: CPUParticles3D = vfx._stop_spray_emitter
	assert_true(stop.emitting, "a stop at speed throws snow")
	assert_almost_eq(stop.global_position.y, IceVFX.ICE_Y, TOLERANCE_M)
	var from_body: Vector3 = stop.global_position - skater.global_position
	from_body.y = 0.0
	assert_lt(from_body.length(), 0.5, "the fan starts at the skates, not out ahead of them")


func test_blade_marks_lie_on_the_ice() -> void:
	var skater: Skater = _braking_skater()
	var vfx: SkaterVFX = skater.get_node("VFX") as SkaterVFX
	vfx._process(FRAME_S)
	for emitter: GPUParticles3D in vfx._blade_trail_emitters:
		assert_almost_eq(emitter.global_position.y, IceVFX.ICE_Y, TOLERANCE_M)


func test_a_ghosted_skater_stops_spraying() -> void:
	var skater: Skater = _braking_skater()
	var vfx: SkaterVFX = skater.get_node("VFX") as SkaterVFX
	vfx._process(FRAME_S)
	skater.is_ghost = true
	vfx._process(FRAME_S)
	assert_eq(_spraying(skater).size(), 0)
