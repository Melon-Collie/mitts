class_name IceResurfacerModel
extends Node3D

# One ice resurfacer, built from primitives: snow tank over the front axle,
# the driver's station and wash-water tank over the rear, and the conditioner
# (blade housing, towel, water pipe) trailing on its arms.
#
# The origin is the rear axle's middle, on the ice; the machine faces local -Z.
# Mesh only: IceResurfacer places it and nothing reads it back.

const HULL_WIDTH_M: float = 2.2
# Rear axle back to where the towel lays its water, which is where the ice
# behind the machine turns clean.
const TOWEL_BACK_M: float = 1.4
# Rear axle forward to the nose and back to the towel's trailing edge.
const NOSE_AHEAD_M: float = 3.4
const TAIL_BACK_M: float = 1.55

const _AXLE_AHEAD_M: float = ResurfacerRoute.WHEELBASE_M
const _WHEEL_RADIUS_M: float = 0.42
const _WHEEL_TRACK_HALF_M: float = 0.93
const _DECK_Y: float = 0.83
const _STEER_LIMIT_RAD: float = 0.7

const _COLOR_BODY := Color(0.93, 0.92, 0.88)
const _COLOR_TRIM := Color(0.0, 0.22, 0.659)
const _COLOR_DARK := Color(0.13, 0.13, 0.15)
const _COLOR_TIRE := Color(0.06, 0.06, 0.07)
const _COLOR_METAL := Color(0.62, 0.64, 0.68)
const _COLOR_TOWEL := Color(0.78, 0.80, 0.82)
const _COLOR_LAMP := Color(1.0, 0.95, 0.8)
const _COLOR_BEACON := Color(1.0, 0.55, 0.1)
# Opaque, so crowd.gdshader paints it as a cap over the head.
const _COLOR_CAP := Color(0.12, 0.10, 0.10)
# Sitting height, the middle of the crowd's range.
const _DRIVER_SEATED_STATURE: float = 0.88
const _COLOR_JACKET := Color(0.70, 0.12, 0.14)

const _BEACON_ON_ENERGY: float = 3.0
const _BEACON_OFF_ENERGY: float = 0.3

var _meshes: Array[MeshInstance3D] = []
var _figure_parts: Array[MultiMeshInstance3D] = []
var _steered: Array[Node3D] = []
var _mat_beacon: StandardMaterial3D = null
var _transparency: float = 0.0


func _init() -> void:
	var body: StandardMaterial3D = _material(_COLOR_BODY, 0.45)
	var trim: StandardMaterial3D = _material(_COLOR_TRIM, 0.5)
	var dark: StandardMaterial3D = _material(_COLOR_DARK, 0.7)
	var tire: StandardMaterial3D = _material(_COLOR_TIRE, 0.95)
	var metal: StandardMaterial3D = _material(_COLOR_METAL, 0.35)
	metal.metallic = 0.6
	_build_chassis(body, trim, dark, metal)
	_build_wheels(tire, metal)
	_build_station(body, trim, dark, metal)
	_build_driver(dark)
	_build_conditioner(trim, dark, metal)


# Turns the front wheels `angle` radians off straight, positive to the left.
func steer(angle: float) -> void:
	var held: float = clampf(angle, -_STEER_LIMIT_RAD, _STEER_LIMIT_RAD)
	for pivot: Node3D in _steered:
		pivot.rotation.y = held


func set_beacon(lit: bool) -> void:
	_mat_beacon.emission_energy_multiplier = _BEACON_ON_ENERGY if lit else _BEACON_OFF_ENERGY


# 0 draws the machine solid, 1 not at all.
func set_fade(transparency: float) -> void:
	if is_equal_approx(transparency, _transparency):
		return
	_transparency = transparency
	for mesh: MeshInstance3D in _meshes:
		mesh.transparency = transparency
	for part: MultiMeshInstance3D in _figure_parts:
		part.transparency = transparency


