class_name BotIdentityRegistry

# Loads the curated list of bot identities used when spawning AI players.
# Load order: user://bot_identities.json (player's editable roster) →
#             res://data/bot_identities.json (bundled roster) →
#             empty list (bots fall back to generic "Bot N" / 80+id / slot-based handedness).
#
# Editable rosters are a feature: a host can craft their own bots — custom
# names, numbers, handedness, and attribute archetypes — by dropping a
# user://bot_identities.json next to their save. Bots are host-authoritative
# online: only the host reads this file (pick_for_slot is gated behind
# NetworkManager.send_bot_slot's is_host check), and the chosen attributes are
# replicated to clients through notify_bot_slot, spawn_remote_skater, and
# sync_existing_players. Clients never consult their own copy, so the host's
# roster is exactly what the whole lobby plays against — no divergence.
#
# Builds are COERCED on load (normalize_entry → the PlayerAttributes
# constructor): v4 axes are all lateral, so there is no legal shape to enforce —
# an out-of-range height/weight/gear value clamps to the nearest legal body
# (weight into the height's BMI band), so a typo neither crashes the game nor
# fields an impossible frame. A super-bot is unrepresentable by construction.
#
# JSON schema (attributes v4, body + gear). Height is inches (67..80 =
# 5'7"..6'8"); weight is lbs inside the height's band (omit for the height's neutral frame);
# gear slots are 0/1/2 with 1 = balanced (profile: 0 agility / 2 power;
# curve: 0 closed / 2 open; flex: 0 whippy / 2 stiff; length: 0 short / 2 long):
#   {
#     "identities": [
#       { "name": "Wayne Gretzky", "number": 99, "is_left_handed": false,
#         "height": 72, "weight": 185, "curve": 2, "position": "C" },
#       ...
#     ]
#   }
#
# Optional cosmetic fields give a card a signature look (all integer indices):
#   tape job — "tape_blade" / "tape_knob" (TapeColorRegistry: 0 team, 1 white,
#     2 black, 3.. the flair colors), "tape_span" (StickTapeConfig.Span),
#     "knob_style" (StickTapeConfig.KnobStyle);
#   gear     — "skate_model" / "glove_model" (GearModelRegistry),
#     "lace_color" (TapeColorRegistry), "stick_model" (StickModelRegistry pattern, in its default colours),
#     "helmet_face" (GearModelRegistry FACE_*: 0 bare / 1 visor / 2 cage /
#     3 fishbowl), "jersey_tuck" (TUCK_*: 0 loose / 1 left / 2 right / 3 full),
#     "skate_tongue" (TONGUE_*: 0 standard / 1 flopped / 2 tucked),
#     "helmet_model" (HELMET_*: 0 classic / 1 vented / 2 retro; unlike the rest
#     of its group, still rolled from the name when only the others are pinned);
#   hair     — "hair_style" (HairStyleRegistry HAIR_*: 0 short / 1 medium /
#     3 bald / 4 mullet / 5 buzz / 6 shaggy; 2, the retired long, is worn as
#     shaggy), "facial_hair" (FACIAL_*: 0 none / 1 stubble / 2 mustache /
#     3 goatee / 4 full beard / 5 horseshoe / 6 long beard), "hair_color"
#     (COLORS index);
#   face     — "skin" (SkinToneRegistry), "face_shape", "eyes", "eye_color",
#     "brows", "nose", "mouth" (FaceStyleRegistry's enums in order), "face_marks"
#     (its Mark bits, summed). Each of these stands alone, not as a group.
# Pinning ANY field of a group claims the whole group (unpinned fields sit at
# the stock defaults); a card that pins no field of a group draws a stable
# fallback look from its name hash instead (see the fallback tables below), so
# hand-rolled user rosters get variety without authoring. Gear and hair share
# the packed gear code but are separate groups: a card that dresses its bot in
# a visor still gets a rolled haircut.
#
# Two casting fields: "team" is the club the player skates for, by its name in
# team_colors.json (none: he may turn up for anybody whose own roster has no
# player for the spot), and "threes" says he is one of his club's three in 3v3.
#
# Fields are optional; missing values default to the neutral build.
#
# "goalies" is a second list, one goalie a club: { "team": "Lemon", "name":
# "Nylund", "number": 30 }. An edited roster need only list the ones it changes;
# a club it leaves out, or a field, is the bundled file's.
# His face, beard and hair colour are his name's, as an unpinned card's are.
#
# A well-formed file with zero entries is valid — the caller treats an empty
# pool as "use the built-in deterministic defaults".

