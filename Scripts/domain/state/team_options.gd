class_name TeamOptions
extends RefCounted

# What the host may change about one side of the lobby for the match, or the
# tournament, it is setting up. `to_dict` is the wire format.

# The club (TeamColorRegistry slot) these were set for. They are that club's
# alone: a side that changes club starts from the new one's own.
var club: int = -1
var tactics: AITeamTactics = AITeamTactics.new()
# Whether anything here differs from the club's own. Sent rather than compared,
# since a guest's copy of the club's file may not be the host's.
var is_changed: bool = false


# `p_club`'s own, or with its tactics replaced by `chosen` where that has any
# (AITeamTactics.to_dict).
static func of_club(p_club: int, chosen: Dictionary = {}) -> TeamOptions:
	var own: Dictionary = TeamTacticsRegistry.for_club(p_club).to_dict()
	var options := TeamOptions.new()
	options.club = p_club
	options.tactics = AITeamTactics.from_dict(own if chosen.is_empty() else chosen)
	options.is_changed = options.tactics.to_dict() != own
	return options


static func from_variant(value: Variant) -> TeamOptions:
	var options := TeamOptions.new()
	if not value is Dictionary:
		return options
	var raw: Dictionary = value
	options.club = int(raw.get("club", -1))
	if raw.get("tactics") is Dictionary:
		options.tactics = AITeamTactics.from_dict(raw["tactics"])
	options.is_changed = bool(raw.get("changed", false))
	return options


func to_dict() -> Dictionary:
	return {"club": club, "tactics": tactics.to_dict(), "changed": is_changed}