# Skirted frame, the snow tank raked back at its nose, bumper and lamps.
func _build_chassis(body: StandardMaterial3D, trim: StandardMaterial3D,
		dark: StandardMaterial3D, metal: StandardMaterial3D) -> void:
	_box(Vector3(2.1, 0.55, 3.95), Vector3(0.0, 0.555, -1.3), trim)
	_box(Vector3(HULL_WIDTH_M, 0.2, 0.14), Vector3(0.0, 0.42, -3.33), dark)
	var lamp: StandardMaterial3D = _material(_COLOR_LAMP, 0.3)
	lamp.emission_enabled = true
	lamp.emission = _COLOR_LAMP
	lamp.emission_energy_multiplier = 1.5
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.3, 0.14, 0.05), Vector3(0.68 * side, 0.68, -3.29), lamp)
	# The tank: square at the back, its front face leaning back to the lid.
	var tank_top: float = 2.0
	_hull(body, [
			Vector3(-1.05, _DECK_Y, -3.25), Vector3(1.05, _DECK_Y, -3.25),
			Vector3(1.05, _DECK_Y, -0.75), Vector3(-1.05, _DECK_Y, -0.75),
			Vector3(-1.0, tank_top, -2.75), Vector3(1.0, tank_top, -2.75),
			Vector3(1.0, tank_top, -0.8), Vector3(-1.0, tank_top, -0.8)])
	_box(Vector3(1.86, 0.05, 1.8), Vector3(0.0, tank_top + 0.025, -1.75), metal)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.03, 0.2, 2.2), Vector3(1.045 * side, 1.32, -1.9), trim)
		# The ram that tips the tank to dump it.
		_box(Vector3(0.07, 0.62, 0.07), Vector3(0.98 * side, 1.16, -0.68), metal)


func _build_wheels(tire: StandardMaterial3D, metal: StandardMaterial3D) -> void:
	for axle_z: float in [0.0, -_AXLE_AHEAD_M]:
		for side: float in [-1.0, 1.0]:
			var pivot := Node3D.new()
			pivot.position = Vector3(_WHEEL_TRACK_HALF_M * side, _WHEEL_RADIUS_M, axle_z)
			add_child(pivot)
			if axle_z < 0.0:
				_steered.append(pivot)
			var wheel: MeshInstance3D = _cylinder(_WHEEL_RADIUS_M, 0.34, Vector3.ZERO, tire, pivot)
			wheel.rotation.z = PI * 0.5
			var hub: MeshInstance3D = _cylinder(0.2, 0.36, Vector3.ZERO, metal, pivot)
			hub.rotation.z = PI * 0.5


# Rear deck: the auger's tower and chute into the tank, the driver's seat and
# wheel on the left, the wash-water tank on the right, the beacon on its mast.
func _build_station(body: StandardMaterial3D, trim: StandardMaterial3D,
		dark: StandardMaterial3D, metal: StandardMaterial3D) -> void:
	_box(Vector3(2.1, 0.36, 1.45), Vector3(0.0, _DECK_Y + 0.18, -0.025), body)
	var deck: float = _DECK_Y + 0.36
	_box(Vector3(0.46, 1.0, 0.42), Vector3(0.22, deck + 0.5, -0.5), trim)
	_box(Vector3(0.36, 0.3, 0.5), Vector3(0.22, deck + 0.95, -0.86), trim)
	_box(Vector3(0.52, 0.12, 0.5), Vector3(-0.55, deck + 0.14, 0.3), dark)
	_box(Vector3(0.52, 0.56, 0.1), Vector3(-0.55, deck + 0.44, 0.56), dark)
	_box(Vector3(0.5, 0.52, 0.24), Vector3(-0.55, deck + 0.26, -0.33), trim)
	var wheel: MeshInstance3D = _cylinder(0.2, 0.035, Vector3(-0.55, deck + 0.62, -0.16), dark)
	wheel.rotation.x = deg_to_rad(-55.0)
	_box(Vector3(0.82, 0.5, 0.95), Vector3(0.6, deck + 0.25, 0.2), body)
	_cylinder(0.09, 0.05, Vector3(0.6, deck + 0.525, 0.2), metal)
	_cylinder(0.022, 0.62, Vector3(0.92, deck + 0.81, 0.6), metal)
	_mat_beacon = _material(_COLOR_BEACON, 0.3)
	_mat_beacon.emission_enabled = true
	_mat_beacon.emission = _COLOR_BEACON
	_mat_beacon.emission_energy_multiplier = _BEACON_OFF_ENERGY
	_cylinder(0.075, 0.13, Vector3(0.92, deck + 1.18, 0.6), _mat_beacon)


