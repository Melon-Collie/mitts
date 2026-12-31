class_name PlayerLook
extends RefCounted

# Everything a player looks like, apart from the team kit: the lettering, the
# hand they shoot, the build, and the cosmetic picks. The lobby carries one per
# seated player so its skaters are the players; a bot's comes from its
# identity card, the same way its skater's does when it spawns.

var player_name: String = ""
var jersey_number: int = 0
var is_left_handed: bool = false
var attributes: PlayerAttributes = PlayerAttributes.neutral()
# Packed FaceConfig: the skin tone and the features.
var face_code: int = FaceConfig.DEFAULT_CODE
var tape_code: int = StickTapeConfig.DEFAULT_CODE
var gear_style_code: int = GearStyleConfig.DEFAULT_CODE
# Titles id worn, "" for none. A bot's look never carries one.
var title_id: String = ""
# The packed FigurePoses picks.
var pose_code: int = FigurePoses.DEFAULT_CODE


# A bot's look from its identity card (BotIdentityRegistry.normalize_entry's
# keys). An empty card falls back to "Bot N" in 80+N, alternating hands by slot.
# Unpinned face, tape and gear derive from the name, so a hand-rolled roster
# still shows variety and each bot keeps its look across sessions; the
# from_code round-trips coerce a forged card onto a legal look.
static func for_bot(identity: Dictionary, bot_id: int, team_slot: int) -> PlayerLook:
	var look := PlayerLook.new()
	look.is_left_handed = identity.get("is_left_handed", team_slot % 2 == 1)
	look.player_name = identity.get("name", "Bot %d" % (bot_id + 1))
	look.jersey_number = identity.get("number", 80 + bot_id)
	look.attributes = PlayerAttributes.neutral() if identity.is_empty() \
			else PlayerAttributes.from_dict(identity)
	look.face_code = FaceConfig.coerce(int(identity.get("face_code",
			BotIdentityRegistry.fallback_face_code(look.player_name))))
	look.tape_code = StickTapeConfig.from_code(int(identity.get("tape_code",
			BotIdentityRegistry.fallback_tape_code(look.player_name)))).to_code()
	look.gear_style_code = GearStyleConfig.from_code(int(identity.get("gear_style_code",
			BotIdentityRegistry.fallback_gear_style_code(look.player_name)))).to_code()
	look.pose_code = FigurePoses.coerce(int(identity.get("pose_code",
			FigurePoses.fallback_code(look.player_name))))
	return look


# Equal for two looks a figure is drawn the same from: the title and the poses
# are not worn.
func figure_key() -> String:
	return "%s#%d%s:%s:%d:%d:%d" % [player_name, jersey_number,
			"L" if is_left_handed else "R", str(attributes.to_dict()),
			face_code, tape_code, gear_style_code]


# Every number in the look, as an edit made in a party is sent; the name and the
# title travel beside it.
func picks() -> PackedInt32Array:
	return PackedInt32Array([jersey_number, int(is_left_handed), attributes.height,
			attributes.weight, attributes.profile, attributes.curve, attributes.flex,
			attributes.length, face_code, tape_code, gear_style_code, pose_code])


# Null for a set of picks that is not one; anything out of range is coerced.
static func from_picks(name: String, title: String, sent: PackedInt32Array) -> PlayerLook:
	var look := PlayerLook.new()
	if sent.size() != look.picks().size():
		return null
	look.player_name = name
	look.title_id = Titles.coerce(title)
	look.jersey_number = clampi(sent[0], 0, 99)
	look.is_left_handed = sent[1] != 0
	look.attributes = PlayerAttributes.new(sent[2], sent[3], sent[4], sent[5], sent[6], sent[7])
	look.face_code = FaceConfig.coerce(sent[8])
	look.tape_code = StickTapeConfig.from_code(sent[9]).to_code()
	look.gear_style_code = GearStyleConfig.from_code(sent[10]).to_code()
	look.pose_code = FigurePoses.coerce(sent[11])
	return look


# The build and cosmetics, as a lobby roster entry carries them after the
# name, hand and number it already had.
func cosmetics_to_wire() -> Array:
	return [attributes.to_dict(), face_code, tape_code, gear_style_code, title_id, pose_code]


# Reads cosmetics_to_wire's fields starting at `at`; anything missing or
# malformed stays at the default look.
func cosmetics_from_wire(entry: Array, at: int) -> void:
	if entry.size() <= at + 3:
		return
	if entry[at] is Dictionary:
		attributes = PlayerAttributes.from_dict(entry[at])
	face_code = FaceConfig.coerce(int(entry[at + 1]))
	tape_code = StickTapeConfig.from_code(int(entry[at + 2])).to_code()
	gear_style_code = GearStyleConfig.from_code(int(entry[at + 3])).to_code()
	if entry.size() > at + 4 and entry[at + 4] is String:
		title_id = Titles.coerce(String(entry[at + 4]))
	if entry.size() > at + 5:
		pose_code = FigurePoses.coerce(int(entry[at + 5]))
