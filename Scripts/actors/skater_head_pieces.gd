class_name SkaterHeadPieces
extends RefCounted

# A head's pieces and what each is drawn with, for the
# rink's skater, the menus' figure and the capture tools alike: per-player meshes
# riding the helmet bone, and the fixed look each wears whatever the kit.

enum Piece { FACE_GEAR, SCALP, FACIAL_HAIR, HEAD }


# Null for a piece not worn. `bare_headed`: the helmet is off, its strap and face
# gear with it, and the hair stands up as no helmet lets it.
static func mesh(piece: Piece, face: FaceConfig, gear: GearStyleConfig,
		bare_headed: bool = false) -> ArrayMesh:
	match piece:
		Piece.HEAD:
			return SkaterFaceMesh.shared_head(face, gear.hair_color,
					SkaterHairMesh.shows_ears(gear.hair_style), not bare_headed)
		Piece.FACE_GEAR:
			return null if bare_headed else SkaterMeshBuilder.shared_face_gear(gear.helmet_face)
		Piece.SCALP:
			return SkaterHairMesh.shared_hair(gear.hair_style, bare_headed)
		Piece.FACIAL_HAIR:
			return SkaterHairMesh.shared_facial_hair(gear.facial_hair, face.shape,
					SkaterFaceMesh.is_open_mouth(face.mouth))
	return null


static func material(piece: Piece, gear: GearStyleConfig) -> StandardMaterial3D:
	match piece:
		Piece.HEAD:
			return SkaterFaceMesh.make_material()
		Piece.FACE_GEAR:
			return SkaterMeshBuilder.make_face_gear_material(gear.helmet_face)
		Piece.SCALP:
			return SkaterHairMesh.make_material(gear.hair_color,
					SkaterHairMesh.is_scalp_translucent(gear.hair_style))
	return SkaterHairMesh.make_material(gear.hair_color,
			SkaterHairMesh.is_translucent(gear.facial_hair))
