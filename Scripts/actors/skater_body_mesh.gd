class_name SkaterBodyMesh
extends RefCounted

# The whole body as ONE surface, so it is one draw in every pass it is in — the
# view and each shadow map that holds it: the skin (SkaterConnectedMesh) with
# the rigid parts (SkaterRigidParts) appended. The skin's binds come first;
# after them the rigid parts bind to their own bones at identity, upper then
# legs, so a rigid vertex is its bone's pose alone, as on its own mesh; then
# the skate upper's feet, which read it from the SKATE bone's frame; last, the
# neck's foot.

static var _cache: Dictionary = {}
static var _skin: Skin = null


# One per GearModelRegistry TUCK_* option, as the skin is; per pair of gloves:
# `top_right`, the top hand is his right (SkaterRigidParts), and `bare`, the
# gloves are off for a fight; per HELMET_* model, unless `bare_headed`; and per
# TONGUE_* option, as the skates' uppers are, with the sock down over a tucked one.
static func shared_mesh(tuck: int, top_right: bool = true,
		tongue: int = GearModelRegistry.TONGUE_STANDARD, bare: bool = false,
		bare_headed: bool = false, helmet: int = GearModelRegistry.HELMET_CLASSIC) -> ArrayMesh:
	var skin_mesh: ArrayMesh = SkaterConnectedMesh.shared_mesh(tuck,
			tongue == GearModelRegistry.TONGUE_TUCKED)
	if SkaterConnectedMesh.preview_pants_only:
		return skin_mesh
	var legs: ArrayMesh = SkaterRigidParts.leg_body_mesh(tongue)
	var key: String = "%d/%d/%d/%d/%d" % [skin_mesh.get_instance_id(), 1 if top_right else 0,
			legs.get_instance_id(), 1 if bare else 0, -1 if bare_headed else helmet]
	var built: ArrayMesh = _cache.get(key)
	if built == null:
		built = _build(skin_mesh, top_right, legs, bare, bare_headed, helmet)
		_cache[key] = built
	return built


static func shared_skin() -> Skin:
	if _skin == null:
		_skin = SkaterConnectedMesh.shared_skin().duplicate() as Skin
		for bone: int in SkaterMeshBuilder.UPPER_BONE_COUNT:
			_skin.add_bind(bone, Transform3D.IDENTITY)
		for bone: int in SkaterMeshBuilder.LEG_BONE_COUNT:
			_skin.add_bind(SkaterBodySkeleton.LEG_BONE_OFFSET + bone, Transform3D.IDENTITY)
		# SkaterRigidParts.SKATE_UPPER_FOOT_BIND, left then right.
		var foot_from_skate: Transform3D = SkateUpperMesh.SKATE_FROM_FOOT.affine_inverse()
		for foot: int in [SkaterMeshBuilder.LegBone.FOOT_L, SkaterMeshBuilder.LegBone.FOOT_R]:
			_skin.add_bind(SkaterBodySkeleton.LEG_BONE_OFFSET + foot, foot_from_skate)
		# SkaterRigidParts.NECK_FOOT_BIND.
		_skin.add_bind(SkaterBodySkeleton.deform_bone(SkaterConnectedMesh.Deform.NECK_FOOT),
				Transform3D.IDENTITY)
	return _skin


# The bind the upper rigid parts' bone 0 is moved to; the legs' follow theirs.
static func upper_bind_base() -> int:
	return SkaterConnectedMesh.shared_skin().get_bind_count()


