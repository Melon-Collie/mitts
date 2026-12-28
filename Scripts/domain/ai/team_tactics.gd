class_name AITeamTactics
extends RefCounted

# The systems one 5v5 team plays: one choice per phase, each read only by the
# phase it names, so any combination is a team. Chosen before the match and not
# written after, which is what lets the AI worker read it without a copy. 3v3
# and a team a man down play the same way whatever is here.
# Design: docs/team-tactics-plan.md.

enum NeutralZone { ONE_ONE_THREE, ONE_TWO_TWO, ONE_THREE_ONE }
enum Forecheck { ONE_TWO_TWO, TWO_ONE_TWO }
enum DZone { HYBRID, MAN_TO_MAN, BOX_PLUS_ONE }
enum PowerPlay { ONE_THREE_ONE, UMBRELLA }

# Each phase's key in data/team_tactics.json and its systems' names there,
# indexed by the enum.
const NAMES: Dictionary[String, Array] = {
	"neutral_zone": ["1-1-3", "1-2-2", "1-3-1"],
	"forecheck": ["1-2-2", "2-1-2"],
	"defensive_zone": ["hybrid", "man", "box+1"],
	"power_play": ["1-3-1", "umbrella"],
}

# The default tactics, for a reader with no team behind it. Never written.
static var standard: AITeamTactics = AITeamTactics.new()

var neutral_zone: int = NeutralZone.ONE_ONE_THREE
var forecheck: int = Forecheck.ONE_TWO_TWO
var d_zone: int = DZone.HYBRID
var power_play: int = PowerPlay.ONE_THREE_ONE


# A phase left out, or a system nobody has built, is played the default way.
static func from_dict(raw: Dictionary) -> AITeamTactics:
	var t := AITeamTactics.new()
	t.neutral_zone = _index_of(raw, "neutral_zone")
	t.forecheck = _index_of(raw, "forecheck")
	t.d_zone = _index_of(raw, "defensive_zone")
	t.power_play = _index_of(raw, "power_play")
	return t


func to_dict() -> Dictionary:
	return {
		"neutral_zone": NAMES["neutral_zone"][neutral_zone],
		"forecheck": NAMES["forecheck"][forecheck],
		"defensive_zone": NAMES["defensive_zone"][d_zone],
		"power_play": NAMES["power_play"][power_play],
	}


static func _index_of(raw: Dictionary, phase: String) -> int:
	return maxi(NAMES[phase].find(str(raw.get(phase, ""))), 0)
