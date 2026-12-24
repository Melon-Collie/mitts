extends GutTest

# Snow thrown by the skates starts on the ice. The skater's origin rides
# GameRules.FACEOFF_SPAWN_HEIGHT above it, so an emitter placed off
# `skater.global_position` throws its snow from his waist.

const SKATER_SCENE: PackedScene = preload("res://Scenes/Skater.tscn")
const PUCK_SCENE: PackedScene = preload("res://Scenes/Puck.tscn")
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


func test_a_body_down_on_the_ice_plows_snow_from_the_ice() -> void:
	var skater: Skater = _braking_skater()
	skater.is_braking = false
	skater.is_knocked_down = true
	var vfx: SkaterVFX = skater.get_node("VFX") as SkaterVFX
	vfx._process(FRAME_S)
	assert_true(vfx._slide_spray_emitter.emitting, "a slide at speed plows snow")
	assert_almost_eq(vfx._slide_spray_emitter.global_position.y, IceVFX.ICE_Y, TOLERANCE_M)
	skater.velocity = Vector3.ZERO
	vfx._process(FRAME_S)
	assert_false(vfx._slide_spray_emitter.emitting, "a body at rest plows none")


func test_a_hard_turn_throws_snow_to_the_outside_of_the_arc() -> void:
	var skater: Skater = _braking_skater()
	skater.is_braking = false
	var vfx: SkaterVFX = skater.get_node("VFX") as SkaterVFX
	vfx._process(FRAME_S)
	# Travelling -Z and turning toward +X at 12 m/s² for a quarter second.
	for _i: int in 15:
		skater.velocity = skater.velocity.rotated(Vector3.UP, -12.0 / 6.0 * FRAME_S)
		vfx._process(FRAME_S)
	var carve: CPUParticles3D = vfx._carve_spray_emitter
	assert_true(carve.emitting, "a 12 m/s² turn carves")
	assert_almost_eq(carve.global_position.y, IceVFX.ICE_Y, TOLERANCE_M)
	var thrown: Vector3 = carve.global_transform.basis * carve.direction
	assert_lt(thrown.x, 0.0, "the snow leaves away from the turn")


func _puck_vfx_at(height_above_ice: float) -> PuckVFX:
	var puck: Puck = PUCK_SCENE.instantiate() as Puck
	add_child_autofree(puck)
	puck.set_physics_process(false)
	puck.global_position = Vector3(12.0, puck.ice_height + height_above_ice, 0.0)
	return puck.get_node("VFX") as PuckVFX


func test_a_low_board_hit_kicks_snow_off_the_ice() -> void:
	var vfx: PuckVFX = _puck_vfx_at(0.1)
	vfx.fire_board_impact_burst(15.0)
	assert_true(vfx._board_puff.emitting)
	assert_almost_eq(vfx._board_puff.global_position.y, IceVFX.ICE_Y, TOLERANCE_M)


func test_a_puck_off_the_glass_shakes_no_snow_loose() -> void:
	var vfx: PuckVFX = _puck_vfx_at(1.5)
	vfx.fire_board_impact_burst(15.0)
	assert_false(vfx._board_puff.emitting)
