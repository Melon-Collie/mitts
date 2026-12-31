class_name FaceConfig
extends RefCounted

# A player's face: the skin tone (SkinToneRegistry) and the features
# (FaceStyleRegistry). Cosmetic only.
#
# Travels the wire, the prefs file, a replay's roster and a bot's card as one
# packed int (to_code / from_code). The tone is the lowest field and every other
# field's stock pick is zero, so a bare tone index, which is what a save or a
# replay from before faces holds, IS a valid code: that tone on the stock face.
# from_code coerces every field, so a forged code lands on a legal face.

const _FIELD_BITS: int = 5
const _FIELD_MASK: int = (1 << _FIELD_BITS) - 1
const _SHAPE_SHIFT: int = _FIELD_BITS
const _EYES_SHIFT: int = _FIELD_BITS * 2
const _EYE_COLOR_SHIFT: int = _FIELD_BITS * 3
const _BROWS_SHIFT: int = _FIELD_BITS * 4
const _NOSE_SHIFT: int = _FIELD_BITS * 5
const _MOUTH_SHIFT: int = _FIELD_BITS * 6
# One bit a FaceStyleRegistry.Mark, and the top field: it has up to bit 52, the
# last a replay's JSON header holds exactly.
const _MARKS_SHIFT: int = _FIELD_BITS * 7

const DEFAULT_CODE: int = SkinToneRegistry.DEFAULT_INDEX

var skin_tone: int = SkinToneRegistry.DEFAULT_INDEX
var shape: int = FaceStyleRegistry.Shape.OVAL
var eyes: int = FaceStyleRegistry.Eyes.ROUND
var eye_color: int = 0
var brows: int = FaceStyleRegistry.Brows.STRAIGHT
var nose: int = FaceStyleRegistry.Nose.STRAIGHT
var mouth: int = FaceStyleRegistry.Mouth.NEUTRAL
var marks: int = 0


func to_code() -> int:
	return skin_tone | (shape << _SHAPE_SHIFT) | (eyes << _EYES_SHIFT) \
			| (eye_color << _EYE_COLOR_SHIFT) | (brows << _BROWS_SHIFT) \
			| (nose << _NOSE_SHIFT) | (mouth << _MOUTH_SHIFT) | (marks << _MARKS_SHIFT)


# A negative code is no face at all, and reads as the default one.
static func from_code(code: int) -> FaceConfig:
	var f := FaceConfig.new()
	if code < 0:
		return f
	f.skin_tone = code & _FIELD_MASK
	f.shape = (code >> _SHAPE_SHIFT) & _FIELD_MASK
	f.eyes = (code >> _EYES_SHIFT) & _FIELD_MASK
	f.eye_color = (code >> _EYE_COLOR_SHIFT) & _FIELD_MASK
	f.brows = (code >> _BROWS_SHIFT) & _FIELD_MASK
	f.nose = (code >> _NOSE_SHIFT) & _FIELD_MASK
	f.mouth = (code >> _MOUTH_SHIFT) & _FIELD_MASK
	f.marks = code >> _MARKS_SHIFT
	return f.coerced()


# This face with every field legal, each on its own.
func coerced() -> FaceConfig:
	var f := FaceConfig.new()
	f.skin_tone = SkinToneRegistry.clamp_index(skin_tone)
	f.shape = _legal(shape, FaceStyleRegistry.SHAPE_NAME_KEYS)
	f.eyes = _legal(eyes, FaceStyleRegistry.EYES_NAME_KEYS)
	f.eye_color = _legal(eye_color, FaceStyleRegistry.EYE_COLOR_NAME_KEYS)
	f.brows = _legal(brows, FaceStyleRegistry.BROWS_NAME_KEYS)
	f.nose = _legal(nose, FaceStyleRegistry.NOSE_NAME_KEYS)
	f.mouth = _legal(mouth, FaceStyleRegistry.MOUTH_NAME_KEYS)
	f.marks = marks & ((1 << FaceStyleRegistry.MARK_NAME_KEYS.size()) - 1)
	return f


static func coerce(code: int) -> int:
	return from_code(code).to_code()


func has_mark(mark: FaceStyleRegistry.Mark) -> bool:
	return marks & (1 << mark) != 0


func set_mark(mark: FaceStyleRegistry.Mark, on: bool) -> void:
	marks = marks | (1 << mark) if on else marks & ~(1 << mark)


static func _legal(value: int, names: Array[StringName]) -> int:
	return value if FaceStyleRegistry.is_valid(value, names) else 0