const USER_JSON_PATH: String = "user://bot_identities.json"
const RES_JSON_PATH:  String = "res://data/bot_identities.json"

const _TAPE_KEYS: Array[String] = ["tape_blade", "tape_span", "tape_knob", "knob_style"]
const _GEAR_KEYS: Array[String] = ["skate_model", "glove_model", "lace_color",
		"stick_model", "helmet_face", "jersey_tuck", "skate_tongue",
		"helmet_model"]
const _FACE_KEYS: Array[String] = ["skin", "face_shape", "eyes", "eye_color", "brows",
		"nose", "mouth", "face_marks"]
const _HAIR_KEYS: Array[String] = ["hair_style", "facial_hair", "hair_color"]

# TapeColorRegistry indices the fallback tables reach for by name (same local-
# constant convention as GearStyleConfig — these are wire values, not lookups).
const _TAPE_WHITE: int = 1
const _TAPE_BLACK: int = 2
const _LACE_YELLOW: int = 5

# ── Fallback looks for cards that don't pin cosmetics ────────────────────────
# Weighted pick tables, one slice of the name hash per field — the same seam
# spawn_bot uses for an unpinned skin tone — so a bot keeps its look across
# sessions and any roster shows variety without authoring. Weights lean on the
# common real-rink looks (black or white tape, stock boots, the house stick);
# the loud statements (colored tape, a bare blade, the wood stick) are left to
# curated cards so a hash never dresses a bot in a clown suit.
const _FB_BLADE_TAPE: Array[int] = [_TAPE_BLACK, _TAPE_BLACK, _TAPE_BLACK, _TAPE_WHITE,
		_TAPE_WHITE, _TAPE_WHITE, TapeColorRegistry.TEAM_INDEX, _TAPE_BLACK]
const _FB_TAPE_SPAN: Array[int] = [StickTapeConfig.Span.HEEL_TO_MID, StickTapeConfig.Span.FULL,
		StickTapeConfig.Span.MID, StickTapeConfig.Span.HEEL_TO_MID, StickTapeConfig.Span.FULL,
		StickTapeConfig.Span.TOE, StickTapeConfig.Span.MID_TO_TOE, StickTapeConfig.Span.MID]
const _FB_KNOB_TAPE: Array[int] = [_TAPE_WHITE, _TAPE_WHITE, _TAPE_BLACK,
		TapeColorRegistry.TEAM_INDEX, _TAPE_WHITE, _TAPE_BLACK, _TAPE_WHITE,
		TapeColorRegistry.TEAM_INDEX]
const _FB_KNOB_STYLE: Array[int] = [StickTapeConfig.KnobStyle.KNOB, StickTapeConfig.KnobStyle.KNOB,
		StickTapeConfig.KnobStyle.KNOB, StickTapeConfig.KnobStyle.CANDY_CANE,
		StickTapeConfig.KnobStyle.KNOB, StickTapeConfig.KnobStyle.KNOB,
		StickTapeConfig.KnobStyle.FULL, StickTapeConfig.KnobStyle.KNOB]
const _FB_SKATE: Array[int] = [GearModelRegistry.SKATE_BLACKOUT, GearModelRegistry.SKATE_TEAM,
		GearModelRegistry.SKATE_BLACKOUT, GearModelRegistry.SKATE_RETRO,
		GearModelRegistry.SKATE_TEAM, GearModelRegistry.SKATE_TWO_TONE,
		GearModelRegistry.SKATE_PRO, GearModelRegistry.SKATE_BLACKOUT]
const _FB_GLOVE: Array[int] = [GearModelRegistry.GLOVE_TEAM, GearModelRegistry.GLOVE_PRO,
		GearModelRegistry.GLOVE_CONTRAST, GearModelRegistry.GLOVE_TEAM,
		GearModelRegistry.GLOVE_VINTAGE, GearModelRegistry.GLOVE_TWO_TONE,
		GearModelRegistry.GLOVE_TRICOLOR, GearModelRegistry.GLOVE_TEAM]