func _build_driver(dark: StandardMaterial3D) -> void:
	var deck: float = _DECK_Y + 0.36
	_box(Vector3(0.36, 0.16, 0.46), Vector3(-0.55, deck + 0.28, 0.1), dark)
	var seat: Vector3 = Vector3(-0.55, deck + 0.36, 0.26)
	var girth: float = ArenaFigureMesh.seated_scale(_DRIVER_SEATED_STATURE)
	var material: ShaderMaterial = ArenaFigureMesh.new_material()
	_figure_part(ArenaFigureMesh.seated_body_mesh(), _COLOR_JACKET, material,
			ArenaFigureMesh.figure_transform(seat, 0.0, girth))
	_figure_part(ArenaFigureMesh.head_mesh(), _COLOR_CAP, material,
			ArenaFigureMesh.head_transform(seat, 0.0, girth, 0.0))


# One part of the crowd's figure. crowd.gdshader reads its paint and its sway
# per instance, so even one figure is a MultiMesh; zero custom data holds it
# still.
func _figure_part(mesh: ArrayMesh, paint: Color, material: ShaderMaterial,
		at: Transform3D) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = 1
	mm.set_instance_transform(0, at)
	mm.set_instance_color(0, paint)
	mm.set_instance_custom_data(0, Color(0.0, 0.0, 0.0, 0.0))
	var part := MultiMeshInstance3D.new()
	part.multimesh = mm
	part.material_override = material
	add_child(part)
	_figure_parts.append(part)


# The sled behind the rear wheels: blade housing between two runners, hung
# from the frame on two arms, the water pipe over it and the towel dragging.
func _build_conditioner(trim: StandardMaterial3D, dark: StandardMaterial3D,
		metal: StandardMaterial3D) -> void:
	_box(Vector3(2.24, 0.26, 0.5), Vector3(0.0, 0.19, 1.02), trim)
	for side: float in [-1.0, 1.0]:
		_box(Vector3(0.06, 0.36, 0.8), Vector3(1.15 * side, 0.2, 0.95), dark)
		var arm: MeshInstance3D = _box(Vector3(0.08, 0.08, 0.62),
				Vector3(0.62 * side, 0.44, 0.7), metal)
		arm.rotation.x = deg_to_rad(-22.0)
	var pipe: MeshInstance3D = _cylinder(0.03, 2.1, Vector3(0.0, 0.37, 1.3), metal)
	pipe.rotation.z = PI * 0.5
	var towel: StandardMaterial3D = _material(_COLOR_TOWEL, 0.9)
	_box(Vector3(2.16, 0.025, 0.28), Vector3(0.0, 0.02, TOWEL_BACK_M), towel)


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	return mat


func _box(size: Vector3, at: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var box := BoxMesh.new()
	box.size = size
	box.material = mat
	return _add(box, at, self)


func _cylinder(radius: float, height: float, at: Vector3, mat: StandardMaterial3D,
		parent: Node3D = self) -> MeshInstance3D:
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = height
	cylinder.radial_segments = 14
	cylinder.rings = 1
	cylinder.material = mat
	return _add(cylinder, at, parent)


# A six-sided solid through eight corners: the bottom four then the top four,
# each counter-clockwise seen from above starting front-left.
func _hull(mat: StandardMaterial3D, c: Array[Vector3]) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face: Array in [[0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7],
			[4, 5, 6, 7], [3, 2, 1, 0]]:
		var normal: Vector3 = (c[face[2]] - c[face[0]]).cross(c[face[1]] - c[face[0]]).normalized()
		for corner: int in [0, 1, 2, 0, 2, 3]:
			st.set_normal(normal)
			st.add_vertex(c[face[corner]])
	var mesh: ArrayMesh = st.commit()
	mesh.surface_set_material(0, mat)
	_add(mesh, Vector3.ZERO, self)


func _add(mesh: Mesh, at: Vector3, parent: Node3D) -> MeshInstance3D:
	var inst := MeshInstance3D.new()
	inst.mesh = mesh
	inst.position = at
	parent.add_child(inst)
	_meshes.append(inst)
	return inst
