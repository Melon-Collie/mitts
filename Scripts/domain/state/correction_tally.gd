class_name CorrectionTally
extends RefCounted

# What the local skater was doing at the instants the host checked his
# prediction, and how often that check corrected him: the rate of corrections
# in each situation, for the session report. Client only; empty on a host.

# One an instant, the first that applies in this order.
enum Situation {
	UNMATCHED,  # no prediction was held for the ack
	CONTACT,    # another skater within CONTACT_MARGIN_M of touching him
	BOUNDARY,   # held off the boards, the net or the goalie
	SHOT,       # winding up, following through or blocking
	CARRY,
	SKATE,
}

# Skin-to-skin gap a body check's push or a brush can come from within the few
# ticks between two checks: closing at 10 m/s covers it in five.
const CONTACT_MARGIN_M: float = 0.5

class Row extends RefCounted:
	var checked: int = 0
	var corrected: int = 0
	# Corrections of a prediction the live tick made, not one an earlier
	# correction's replay re-recorded.
	var fresh: int = 0
	var position: int = 0
	var velocity: int = 0
	var twist: int = 0
	var stick_jumps: int = 0

var _rows: Array[Row] = []


func _init() -> void:
	for _i: int in Situation.size():
		_rows.append(Row.new())


static func classify(in_contact: bool, on_boundary: bool, shooting: bool,
		has_puck: bool) -> Situation:
	if in_contact:
		return Situation.CONTACT
	if on_boundary:
		return Situation.BOUNDARY
	if shooting:
		return Situation.SHOT
	return Situation.CARRY if has_puck else Situation.SKATE


func record_check(situation: Situation) -> void:
	_rows[situation].checked += 1


func record_correction(situation: Situation, fresh: bool, position: bool,
		velocity: bool, twist: bool, stick_jumped: bool) -> void:
	var row: Row = _rows[situation]
	row.corrected += 1
	row.fresh += int(fresh)
	row.position += int(position)
	row.velocity += int(velocity)
	row.twist += int(twist)
	row.stick_jumps += int(stick_jumped)


# Situation name → its counts, leaving out the situations never checked.
func to_dict() -> Dictionary:
	var out: Dictionary = {}
	for situation: String in Situation:
		var row: Row = _rows[Situation[situation]]
		if row.checked == 0:
			continue
		out[situation.to_lower()] = {
			"checked": row.checked,
			"corrected": row.corrected,
			"fresh": row.fresh,
			"position": row.position,
			"velocity": row.velocity,
			"twist": row.twist,
			"stick_jumps": row.stick_jumps,
		}
	return out