const _FB_LACES: Array[int] = [_TAPE_WHITE, _TAPE_WHITE, _TAPE_WHITE, _TAPE_BLACK,
		_TAPE_WHITE, _LACE_YELLOW, _TAPE_BLACK, _TAPE_WHITE]
const _FB_STICK: Array[int] = [StickModelRegistry.PATTERN_SOLID, StickModelRegistry.PATTERN_KICK,
		StickModelRegistry.PATTERN_BLOCK, StickModelRegistry.PATTERN_SOLID,
		StickModelRegistry.PATTERN_SPLIT, StickModelRegistry.PATTERN_SOLID,
		StickModelRegistry.PATTERN_KICK, StickModelRegistry.PATTERN_SOLID]
# Visor-heavy like a real pro lineup, with bare heads for the old-school and
# the occasional cage or fishbowl for flavor.
const _FB_FACE: Array[int] = [GearModelRegistry.FACE_VISOR, GearModelRegistry.FACE_VISOR,
		GearModelRegistry.FACE_NONE, GearModelRegistry.FACE_VISOR,
		GearModelRegistry.FACE_CAGE, GearModelRegistry.FACE_VISOR,
		GearModelRegistry.FACE_FISHBOWL, GearModelRegistry.FACE_NONE]
# Short, medium and buzzed cuts dominate, with the odd long cut and
# shaved head. Beards run common, as they do in a dressing room; colours
# lean dark, so a hash rarely lands on a combination that reads as a costume.
const _FB_HAIR: Array[int] = [HairStyleRegistry.HAIR_SHORT, HairStyleRegistry.HAIR_MEDIUM,
		HairStyleRegistry.HAIR_SHORT, HairStyleRegistry.HAIR_SHAGGY,
		HairStyleRegistry.HAIR_MEDIUM, HairStyleRegistry.HAIR_BUZZ,
		HairStyleRegistry.HAIR_FLOW, HairStyleRegistry.HAIR_MULLET,
		HairStyleRegistry.HAIR_BALD, HairStyleRegistry.HAIR_MEDIUM,
		HairStyleRegistry.HAIR_BUZZ, HairStyleRegistry.HAIR_SHAGGY,
		HairStyleRegistry.HAIR_CURLY, HairStyleRegistry.HAIR_LOCS,
		HairStyleRegistry.HAIR_PONYTAIL, HairStyleRegistry.HAIR_BRAIDS]
# The tones and the stern-to-cheerful mouths a hash draws from. The tones are the
# registry's first six, by index: growing the count re-tones every bot.
const _FB_TONE_COUNT: int = 6
const _FB_MOUTH: Array[int] = [FaceStyleRegistry.Mouth.NEUTRAL, FaceStyleRegistry.Mouth.STERN,
		FaceStyleRegistry.Mouth.NEUTRAL, FaceStyleRegistry.Mouth.SMILE,
		FaceStyleRegistry.Mouth.STERN, FaceStyleRegistry.Mouth.MOUTHGUARD,
		FaceStyleRegistry.Mouth.NEUTRAL, FaceStyleRegistry.Mouth.SMIRK,
		FaceStyleRegistry.Mouth.GAP_GRIN, FaceStyleRegistry.Mouth.GRIN]
# Most faces are unmarked; -1 is none.
const _FB_MARK: Array[int] = [-1, -1, FaceStyleRegistry.Mark.FRECKLES, -1,
		FaceStyleRegistry.Mark.SCAR_CHEEK, -1, FaceStyleRegistry.Mark.EYE_BLACK, -1,
		FaceStyleRegistry.Mark.BLUSH, -1, FaceStyleRegistry.Mark.SCAR_BROW,
		FaceStyleRegistry.Mark.SCAR_CHIN, -1, FaceStyleRegistry.Mark.NOSE_STRIP]
const _FB_FACIAL: Array[int] = [HairStyleRegistry.FACIAL_NONE, HairStyleRegistry.FACIAL_STUBBLE,
		HairStyleRegistry.FACIAL_BEARD, HairStyleRegistry.FACIAL_NONE,
		HairStyleRegistry.FACIAL_GOATEE, HairStyleRegistry.FACIAL_STUBBLE,
		HairStyleRegistry.FACIAL_HORSESHOE, HairStyleRegistry.FACIAL_MUSTACHE,
		HairStyleRegistry.FACIAL_NONE, HairStyleRegistry.FACIAL_LONG_BEARD,
		HairStyleRegistry.FACIAL_SOUL_PATCH, HairStyleRegistry.FACIAL_STUBBLE,
		HairStyleRegistry.FACIAL_CHIN_STRAP, HairStyleRegistry.FACIAL_CHOPS,
		HairStyleRegistry.FACIAL_HANDLEBAR, HairStyleRegistry.FACIAL_NONE]
