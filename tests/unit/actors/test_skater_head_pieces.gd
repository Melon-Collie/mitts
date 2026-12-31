extends GutTest

# The head, the face gear and the hair are per-player meshes riding the helmet bone of a
# rig whose body mesh every skater shares. What a headless run can pin:
# a pick reaches the bone, a bare pick leaves nothing drawn, and the ghost fade
# both reaches the hair and gives back each piece's design alpha afterwards.

var _skater: Skater = null


func before_each() -> void:
	_skater = (load("res://Scenes/Skater.tscn") as PackedScene).instantiate()
	add_child_autofree(_skater)


func _look(hair: int, facial: int, color: int) -> GearStyleConfig:
	return GearStyleConfig.new(0, 0, GearStyleConfig.LACE_DEFAULT_INDEX, 0,
			GearModelRegistry.FACE_VISOR, hair, facial, color)


func _mat(piece: SkaterHeadPieces.Piece) -> StandardMaterial3D:
	return _skater.head_piece(piece).material_override as StandardMaterial3D


func test_a_pick_rides_the_helmet_bone() -> void:
	_skater.set_gear_style(_look(HairStyleRegistry.HAIR_MULLET, HairStyleRegistry.FACIAL_BEARD, 2))
	var scalp: MeshInstance3D = _skater.head_piece(SkaterHeadPieces.Piece.SCALP)
	assert_eq(scalp.mesh, SkaterHairMesh.shared_hair(HairStyleRegistry.HAIR_MULLET))
	assert_eq(_skater.head_piece(SkaterHeadPieces.Piece.FACIAL_HAIR).mesh,
			SkaterHairMesh.shared_facial_hair(HairStyleRegistry.FACIAL_BEARD))
	var attach: BoneAttachment3D = scalp.get_parent() as BoneAttachment3D
	assert_not_null(attach, "the hair hangs off a bone attachment")
	assert_eq(attach.bone_idx, SkaterMeshBuilder.UpperBone.HELMET, "on the helmet bone")
	assert_eq(_mat(SkaterHeadPieces.Piece.SCALP).albedo_color, HairStyleRegistry.color_for(2),
			"painted the picked colour")


func test_a_bare_pick_draws_nothing() -> void:
	_skater.set_gear_style(_look(HairStyleRegistry.HAIR_MEDIUM, HairStyleRegistry.FACIAL_GOATEE, 0))
	_skater.set_gear_style(_look(HairStyleRegistry.HAIR_BALD, HairStyleRegistry.FACIAL_NONE, 0))
	assert_null(_skater.head_piece(SkaterHeadPieces.Piece.SCALP).mesh, "bald")
	assert_null(_skater.head_piece(SkaterHeadPieces.Piece.FACIAL_HAIR).mesh, "no facial hair")
	assert_not_null(_skater.head_piece(SkaterHeadPieces.Piece.HEAD).mesh,
			"a bald head is still a head")


func test_the_ghost_fade_reaches_the_hair_and_gives_it_back() -> void:
	_skater.set_gear_style(_look(HairStyleRegistry.HAIR_SHORT, HairStyleRegistry.FACIAL_STUBBLE, 1))
	_skater.set_ghost(true)
	assert_almost_eq(_mat(SkaterHeadPieces.Piece.SCALP).albedo_color.a, 0.3, 0.001,
			"the scalp fades with the body")
	assert_lt(_mat(SkaterHeadPieces.Piece.FACIAL_HAIR).albedo_color.a,
			SkaterHairMesh.STUBBLE_ALPHA, "stubble fades below its own translucency")
	_skater.set_ghost(false)
	assert_eq(_mat(SkaterHeadPieces.Piece.SCALP).transparency,
			BaseMaterial3D.TRANSPARENCY_DISABLED, "the scalp comes back opaque")
	assert_almost_eq(_mat(SkaterHeadPieces.Piece.FACIAL_HAIR).albedo_color.a,
			SkaterHairMesh.STUBBLE_ALPHA, 0.001, "stubble comes back to its design alpha")
	assert_lt(_mat(SkaterHeadPieces.Piece.FACE_GEAR).albedo_color.a, 1.0,
			"and the visor to its own")


func test_a_face_pick_rebuilds_the_head_and_the_beard_cut_for_it() -> void:
	_skater.set_gear_style(_look(HairStyleRegistry.HAIR_BALD, HairStyleRegistry.FACIAL_BEARD, 3))
	var face := FaceConfig.new()
	face.shape = FaceStyleRegistry.Shape.HEAVY
	face.mouth = FaceStyleRegistry.Mouth.GRIN
	face.skin_tone = 4
	_skater.set_face(face.to_code())
	assert_eq(_skater.head_piece(SkaterHeadPieces.Piece.HEAD).mesh,
			SkaterFaceMesh.shared_head(face, 3, true))
	assert_eq(_skater.head_piece(SkaterHeadPieces.Piece.FACIAL_HAIR).mesh,
			SkaterHairMesh.shared_facial_hair(HairStyleRegistry.FACIAL_BEARD,
			FaceStyleRegistry.Shape.HEAVY, true))
	assert_eq(_skater.upper_surface_material(SkaterMeshBuilder.UpperSurface.HELMET_SKIN)
			.albedo_color, SkinToneRegistry.color_for(4), "the neck is the face's tone")
