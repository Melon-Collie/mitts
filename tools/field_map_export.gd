extends SceneTree

# Draws the four generated goalie fields as one page: tools/field_map.html with
# their data put into it. Run it through .claude/hooks/render-fields.sh.
#
# What a cell is worth comes from the game's own readers (AIShotOdds,
# AIScreenField, AIReboundField), so the page shows the numbers the bots act on
# and nothing here re-derives them. FIELD_MAP_OUT is the file written;
# FIELD_MAP_BEFORE a directory of older data files to compare against, "" for
# none.

const FIELDS: Array[String] = ["shot", "rebound", "screen", "tip"]
const PAGE: String = "res://tools/field_map.html"
const GENERATED: String = "res://Scripts/domain/ai/generated"
const FINGERPRINTS: String = "res://tests/unit/ai/%s_field_fingerprint.gd"
const GOAL := Vector3(0.0, 0.0, -GameRules.GOAL_LINE_Z)


func _init() -> void:
	var now: Dictionary = {}
	var current: Dictionary = {}
	for field: String in FIELDS:
		var text: String = FileAccess.get_file_as_string("%s/%s_field_data.gd" % [GENERATED, field])
		now[field] = _field(field, _rows(text), true)
		var fingerprint: Script = load(FINGERPRINTS % field) as Script
		current[field] = text.contains("\"%s\"" % fingerprint.call("compute"))
	var before: Dictionary = {}
	var dir: String = OS.get_environment("FIELD_MAP_BEFORE")
	if dir != "":
		for field: String in FIELDS:
			var text: String = FileAccess.get_file_as_string(dir.path_join("%s_field_data.gd" % field))
			before[field] = _field(field, _rows(text), false)
	var f := FileAccess.open(OS.get_environment("FIELD_MAP_OUT"), FileAccess.WRITE)
	if f == null:
		printerr("cannot write FIELD_MAP_OUT")
		quit(1)
		return
	var json: String = JSON.stringify({"now": now, "before": before, "current": current,
			"reach": AIShotOdds.post_reach()})
	f.store_string(FileAccess.get_file_as_string(PAGE).replace("/*DATA*/", json))
	f.close()
	print("[field-map] current: ", current)
	quit()


# The data file's rows, split into columns. Read as text, so an older file
# loads beside the one whose class_name is taken.
func _rows(text: String) -> Array[PackedStringArray]:
	var out: Array[PackedStringArray] = []
	for line: String in text.split("\n"):
		# The settled keeper's finer grid is no part of the map's.
		if line.begins_with("const SET_ROWS"):
			break
		if line.begins_with("\t\""):
			out.append(line.strip_edges().trim_suffix(",").trim_prefix("\"").trim_suffix("\"") \
					.split("\\t"))
	return out


func _field(field: String, rows: Array[PackedStringArray], detail: bool) -> Array:
	match field:
		"shot":
			return _shots(rows, detail)
		"rebound":
			return _rebounds(rows)
		"screen":
			return _screens(rows, detail)
	return _tips(rows)


# [x, out, kind, mode, from x, from pace or out, odds], then with `detail` the
# best loft (0..2) and aim (m), each loft's outcomes, each loft's goal
# intervals (mm), and the keeper at the decision: x, out, yaw.
func _shots(rows: Array[PackedStringArray], detail: bool) -> Array:
	var out: Array = []
	var worst: float = 0.0
	AIShotOdds.prepare()
	for f: PackedStringArray in rows:
		var release := Vector3(float(f[7]), 0.0, GOAL.z + float(f[8]))
		var sigma: float = AIShotOdds.crossing_sigma_m(release, GOAL, AIShotOdds.REFERENCE_SPREAD_RAD)
		var best: float = 0.0
		var loft: int = 0
		var aim: float = 0.0
		for l: int in AIShotOdds.LOFTS.size():
			var edges: PackedFloat32Array = AIShotOdds.decode_intervals(f[26 + l])
			if edges.is_empty():
				continue
			for i: int in AIShotFieldData.AIM_POINTS:
				var p: float = AIShotOdds.interval_odds(edges, AIShotOdds.aim_x(i), sigma)
				if p > best:
					best = p
					loft = l
					aim = AIShotOdds.aim_x(i)
		var row: Array = [float(f[1]), float(f[2]), f[3], f[4], float(f[5]), float(f[6]), snappedf(best, 0.001)]
		if detail:
			worst = maxf(worst, absf(best - AIShotOdds._field().odds[int(f[0])]))
			row.append_array([loft, snappedf(aim, 0.001), _runs(f[23]), _runs(f[24]), _runs(f[25]),
					f[26], f[27], f[28], snappedf(float(f[16]), 0.01),
					snappedf(float(f[17]) - GOAL.z, 0.01), snappedf(float(f[18]), 0.01)])
		out.append(row)
	if detail:
		print("[field-map] shot odds within %.5f of AIShotOdds'" % worst)
	return out


# "ssssGG" as "4s2G".
func _runs(s: String) -> String:
	var out: String = ""
	var i: int = 0
	while i < s.length():
		var n: int = 1
		while i + n < s.length() and s[i + n] == s[i]:
			n += 1
		out += "%d%s" % [n, s[i]]
		i += n
	return out


# [x, out, loft, aim (m), outcome, part, first sample a second shot was
# measured at, its goals, the late one, its goals, shots fired at each, the
# track: [puck x, out, keeper x, out] a sample].
func _rebounds(rows: Array[PackedStringArray]) -> Array:
	var out: Array = []
	for f: PackedStringArray in rows:
		var track: Array = []
		if f[12] != "":
			for s: String in f[12].split(";"):
				var v: PackedStringArray = s.split(",")
				track.append([float(v[0]), float(v[1]), float(v[5]), float(v[6])])
		out.append([float(f[1]), float(f[2]), int(f[3]), float(f[4]), f[5], int(f[6]), int(f[7]), int(f[8]),
				int(f[9]), int(f[10]), int(f[11]), track])
	return out


# [x, out, station out (-1 nobody), station across, goals, shots], and with
# `detail` the share the bots read there (on the line, or with nobody; -1 off it).
func _screens(rows: Array[PackedStringArray], detail: bool) -> Array:
	var out: Array = []
	AIScreenField._build()
	var alongs: int = AIScreenFieldData.STATION_ALONG_M.size()
	for f: PackedStringArray in rows:
		var row: Array = [float(f[1]), float(f[2]), float(f[3]), float(f[4]), int(f[5]), int(f[6])]
		if detail:
			var read: float = -1.0
			if row[2] < 0.0:
				read = AIScreenField._base
			elif is_zero_approx(row[3]):
				var spot: int = AIScreenFieldData.SPOT_FWD.find(row[1]) * AIScreenFieldData.SPOT_X.size() \
						+ AIScreenFieldData.SPOT_X.find(row[0])
				read = AIScreenField._station[spot * alongs + AIScreenFieldData.STATION_ALONG_M.find(row[2])]
			row.append(snappedf(read, 0.0001))
		out.append(row)
	return out


# [x, out, tipper out, tip height, an outcome a cursor placement].
func _tips(rows: Array[PackedStringArray]) -> Array:
	var out: Array = []
	for f: PackedStringArray in rows:
		out.append([float(f[1]), float(f[2]), float(f[3]), int(f[4]), f[5]])
	return out