# HairStyleRegistry.COLORS indices: dark brown, black, brown, light brown,
# blonde, red. Grey and white are left to curated veterans.
const _FB_HAIR_COLOR: Array[int] = [0, 1, 2, 0, 3, 1, 4, 0, 2, 5, 0, 1]
# Most of a bench wears the sweater loose; the odd skater tucks a back corner
# on one side, or the whole tail.
const _FB_TUCK: Array[int] = [GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_NONE,
		GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_RIGHT,
		GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_NONE,
		GearModelRegistry.TUCK_LEFT, GearModelRegistry.TUCK_NONE,
		GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_FULL]
# Most of a bench wears its tongues standard; about one in four flops them over
# the laces, and the odd one tucks them.
const _FB_TONGUE: Array[int] = [GearModelRegistry.TONGUE_STANDARD,
		GearModelRegistry.TONGUE_STANDARD, GearModelRegistry.TONGUE_FLOPPED,
		GearModelRegistry.TONGUE_STANDARD, GearModelRegistry.TONGUE_TUCKED,
		GearModelRegistry.TONGUE_STANDARD, GearModelRegistry.TONGUE_FLOPPED,
		GearModelRegistry.TONGUE_STANDARD]
# Most of the league wears the modern vented shell; the retro one is a quirk.
const _FB_HELMET: Array[int] = [GearModelRegistry.HELMET_VENTED,
		GearModelRegistry.HELMET_CLASSIC, GearModelRegistry.HELMET_VENTED,
		GearModelRegistry.HELMET_CLASSIC, GearModelRegistry.HELMET_VENTED,
		GearModelRegistry.HELMET_RETRO, GearModelRegistry.HELMET_CLASSIC]

# The goalie of a club neither file has one for.
const GENERIC_GOALIE: Dictionary = {"name": "Goalie", "number": 30}

static var _identities: Array[Dictionary] = []
# Club name -> { name, number }.
static var _goalies: Dictionary[String, Dictionary] = {}
static var _loaded: bool = false
# The file the roster came from; empty when neither loaded.
static var _loaded_path: String = ""


static func ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_goalies = goalies_in(JSON.parse_string(FileAccess.get_file_as_string(RES_JSON_PATH)))
	for path: String in [USER_JSON_PATH, RES_JSON_PATH]:
		if _try_load_from(path):
			return


static func get_all() -> Array[Dictionary]:
	ensure_loaded()
	return _identities.duplicate()


# `club`'s own player for lineup slot `slot`; empty when the roster has none. In
# 3v3 a side of the ice is its winger or its defenseman, whichever plays threes
# (the left winger and the right defenseman when no card says).
static func club_player(club: String, slot: int, team_size: int) -> Dictionary:
	ensure_loaded()
	var spots: Array[String] = [PlayerRules.position_name(slot)]
	var by_threes: bool = team_size < 5 and slot > 0
	if by_threes and slot == 1:
		spots = ["LW", "LD"]
	elif by_threes:
		spots = ["RD", "RW"]
	var found: Dictionary = {}
	for spot: String in spots:
		for entry: Dictionary in _identities:
			if club.is_empty() or entry.team != club or entry.position != spot:
				continue
			if not by_threes or entry.threes:
				return entry
			if found.is_empty():
				found = entry
	return found


# `club`'s goalie: { name, number }.
static func club_goalie(club: String) -> Dictionary:
	ensure_loaded()
	return _goalies.get(club, GENERIC_GOALIE)


# The goalies of parsed roster JSON by club, over `shipped`'s.
static func goalies_in(data: Variant,
		shipped: Dictionary[String, Dictionary] = {}) -> Dictionary[String, Dictionary]:
	var found: Dictionary[String, Dictionary] = shipped.duplicate()
	if not data is Dictionary or not (data as Dictionary).get("goalies") is Array:
		return found
	for raw: Variant in (data as Dictionary)["goalies"]:
		if not raw is Dictionary:
			continue
		var club: String = String((raw as Dictionary).get("team", ""))
		if not club.is_empty():
			found[club] = normalize_goalie(raw as Dictionary, found.get(club, GENERIC_GOALIE))
	return found


