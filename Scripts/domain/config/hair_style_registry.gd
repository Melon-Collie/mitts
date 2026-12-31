class_name HairStyleRegistry
extends RefCounted

# Hair, facial hair and hair colour: three fixed-look lists, picked on the
# player screen beside the skin. Indices ride the packed GearStyleConfig
# code, so like every wire table here rows are APPEND-ONLY and index 0 is what
# an untouched player wears — short dark-brown hair, no facial hair. Cosmetic
# only: nothing gameplay reads them.
#
# Every style is a whole head of hair, but the helmet covers the crown, so on
# the ice a style mostly reads by what shows under its rim: a short cut is a
# nape and sideburns, medium covers the ears and the top of the neck, a shag or
# a mullet spills out over the collar, a flow wings out past it, and a ponytail,
# locs and braids hang from it.
#
# A style is retired rather than removed: its index stays (a saved or sent code
# still names it), it leaves the picker and the bots' rolls, and whoever wore it
# is drawn in its stand-in from _RETIRED_HAIR.

const HAIR_SHORT: int = 0
const HAIR_MEDIUM: int = 1
const HAIR_LONG: int = 2  # retired
const HAIR_BALD: int = 3
const HAIR_MULLET: int = 4
const HAIR_BUZZ: int = 5
const HAIR_SHAGGY: int = 6
const HAIR_FLOW: int = 7
const HAIR_PONYTAIL: int = 8
const HAIR_CURLY: int = 9
const HAIR_LOCS: int = 10
const HAIR_BRAIDS: int = 11

const HAIR_NAME_KEYS: Array[StringName] = [
	&"HAIR_STYLE_SHORT",
	&"HAIR_STYLE_MEDIUM",
	&"HAIR_STYLE_LONG",
	&"HAIR_STYLE_BALD",
	&"HAIR_STYLE_MULLET",
	&"HAIR_STYLE_BUZZ",
	&"HAIR_STYLE_SHAGGY",
	&"HAIR_STYLE_FLOW",
	&"HAIR_STYLE_PONYTAIL",
	&"HAIR_STYLE_CURLY",
	&"HAIR_STYLE_LOCS",
	&"HAIR_STYLE_BRAIDS",
]

const FACIAL_NONE: int = 0
const FACIAL_STUBBLE: int = 1
const FACIAL_MUSTACHE: int = 2
const FACIAL_GOATEE: int = 3
const FACIAL_BEARD: int = 4
const FACIAL_HORSESHOE: int = 5
const FACIAL_LONG_BEARD: int = 6
const FACIAL_SOUL_PATCH: int = 7
const FACIAL_CHIN_STRAP: int = 8
const FACIAL_CHOPS: int = 9
const FACIAL_HANDLEBAR: int = 10

const FACIAL_NAME_KEYS: Array[StringName] = [
	&"FACIAL_HAIR_NONE",
	&"FACIAL_HAIR_STUBBLE",
	&"FACIAL_HAIR_MUSTACHE",
	&"FACIAL_HAIR_GOATEE",
	&"FACIAL_HAIR_BEARD",
	&"FACIAL_HAIR_HORSESHOE",
	&"FACIAL_HAIR_LONG_BEARD",
	&"FACIAL_HAIR_SOUL_PATCH",
	&"FACIAL_HAIR_CHIN_STRAP",
	&"FACIAL_HAIR_CHOPS",
	&"FACIAL_HAIR_HANDLEBAR",
]

const _RETIRED_HAIR: Dictionary[int, int] = {
	HAIR_LONG: HAIR_SHAGGY,
}

const COLOR_NAME_KEYS: Array[StringName] = [
	&"HAIR_COLOR_DARK_BROWN",
	&"HAIR_COLOR_BLACK",
	&"HAIR_COLOR_BROWN",
	&"HAIR_COLOR_LIGHT_BROWN",
	&"HAIR_COLOR_BLONDE",
	&"HAIR_COLOR_RED",
	&"HAIR_COLOR_GREY",
	&"HAIR_COLOR_WHITE",
	&"HAIR_COLOR_AUBURN",
	&"HAIR_COLOR_STRAWBERRY",
	&"HAIR_COLOR_SANDY",
	&"HAIR_COLOR_PLATINUM",
	&"HAIR_COLOR_DYED_BLUE",
	&"HAIR_COLOR_DYED_GREEN",
	&"HAIR_COLOR_DYED_PINK",
	&"HAIR_COLOR_DYED_PURPLE",
]

# Index-aligned with COLOR_NAME_KEYS; it colours the hair, beard and brows.
# Black is lifted off true black so the faceted shading still reads under the
# rink's light.
const COLORS: Array[Color] = [
	Color(0.20, 0.13, 0.09),
	Color(0.07, 0.06, 0.06),
	Color(0.33, 0.21, 0.12),
	Color(0.52, 0.37, 0.22),
	Color(0.82, 0.68, 0.42),
	Color(0.62, 0.27, 0.13),
	Color(0.55, 0.54, 0.52),
	Color(0.88, 0.87, 0.84),
	Color(0.40, 0.16, 0.10),
	Color(0.80, 0.48, 0.28),
	Color(0.66, 0.52, 0.32),
	Color(0.93, 0.86, 0.68),
	Color(0.14, 0.34, 0.74),
	Color(0.18, 0.56, 0.26),
	Color(0.88, 0.36, 0.60),
	Color(0.44, 0.22, 0.62),
]
# The rows before this are colours hair grows in; the rest are dyes.
const NATURAL_COLOR_COUNT: int = 12


static func hair_count() -> int:
	return HAIR_NAME_KEYS.size()


static func facial_count() -> int:
	return FACIAL_NAME_KEYS.size()


static func color_count() -> int:
	return COLORS.size()


static func is_valid_hair(style: int) -> bool:
	return style >= 0 and style < HAIR_NAME_KEYS.size()


static func is_retired_hair(style: int) -> bool:
	return _RETIRED_HAIR.has(style)


# The style a valid index is drawn as: itself, or a retired one's stand-in.
static func worn_hair(style: int) -> int:
	return _RETIRED_HAIR.get(style, style)


# Every style the picker offers, in index order. Allocates; menus only.
static func pickable_hair() -> Array[int]:
	var out: Array[int] = []
	for style: int in HAIR_NAME_KEYS.size():
		if not is_retired_hair(style):
			out.append(style)
	return out


static func is_valid_facial(style: int) -> bool:
	return style >= 0 and style < FACIAL_NAME_KEYS.size()


static func is_valid_color(index: int) -> bool:
	return index >= 0 and index < COLORS.size()


# A forged index reads the default colour, matching from_code's clamp.
static func color_for(index: int) -> Color:
	return COLORS[index] if is_valid_color(index) else COLORS[0]
