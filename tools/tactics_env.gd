extends RefCounted

# The systems an all-bot tool's two sides play, whatever their clubs do: the
# environment's TACTICS (both sides), TACTICS_0 and TACTICS_1 (one), each a list
# such as "neutral_zone:1-3-1,defensive_zone:man" in data/team_tactics.json's
# own words (AITeamTactics.NAMES). A phase left out is played the default way.


static func apply() -> void:
	for brain: TeamBrain in GameManager.team_brains:
		var asked: String = OS.get_environment("TACTICS_%d" % brain.team_id)
		if asked.is_empty():
			asked = OS.get_environment("TACTICS")
		if not asked.is_empty():
			brain.set_tactics(AITeamTactics.from_dict(_parse(asked)))
		print("[tactics] team %d %s" % [brain.team_id, JSON.stringify(brain.tactics().to_dict())])


static func _parse(asked: String) -> Dictionary:
	var out: Dictionary = {}
	for part: String in asked.split(",", false):
		var phase: String = part.get_slice(":", 0).strip_edges()
		var system: String = part.get_slice(":", 1).strip_edges()
		if not (AITeamTactics.NAMES.has(phase) and AITeamTactics.NAMES[phase].has(system)):
			push_error("TACTICS: no system '%s' for '%s'" % [system, phase])
			continue
		out[phase] = system
	return out
