class_name TeamTacticsRegistry

# Which systems each club plays (AITeamTactics), keyed by the club's name in
# team_colors.json. Load order: user://team_tactics.json (a player's own copy) →
# res://data/team_tactics.json. Host-authoritative, as the bots are: only the
# host's brains read it. A club the file leaves out plays the default systems.

const USER_JSON_PATH: String = "user://team_tactics.json"
const RES_JSON_PATH: String = "res://data/team_tactics.json"

static var _by_club: Dictionary[String, AITeamTactics] = {}
static var _loaded: bool = false


static func for_club(color_slot: int) -> AITeamTactics:
	_ensure_loaded()
	return _by_club.get(TeamColorRegistry.get_preset_name(color_slot), AITeamTactics.standard)


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	for path: String in [USER_JSON_PATH, RES_JSON_PATH]:
		if not FileAccess.file_exists(path):
			continue
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if accepts(data):
			_by_club = parse(data)
			return
		push_error("TeamTacticsRegistry: malformed JSON in %s" % path)


static func accepts(data: Variant) -> bool:
	return data is Dictionary and (data as Dictionary).get("teams") is Dictionary


static func parse(data: Dictionary) -> Dictionary[String, AITeamTactics]:
	var out: Dictionary[String, AITeamTactics] = {}
	var teams: Dictionary = data["teams"]
	for club: String in teams:
		if teams[club] is Dictionary:
			out[club] = AITeamTactics.from_dict(teams[club])
	return out