static func _build(skin_mesh: ArrayMesh, top_right: bool, legs: ArrayMesh,
		bare: bool, bare_headed: bool, helmet: int) -> ArrayMesh:
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	for a: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
		out[a] = PackedVector3Array()
	for a: int in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		out[a] = PackedVector2Array()
	out[Mesh.ARRAY_COLOR] = PackedColorArray()
	out[Mesh.ARRAY_CUSTOM0] = PackedFloat32Array()
	out[Mesh.ARRAY_BONES] = PackedInt32Array()
	out[Mesh.ARRAY_WEIGHTS] = PackedFloat32Array()
	out[Mesh.ARRAY_INDEX] = PackedInt32Array()
	var upper: int = upper_bind_base()
	_append(out, skin_mesh.surface_get_arrays(0), 0)
	_append(out, SkaterRigidParts.upper_body_mesh(top_right, bare, bare_headed, helmet)
			.surface_get_arrays(0), upper)
	_append(out, legs.surface_get_arrays(0),
			upper + SkaterMeshBuilder.UPPER_BONE_COUNT)
	BodyAmbientOcclusion.bake(out, _is_arm_zone, _is_unshaded_zone)
	# After the bake, which looks out from the faces as they lie.
	SleeveHang.light_underarms(out, SkaterConnectedMesh.Bind.TORSO, {
		SkaterConnectedMesh.zone(SkaterConnectedMesh.sleeve_surface(-1.0)): -1.0,
		SkaterConnectedMesh.zone(SkaterConnectedMesh.sleeve_surface(1.0)): 1.0})
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out, [], {},
			ConnectedSkinBuilder.FACET_FORMAT)
	return mesh


# The sleeves, elbows, cuffs and hands: every upper zone before the torso's, and
# the fingers.
static func _is_arm_zone(zone: int) -> bool:
	var surface: int = zone - SkaterMeshBuilder.UPPER_ZONE_BASE
	return (surface >= 0 and surface < SkaterMeshBuilder.UpperSurface.TORSO) \
			or surface == SkaterMeshBuilder.UpperSurface.TOP_FINGERS \
			or surface == SkaterMeshBuilder.UpperSurface.BOTTOM_FINGERS


# The face, which must read under the helmet's brim, and the runners, which
# must read against the ice.
static func _is_unshaded_zone(zone: int) -> bool:
	return zone == SkaterMeshBuilder.UPPER_ZONE_BASE + SkaterMeshBuilder.UpperSurface.HELMET_SKIN \
			or zone == SkaterMeshBuilder.LegSurface.FOOT_L_RUNNER \
			or zone == SkaterMeshBuilder.LegSurface.FOOT_R_RUNNER


# `src`'s vertices after `out`'s, its bind indices moved up by `bind_offset`.
static func _append(out: Array, src: Array, bind_offset: int) -> void:
	var base: int = (out[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var n: int = (src[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	# A packed array held in an Array comes out a copy: each is taken out,
	# appended to and put back.
	for a: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
		var v3: PackedVector3Array = out[a]
		v3.append_array(src[a])
		out[a] = v3
	for a: int in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var v2: PackedVector2Array = out[a]
		v2.append_array(src[a])
		out[a] = v2
	var colors: PackedColorArray = out[Mesh.ARRAY_COLOR]
	colors.append_array(src[Mesh.ARRAY_COLOR])
	out[Mesh.ARRAY_COLOR] = colors
	for a: int in [Mesh.ARRAY_WEIGHTS, Mesh.ARRAY_CUSTOM0]:
		var floats: PackedFloat32Array = out[a]
		floats.append_array(src[a])
		out[a] = floats
	var bones: PackedInt32Array = out[Mesh.ARRAY_BONES]
	var src_bones: PackedInt32Array = src[Mesh.ARRAY_BONES]
	for b: int in src_bones:
		bones.append(b + bind_offset)
	out[Mesh.ARRAY_BONES] = bones
	var indices: PackedInt32Array = out[Mesh.ARRAY_INDEX]
	var src_indices: Variant = src[Mesh.ARRAY_INDEX]
	if src_indices == null or (src_indices as PackedInt32Array).is_empty():
		for i: int in n:
			indices.append(base + i)
	else:
		for i: int in src_indices:
			indices.append(base + i)
	out[Mesh.ARRAY_INDEX] = indices
