class_name PkClearWatch
extends RefCounted

## Watches a penalty kill for a clear: the puck hemmed in the short-handed
## team's zone, then sent or carried past the red line by anyone but the power
## play. Team 0 defends +Z. The caller feeds it every frame of live play.

var _hemmed_team: int = -1


func reset() -> void:
	_hemmed_team = -1


# Whether `short_handed_team` (-1 at even strength) cleared its zone on this
# update. `carrier_team` is -1 for a loose puck.
func update(short_handed_team: int, puck_z: float, carrier_team: int) -> bool:
	if short_handed_team == -1 or short_handed_team != _hemmed_team:
		_hemmed_team = -1
	if short_handed_team == -1:
		return false
	var depth: float = puck_z if short_handed_team == 0 else -puck_z
	if depth > GameRules.BLUE_LINE_Z:
		_hemmed_team = short_handed_team
		return false
	if _hemmed_team == -1 or depth >= 0.0:
		return false
	_hemmed_team = -1
	return carrier_team != 1 - short_handed_team
