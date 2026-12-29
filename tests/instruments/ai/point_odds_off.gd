extends RefCounted

# Zeroes the measured odds of every shot from the shot field's farthest row (the
# one a point shot reads) and puts them back: the regression that started
# docs/possession-floor-plan.md, point shots worth nothing, staged on the live
# field without touching production code. Instruments only. Loaded via preload.

const POINT_FWD_M: float = 15.0

static var _saved: Dictionary = {}


static func apply() -> void:
	AIShotOdds.prepare()
	var field: AIShotField = AIShotOdds._field()
	_saved = {"odds": field.odds.duplicate(), "aim_odds": field.aim_odds.duplicate(),
			"edge_count": field.edge_count.duplicate(), "set_odds": field.set_odds.duplicate()}
	var lofts: int = AIShotOdds.LOFTS.size()
	for p: int in AIShotFieldData.PACES.size():
		for c: int in field.cells:
			if float(field.rows[c].get_slice("\t", 2)) < POINT_FWD_M:
				continue
			var at: int = p * field.cells + c
			field.odds[at] = 0.0
			for i: int in field.aims_per_cell:
				field.aim_odds[at * field.aims_per_cell + i] = 0.0
			for li: int in lofts:
				field.edge_count[at * lofts + li] = 0
		for fi: int in AIShotFieldData.SET_FWD.size():
			if AIShotFieldData.SET_FWD[fi] < POINT_FWD_M:
				continue
			for xi: int in field.set_columns:
				var spot: int = (p * AIShotFieldData.SET_FWD.size() + fi) * field.set_columns + xi
				field.set_odds[spot] = minf(field.set_odds[spot], 0.0)
	AIShotOdds.attach_native()
	AIPossessionValue._shared.clear()


static func restore() -> void:
	if _saved.is_empty():
		return
	for f: String in _saved:
		AIShotOdds._field().set(f, _saved[f])
	_saved = {}
	AIShotOdds.attach_native()
	AIPossessionValue._shared.clear()
