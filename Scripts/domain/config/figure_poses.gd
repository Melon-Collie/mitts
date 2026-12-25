class_name FigurePoses
## The poses a player strikes on the broadcast graphics, one picked for the
## opening lineup and one for the three stars. Pure data: CosmeticUnlocks says
## which a player may pick, FigureStance how a figure holds each.
##
## Both picks travel as one packed code, in prefs and on the wire. A code from a
## newer build, or a forged one, reads as the default in whichever pick is
## unknown. Append only: an index is saved.

enum Pose { READY, ANTHEM, HAND_ON_HIP, OVER_SHOULDER, SALUTE, FIST_PUMP, OVERHEAD, ARMS_WIDE }

const NAME_KEYS: Array[StringName] = [
	&"POSE_READY", &"POSE_ANTHEM", &"POSE_HAND_ON_HIP", &"POSE_OVER_SHOULDER",
	&"POSE_SALUTE", &"POSE_FIST_PUMP", &"POSE_OVERHEAD", &"POSE_ARMS_WIDE",
]

# The poses narrow and low enough for five players abreast in one panel. The
# podium takes any of them.
const LINEUP: Array[int] = [
	Pose.READY, Pose.ANTHEM, Pose.HAND_ON_HIP, Pose.OVER_SHOULDER,
]

const DEFAULT_LINEUP: int = Pose.READY
const DEFAULT_STAR: int = Pose.SALUTE
const _FIELD_BITS: int = 5
const _FIELD_MASK: int = (1 << _FIELD_BITS) - 1
const DEFAULT_CODE: int = DEFAULT_LINEUP | (DEFAULT_STAR << _FIELD_BITS)


static func count() -> int:
	return NAME_KEYS.size()


static func pack(lineup: int, star: int) -> int:
	return _lineup_or_default(lineup) | (_star_or_default(star) << _FIELD_BITS)


static func lineup_of(code: int) -> int:
	return _lineup_or_default(code & _FIELD_MASK)


static func star_of(code: int) -> int:
	return _star_or_default((code >> _FIELD_BITS) & _FIELD_MASK)


static func coerce(code: int) -> int:
	return pack(lineup_of(code), star_of(code))


# A stable pair for a bot, from its name.
static func fallback_code(bot_name: String) -> int:
	var h: int = ("%s/pose" % bot_name).hash()
	return pack(LINEUP[(h >> 2) % LINEUP.size()], (h >> 7) % count())


static func _lineup_or_default(pose: int) -> int:
	return pose if LINEUP.has(pose) else DEFAULT_LINEUP


static func _star_or_default(pose: int) -> int:
	return pose if pose >= 0 and pose < count() else DEFAULT_STAR