# One goalie from JSON or the wire, a field that is missing or blank taken from
# `otherwise`.
static func normalize_goalie(raw: Dictionary, otherwise: Dictionary) -> Dictionary:
	var goalie_name: String = str(raw.get("name", "")).strip_edges()
	return {
		"name": goalie_name if not goalie_name.is_empty() else String(otherwise.name),
		"number": clampi(int(raw.get("number", otherwise.number)), 0, 99),
	}


# The peer id a goalie goes by where players are told apart by one: he has no
# real one, and no player's is negative.
static func goalie_peer_id(team_id: int) -> int:
	return -(team_id + 1)


# Whether the bot `identity` belongs in `club`'s lineup slot: its own player
# where it has one, else anybody who is not some other club's. A bot back from a
# match carries no team, so he is told by name.
static func suits(identity: Dictionary, club: String, slot: int, team_size: int) -> bool:
	if identity.is_empty():
		return false
	var own: Dictionary = club_player(club, slot, team_size)
	return identity.get("name", "") == own.name if not own.is_empty() \
			else String(identity.get("team", "")).is_empty()


# The bot for `club`'s lineup slot: its own player, else a free agent.
static func cast(club: String, slot_key: int, team_size: int,
		used_names: Array[String]) -> Dictionary:
	var own: Dictionary = club_player(club, LobbySlotKey.slot(slot_key), team_size)
	if not own.is_empty() and not used_names.has(own.name):
		return own
	var agent: Dictionary = pick_for_slot(slot_key, used_names).duplicate()
	agent["team"] = ""
	return agent


# Picks an identity for a bot slot from the whole pool, players of no club
# first. If the pool has an entry whose name is not in `used_names`, returns one at
# random so successive toggles in the same lobby don't duplicate — preferring
# identities whose `position` matches the slot's position (a defenseman
# archetype fills the LD card), falling back to any unused identity when the
# position pool is exhausted. When the whole pool is spent, returns the
# generic "Bot N" fallback derived from `slot_key` so the lobby card still
# has something concrete to display.
static func pick_for_slot(slot_key: int, used_names: Array[String]) -> Dictionary:
	ensure_loaded()
	var slot_position: String = PlayerRules.position_name(LobbySlotKey.slot(slot_key))
	var available: Array[Dictionary] = []
	var position_matches: Array[Dictionary] = []
	var free_agents: bool = _identities.any(func(e: Dictionary) -> bool:
		return e.team.is_empty() and not used_names.has(e.name))
	for entry: Dictionary in _identities:
		if used_names.has(entry.name) or (free_agents and not entry.team.is_empty()):
			continue
		available.append(entry)
		if not slot_position.is_empty() and entry.get("position", "") == slot_position:
			position_matches.append(entry)
	if not position_matches.is_empty():
		return position_matches.pick_random()
	if not available.is_empty():
		return available.pick_random()
	return fallback_identity(slot_key)


static func fallback_identity(slot_key: int) -> Dictionary:
	return {
		"name":           "Bot %d" % (slot_key + 1),
		"team":           "",
		"number":         80 + slot_key,
		"is_left_handed": LobbySlotKey.slot(slot_key) % 2 == 1,
		"position":       PlayerRules.position_name(LobbySlotKey.slot(slot_key)),
		"height":         PlayerAttributes.HEIGHT_MEDIUM,
		"weight":         int(PlayerAttributes.NEUTRAL_WEIGHT_LBS),
		"profile":        PlayerAttributes.GEAR_BALANCED,
		"curve":          PlayerAttributes.GEAR_BALANCED,
		"flex":           PlayerAttributes.GEAR_BALANCED,
		"length":         PlayerAttributes.GEAR_BALANCED,
	}


