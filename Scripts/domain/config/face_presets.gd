class_name FacePresets
extends RefCounted

# Ready-made heads for the player screen, and the random one its Randomize
# button rolls. A preset sets the features, the marks, the hair and the beard,
# and leaves the skin tone, the eye colour and the hair colour, which are the
# player's own; a roll sets all of it. Neither touches the equipment that shares
# the gear code with the hair.

const _Shape = FaceStyleRegistry.Shape
const _Eyes = FaceStyleRegistry.Eyes
const _Brows = FaceStyleRegistry.Brows
const _Nose = FaceStyleRegistry.Nose
const _Mouth = FaceStyleRegistry.Mouth
const _Mark = FaceStyleRegistry.Mark

const ALL: Array[Dictionary] = [
	{"name": &"FACE_PRESET_ROOKIE", "shape": _Shape.OVAL, "eyes": _Eyes.WIDE,
		"brows": _Brows.THIN, "nose": _Nose.BUTTON, "mouth": _Mouth.SMILE,
		"marks": 1 << _Mark.FRECKLES,
		"hair": HairStyleRegistry.HAIR_SHORT, "facial": HairStyleRegistry.FACIAL_NONE},
	{"name": &"FACE_PRESET_SNIPER", "shape": _Shape.ANGULAR, "eyes": _Eyes.NARROW,
		"brows": _Brows.ARCHED, "nose": _Nose.STRAIGHT, "mouth": _Mouth.SMIRK,
		"marks": 1 << _Mark.EYE_BLACK,
		"hair": HairStyleRegistry.HAIR_FLOW, "facial": HairStyleRegistry.FACIAL_STUBBLE},
	{"name": &"FACE_PRESET_GRINDER", "shape": _Shape.LONG, "eyes": _Eyes.HOODED,
		"brows": _Brows.STRAIGHT, "nose": _Nose.LONG, "mouth": _Mouth.MOUTHGUARD,
		"marks": (1 << _Mark.NOSE_STRIP) | (1 << _Mark.BLUSH),
		"hair": HairStyleRegistry.HAIR_MULLET, "facial": HairStyleRegistry.FACIAL_HANDLEBAR},
	{"name": &"FACE_PRESET_ENFORCER", "shape": _Shape.SQUARE, "eyes": _Eyes.NARROW,
		"brows": _Brows.STERN, "nose": _Nose.CROOKED, "mouth": _Mouth.GAP_GRIN,
		"marks": (1 << _Mark.SCAR_BROW) | (1 << _Mark.BLACK_EYE),
		"hair": HairStyleRegistry.HAIR_BUZZ, "facial": HairStyleRegistry.FACIAL_HORSESHOE},
	{"name": &"FACE_PRESET_VETERAN", "shape": _Shape.HEAVY, "eyes": _Eyes.DROOPY,
		"brows": _Brows.THICK, "nose": _Nose.BROAD, "mouth": _Mouth.NEUTRAL,
		"marks": 1 << _Mark.SCAR_CHEEK,
		"hair": HairStyleRegistry.HAIR_BALD, "facial": HairStyleRegistry.FACIAL_LONG_BEARD},
	{"name": &"FACE_PRESET_CAPTAIN", "shape": _Shape.SQUARE, "eyes": _Eyes.ALMOND,
		"brows": _Brows.THICK, "nose": _Nose.HOOKED, "mouth": _Mouth.STERN,
		"marks": 1 << _Mark.SCAR_CHIN,
		"hair": HairStyleRegistry.HAIR_MEDIUM, "facial": HairStyleRegistry.FACIAL_BEARD},
]

# How often a rolled face wears each mark, and how often its hair is dyed.
const _MARK_CHANCE: float = 0.12
const _DYED_CHANCE: float = 0.1


static func apply(preset: int, face: FaceConfig, gear: GearStyleConfig) -> void:
	if preset < 0 or preset >= ALL.size():
		return
	var row: Dictionary = ALL[preset]
	face.shape = row.shape
	face.eyes = row.eyes
	face.brows = row.brows
	face.nose = row.nose
	face.mouth = row.mouth
	face.marks = row.marks
	gear.hair_style = row.hair
	gear.facial_hair = row.facial


# The preset a face and its hair are, or -1.
static func matching(face: FaceConfig, gear: GearStyleConfig) -> int:
	for i: int in ALL.size():
		var row: Dictionary = ALL[i]
		if face.shape == row.shape and face.eyes == row.eyes and face.brows == row.brows \
				and face.nose == row.nose and face.mouth == row.mouth \
				and face.marks == row.marks and gear.hair_style == row.hair \
				and gear.facial_hair == row.facial:
			return i
	return -1


static func randomize_look(face: FaceConfig, gear: GearStyleConfig,
		rng: RandomNumberGenerator) -> void:
	face.skin_tone = rng.randi_range(0, SkinToneRegistry.TONES.size() - 1)
	face.shape = _roll(rng, FaceStyleRegistry.SHAPE_NAME_KEYS.size())
	face.eyes = _roll(rng, FaceStyleRegistry.EYES_NAME_KEYS.size())
	face.eye_color = _roll(rng, FaceStyleRegistry.EYE_COLORS.size())
	face.brows = _roll(rng, FaceStyleRegistry.BROWS_NAME_KEYS.size())
	face.nose = _roll(rng, FaceStyleRegistry.NOSE_NAME_KEYS.size())
	face.mouth = _roll(rng, FaceStyleRegistry.MOUTH_NAME_KEYS.size())
	face.marks = 0
	for mark: int in FaceStyleRegistry.MARK_NAME_KEYS.size():
		if rng.randf() < _MARK_CHANCE:
			face.marks |= 1 << mark
	var hairs: Array[int] = HairStyleRegistry.pickable_hair()
	gear.hair_style = hairs[_roll(rng, hairs.size())]
	gear.facial_hair = _roll(rng, HairStyleRegistry.facial_count())
	gear.hair_color = _roll(rng, HairStyleRegistry.NATURAL_COLOR_COUNT)
	if rng.randf() < _DYED_CHANCE:
		gear.hair_color = rng.randi_range(HairStyleRegistry.NATURAL_COLOR_COUNT,
				HairStyleRegistry.color_count() - 1)


static func _roll(rng: RandomNumberGenerator, count: int) -> int:
	return rng.randi_range(0, count - 1)
