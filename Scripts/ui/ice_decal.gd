class_name IceDecal

# Flat, unlit shapes for chrome drawn on the ice from code.

const RIM_M: float = 0.045          # the dark edge that gives a colour contrast on white ice
const ICE_Y: float = 0.05           # the skater HUD's ice-decal height
const RIM_Y: float = 0.045


static func material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = color
	return mat


static func node(shape: Mesh, mat: Material, y: float) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.mesh = shape
	out.material_override = mat
	out.position = Vector3(0.0, y, 0.0)
	return out


static func mesh(verts: PackedVector3Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


# Where `node3d` is DRAWN this frame, which for a skater or the puck is between
# ticks.
static func ground_of(node3d: Node3D) -> Vector3:
	var skater := node3d as Skater
	if skater != null:
		return skater.render_transform().origin
	return node3d.get_global_transform_interpolated().origin