static func _try_load_from(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var text: String = file.get_as_text()
	file.close()
	var data: Variant = JSON.parse_string(text)
	if not accepts(data):
		push_error("BotIdentityRegistry: malformed JSON in %s" % path)
		return false
	for entry: Dictionary in (data as Dictionary)["identities"]:
		if String(entry.get("name", "")).is_empty():
			continue
		_identities.append(normalize_entry(entry))
	_goalies = goalies_in(data, _goalies)
	_loaded_path = path
	return true


# Whether parsed JSON is a roster the loader takes — an empty one included.
# The Options menu asks this of a player's edited copy.
static func accepts(data: Variant) -> bool:
	return data is Dictionary and (data as Dictionary).get("identities") is Array


static func loaded_path() -> String:
	ensure_loaded()
	return _loaded_path


# Turns one raw JSON entry into a canonical identity dict: routes the
# attribute keys through PlayerAttributes.from_dict and takes the COERCED
# values back — out-of-range
# height/weight/gear lands on the nearest legal body rather than being
# rejected. Extracted from _try_load_from so the rule is unit-testable
# without touching the filesystem.
static func normalize_entry(entry: Dictionary) -> Dictionary:
	var attrs := PlayerAttributes.from_dict(entry)
	# Optional casting hint: which lineup slot this identity suits (see
	# PlayerRules.POSITION_NAMES). Unknown/missing → "" (fills any slot).
	var position: String = String(entry.get("position", "")).to_upper()
	if position not in PlayerRules.POSITION_NAMES:
		position = ""
	var out: Dictionary = attrs.to_dict()
	out["name"] = entry.get("name", "")
	out["number"] = int(entry.get("number", 0))
	out["is_left_handed"] = bool(entry.get("is_left_handed", false))
	out["position"] = position
	out["team"] = String(entry.get("team", ""))
	out["threes"] = bool(entry.get("threes", false))
	# Each face field stands alone: what the card leaves out is the name's own.
	if _has_any(entry, _FACE_KEYS):
		var face: FaceConfig = FaceConfig.from_code(
				fallback_face_code(String(entry.get("name", ""))))
		face.skin_tone = int(entry.get("skin", face.skin_tone))
		face.shape = int(entry.get("face_shape", face.shape))
		face.eyes = int(entry.get("eyes", face.eyes))
		face.eye_color = int(entry.get("eye_color", face.eye_color))
		face.brows = int(entry.get("brows", face.brows))
		face.nose = int(entry.get("nose", face.nose))
		face.mouth = int(entry.get("mouth", face.mouth))
		face.marks = int(entry.get("face_marks", face.marks))
		out["face_code"] = face.coerced().to_code()
	# Optional cosmetic pins, packed through the config constructors so an
	# out-of-range pick coerces to a legal look. A group's code is written only
	# when the card pins at least one of its fields — unpinned groups let
	# spawn_bot derive the name-hash fallback look instead.
	if _has_any(entry, _TAPE_KEYS):
		out["tape_code"] = StickTapeConfig.new(
				int(entry.get("tape_blade", TapeColorRegistry.TEAM_INDEX)),
				int(entry.get("tape_span", StickTapeConfig.Span.HEEL_TO_MID)),
				int(entry.get("tape_knob", TapeColorRegistry.TEAM_INDEX)),
				int(entry.get("knob_style", StickTapeConfig.KnobStyle.KNOB))).to_code()
	var pins_gear: bool = _has_any(entry, _GEAR_KEYS)
	var pins_hair: bool = _has_any(entry, _HAIR_KEYS)
	if pins_gear or pins_hair:
		# One code carries both groups, so the one this card leaves unpinned is
		# filled from the same name-hash fallback spawn_bot would have drawn.
		# Through the constructor, which coerces each field on its own — an
		# out-of-range pin must not bleed into its neighbours in the code.
		var gear: GearStyleConfig = GearStyleConfig.from_code(
				fallback_gear_style_code(String(entry.get("name", ""))))
		if pins_gear:
			gear = GearStyleConfig.new(
					int(entry.get("skate_model", 0)),
					int(entry.get("glove_model", 0)),
					int(entry.get("lace_color", GearStyleConfig.LACE_DEFAULT_INDEX)),
					int(entry.get("stick_model", 0)),
					int(entry.get("helmet_face", GearModelRegistry.FACE_NONE)),
					gear.hair_style, gear.facial_hair, gear.hair_color,
					int(entry.get("jersey_tuck", GearModelRegistry.TUCK_NONE)),
					int(entry.get("skate_tongue", GearModelRegistry.TONGUE_STANDARD)),
					int(entry.get("helmet_model", gear.helmet_model)))
		if pins_hair:
			gear = GearStyleConfig.new(gear.skate_model, gear.glove_model, gear.lace_color,
					gear.stick_model, gear.helmet_face,
					int(entry.get("hair_style", HairStyleRegistry.HAIR_SHORT)),
					int(entry.get("facial_hair", HairStyleRegistry.FACIAL_NONE)),
					int(entry.get("hair_color", 0)), gear.jersey_tuck, gear.skate_tongue,
					gear.helmet_model)
		out["gear_style_code"] = gear.to_code()
	return out


static func _has_any(entry: Dictionary, keys: Array[String]) -> bool:
	for key: String in keys:
		if entry.has(key):
			return true
	return false


# A stable tape job for a card without tape pins. Deterministic in the name,
# so the same bot tapes the same way every session; host-resolved and
# replicated, so cross-machine hash agreement is not required.
static func fallback_tape_code(bot_name: String) -> int:
	var h: int = bot_name.hash()
	return StickTapeConfig.new(
			_FB_BLADE_TAPE[(h >> 2) % _FB_BLADE_TAPE.size()],
			_FB_TAPE_SPAN[(h >> 5) % _FB_TAPE_SPAN.size()],
			_FB_KNOB_TAPE[(h >> 8) % _FB_KNOB_TAPE.size()],
			_FB_KNOB_STYLE[(h >> 11) % _FB_KNOB_STYLE.size()]).to_code()


# Face counterpart of fallback_tape_code. The features draw from derived hashes,
# as the hair does (fallback_gear_style_code).
static func fallback_face_code(bot_name: String) -> int:
	var hs: int = ("%s/shape" % bot_name).hash()
	var hf: int = ("%s/features" % bot_name).hash()
	var face := FaceConfig.new()
	face.skin_tone = bot_name.hash() % _FB_TONE_COUNT
	face.shape = (hs >> 2) % FaceStyleRegistry.SHAPE_NAME_KEYS.size()
	face.nose = (hs >> 6) % FaceStyleRegistry.NOSE_NAME_KEYS.size()
	face.eyes = (hs >> 10) % FaceStyleRegistry.EYES_NAME_KEYS.size()
	face.eye_color = (hf >> 2) % FaceStyleRegistry.EYE_COLORS.size()
	face.brows = (hf >> 6) % FaceStyleRegistry.BROWS_NAME_KEYS.size()
	face.mouth = _FB_MOUTH[(hf >> 10) % _FB_MOUTH.size()]
	var mark: int = _FB_MARK[(hf >> 14) % _FB_MARK.size()]
	face.marks = 1 << mark if mark >= 0 else 0
	return face.to_code()


# Gear/stick/hair counterpart of fallback_tape_code; hash slices are disjoint
# from the tape ones so the two looks vary independently. The face, the hair and
# the tuck draw from DERIVED hashes rather than yet-higher slices: String.hash is
# djb2-style, so names sharing a prefix ("Bot 1".."Bot 12") only vary the low
# ~25 bits and a bit-26 slice would deal every generic bot the same face.
static func fallback_gear_style_code(bot_name: String) -> int:
	var h: int = bot_name.hash()
	var hf: int = ("%s/face" % bot_name).hash()
	var hh: int = ("%s/hair" % bot_name).hash()
	var ht: int = ("%s/tuck" % bot_name).hash()
	var hg: int = ("%s/tongue" % bot_name).hash()
	return GearStyleConfig.new(
			_FB_SKATE[(h >> 14) % _FB_SKATE.size()],
			_FB_GLOVE[(h >> 17) % _FB_GLOVE.size()],
			_FB_LACES[(h >> 20) % _FB_LACES.size()],
			_FB_STICK[(h >> 23) % _FB_STICK.size()],
			_FB_FACE[(hf >> 2) % _FB_FACE.size()],
			_FB_HAIR[(hh >> 2) % _FB_HAIR.size()],
			_FB_FACIAL[(hh >> 6) % _FB_FACIAL.size()],
			_FB_HAIR_COLOR[(hh >> 10) % _FB_HAIR_COLOR.size()],
			_FB_TUCK[(ht >> 2) % _FB_TUCK.size()],
			_FB_TONGUE[(hg >> 2) % _FB_TONGUE.size()],
			_FB_HELMET[(hg >> 6) % _FB_HELMET.size()]).to_code()
