class_name SkinToneRegistry
extends RefCounted

# The skin-tone palette. Part of a player's identity next to name / number /
# handedness: PlayerPrefs stores it, the edit-player popup picks it, and the
# join/spawn wire carries it, as the lowest field of the packed FaceConfig —
# always as an INDEX into this table, never a raw color, so the wire coerces
# cleanly (clamp_index) and the save stays valid if the palette is retuned. Bots
# may set "skin" in bot_identities.json; without one they draw a stable tone from
# their name hash (BotIdentityRegistry.fallback_face_code).
#
# Warm tones (cool-shifted skin reads corpse-like under the rink's already-cool
# light). Referenced by index everywhere, so ORDER IS SAVE FORMAT — append new
# tones, never reorder; DISPLAY_ORDER is light to deep.
const TONES: Array[Color] = [
	Color(0.98, 0.84, 0.72),
	Color(0.93, 0.75, 0.60),
	Color(0.84, 0.63, 0.47),
	Color(0.66, 0.46, 0.32),
	Color(0.47, 0.31, 0.21),
	Color(0.30, 0.20, 0.14),
	Color(1.00, 0.89, 0.81),
	Color(0.88, 0.69, 0.50),
	Color(0.75, 0.54, 0.37),
	Color(0.56, 0.38, 0.26),
	Color(0.38, 0.25, 0.17),
	Color(0.23, 0.15, 0.11),
]
const DISPLAY_ORDER: Array[int] = [6, 0, 1, 7, 2, 8, 3, 9, 4, 10, 5, 11]
const DEFAULT_INDEX: int = 2


static func clamp_index(index: int) -> int:
	return clampi(index, 0, TONES.size() - 1)


static func color_for(index: int) -> Color:
	return TONES[clamp_index(index)]
