class_name FaceStyleRegistry
extends RefCounted

# The parts a face is put together from, picked on the player screen's HEAD tab:
# the head's shape, the eyes and their colour, the brows, the nose, the mouth,
# and a set of marks worn in any combination. Indices ride the packed FaceConfig
# code, so like every wire table here rows are APPEND-ONLY and index 0 is what an
# untouched player wears. Cosmetic only: nothing gameplay reads them. The
# geometry is SkaterHeadForm's (shape, nose) and SkaterFaceMesh's (the rest).

enum Shape { OVAL, SQUARE, ROUND, LONG, ANGULAR, HEAVY }
enum Eyes { ROUND, NARROW, HOODED, WIDE, ALMOND, DROOPY }
enum Brows { STRAIGHT, THICK, THIN, ARCHED, STERN, UNIBROW }
enum Nose { STRAIGHT, BUTTON, BROAD, LONG, HOOKED, CROOKED }
enum Mouth { NEUTRAL, SMILE, STERN, SMIRK, GRIN, GAP_GRIN, MOUTHGUARD }
# Bit positions in FaceConfig.marks.
enum Mark { FRECKLES, BLUSH, SCAR_BROW, SCAR_CHEEK, SCAR_CHIN, BLACK_EYE, EYE_BLACK, NOSE_STRIP }

const SHAPE_NAME_KEYS: Array[StringName] = [
	&"FACE_SHAPE_OVAL", &"FACE_SHAPE_SQUARE", &"FACE_SHAPE_ROUND",
	&"FACE_SHAPE_LONG", &"FACE_SHAPE_ANGULAR", &"FACE_SHAPE_HEAVY",
]
const EYES_NAME_KEYS: Array[StringName] = [
	&"FACE_EYES_ROUND", &"FACE_EYES_NARROW", &"FACE_EYES_HOODED",
	&"FACE_EYES_WIDE", &"FACE_EYES_ALMOND", &"FACE_EYES_DROOPY",
]
const BROWS_NAME_KEYS: Array[StringName] = [
	&"FACE_BROWS_STRAIGHT", &"FACE_BROWS_THICK", &"FACE_BROWS_THIN",
	&"FACE_BROWS_ARCHED", &"FACE_BROWS_STERN", &"FACE_BROWS_UNIBROW",
]
const NOSE_NAME_KEYS: Array[StringName] = [
	&"FACE_NOSE_STRAIGHT", &"FACE_NOSE_BUTTON", &"FACE_NOSE_BROAD",
	&"FACE_NOSE_LONG", &"FACE_NOSE_HOOKED", &"FACE_NOSE_CROOKED",
]
const MOUTH_NAME_KEYS: Array[StringName] = [
	&"FACE_MOUTH_NEUTRAL", &"FACE_MOUTH_SMILE", &"FACE_MOUTH_STERN",
	&"FACE_MOUTH_SMIRK", &"FACE_MOUTH_GRIN", &"FACE_MOUTH_GAP_GRIN",
	&"FACE_MOUTH_MOUTHGUARD",
]
const MARK_NAME_KEYS: Array[StringName] = [
	&"FACE_MARK_FRECKLES", &"FACE_MARK_BLUSH", &"FACE_MARK_SCAR_BROW",
	&"FACE_MARK_SCAR_CHEEK", &"FACE_MARK_SCAR_CHIN", &"FACE_MARK_BLACK_EYE",
	&"FACE_MARK_EYE_BLACK", &"FACE_MARK_NOSE_STRIP",
]
const EYE_COLOR_NAME_KEYS: Array[StringName] = [
	&"EYE_COLOR_BROWN", &"EYE_COLOR_DARK_BROWN", &"EYE_COLOR_HAZEL",
	&"EYE_COLOR_GREEN", &"EYE_COLOR_BLUE", &"EYE_COLOR_GREY",
]
# Index-aligned with EYE_COLOR_NAME_KEYS. Brighter than life: an iris is a few
# pixels across under a helmet's shade.
const EYE_COLORS: Array[Color] = [
	Color(0.42, 0.25, 0.12),
	Color(0.22, 0.13, 0.08),
	Color(0.55, 0.42, 0.18),
	Color(0.28, 0.52, 0.30),
	Color(0.25, 0.50, 0.78),
	Color(0.50, 0.57, 0.62),
]


static func is_valid(index: int, names: Array[StringName]) -> bool:
	return index >= 0 and index < names.size()


# A forged index reads the default, matching FaceConfig's clamp.
static func eye_color(index: int) -> Color:
	return EYE_COLORS[index] if is_valid(index, EYE_COLOR_NAME_KEYS) else EYE_COLORS[0]
