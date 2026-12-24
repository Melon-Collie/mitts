class_name CareerTotalsTab
extends VBoxContainer

# Lifetime aggregates and the career goal map, off the backend and gated on stat
# sharing. The mode picker slices all of it at once, so the numbers and the map
# never describe different games.

# The career line for the screen's banner, or empty.
signal summarized(text: String)

const _MODE_VALUES: Array[int] = [0, 5, 3]
const _GAP: int = 14

var _reporter: CareerStatsReporter = null
# 0 pools every mode, else 3 or 5. 3v3 has far more space than 5v5, so a pooled
# rate is a headline rather than something to compare.
var _mode: int = 0
# Every mode's rows, so switching mode slices them here instead of refetching.
var _heat_rows: Array = []
var _status: Label = null
var _page: VBoxContainer = null
var _hero: HBoxContainer = null
var _groups: Array[VBoxContainer] = []
var _map: CareerHeatMap = null
var _map_note: Label = null


func _init(reporter: CareerStatsReporter) -> void:
	_reporter = reporter
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_status = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(_status)

	_page = VBoxContainer.new()
	_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_page.add_theme_constant_override(&"separation", _GAP)
	add_child(_page)
	_page.add_child(_build_hero_strip())
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", _GAP)
	_page.add_child(body)
	for i: int in 2:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.add_theme_constant_override(&"separation", _GAP)
		body.add_child(column)
		_groups.append(column)
	body.add_child(_build_map_panel())


# Reopened: games played since the last time belong in the map too.
func refresh() -> void:
	_heat_rows.clear()
	_fetch()


func show_totals(totals: Dictionary) -> void:
	if totals.is_empty():
		_show_status(tr(&"CAREER_NO_TOTALS"))
		return
	_status.visible = false
	_page.visible = true
	for box: Node in [_hero, _groups[0], _groups[1]]:
		for child: Node in box.get_children():
			box.remove_child(child)
			child.queue_free()
	summarized.emit(tr(&"CAREER_SUMMARY") % [_count(totals, &"games_played"),
			StatValue.minutes(totals.get("toi_seconds"))])
	_add_hero(tr(&"CAREER_POINTS"), _count(totals, &"points"), MenuStyle.GOLD)
	_add_hero(tr(&"CAREER_GOALS"), _count(totals, &"goals"))
	_add_hero(tr(&"CAREER_ASSISTS"), _count(totals, &"assists"))
	_add_hero(tr(&"CAREER_RECORD"), "%s-%s" % [_count(totals, &"wins"), _count(totals, &"losses")])
	_add_hero(tr(&"CAREER_P60"), "%.2f" % StatValue.real(totals.get("points_per_60")))

	var on_goal: int = StatValue.whole(totals.get("shots_on_goal"))
	_add_group(0, tr(&"CAREER_GROUP_SCORING"), [
		[tr(&"CAREER_SOG"), str(on_goal)],
		[tr(&"CAREER_SHOOTING_PCT"), StatValue.percent(
				100.0 * StatValue.real(totals.get("goals")) / maxf(on_goal, 1.0), on_goal > 0)],
		[tr(&"CAREER_G60"), "%.2f" % StatValue.real(totals.get("goals_per_60"))],
		[tr(&"CAREER_A60"), "%.2f" % StatValue.real(totals.get("assists_per_60"))],
	])
	# xGF% and PDO are null until a game with their columns is on record.
	var pdo: Variant = totals.get("pdo")
	_add_group(0, tr(&"CAREER_GROUP_CHANCES"), [
		[tr(&"CAREER_CORSI"), _count(totals, &"shot_attempts")],
		[tr(&"CAREER_FENWICK"), _count(totals, &"fenwick")],
		[tr(&"CAREER_XG"), "%.2f" % StatValue.real(totals.get("xg_for"))],
		[tr(&"CAREER_GAX"), "%+.2f" % StatValue.real(totals.get("goals_above_expected"))],
		[tr(&"CAREER_XGF_PCT"), StatValue.percent(totals.get("xgf_pct"))],
		[tr(&"CAREER_PDO"), str(StatValue.whole(pdo)) if pdo != null else "—"],
	])
	_add_group(0, tr(&"CAREER_GROUP_PHYSICAL"), [
		[tr(&"CAREER_HITS"), _count(totals, &"hits")],
		[tr(&"CAREER_HITS_TAKEN"), _count(totals, &"hits_taken")],
		[tr(&"CAREER_BLOCKS"), _count(totals, &"shots_blocked")],
	])
	var faceoffs: int = StatValue.whole(totals.get("faceoff_wins")) \
			+ StatValue.whole(totals.get("faceoff_losses"))
	_add_group(1, tr(&"CAREER_GROUP_TWO_WAY"), [
		[tr(&"CAREER_PLUS_MINUS"), "%+d" % StatValue.whole(totals.get("plus_minus"))],
		[tr(&"CAREER_TAKEAWAYS"), _count(totals, &"takeaways")],
		[tr(&"CAREER_GIVEAWAYS"), _count(totals, &"giveaways")],
		[tr(&"CAREER_FACEOFF_PCT"), StatValue.percent(totals.get("faceoff_pct"), faceoffs > 0)],
	])
	# Both percentages are null until a game with a power play or a kill in it.
	_add_group(1, tr(&"CAREER_GROUP_SPECIAL_TEAMS"), [
		[tr(&"CAREER_PP_PCT"), StatValue.percent(totals.get("pp_pct"))],
		[tr(&"CAREER_PK_PCT"), StatValue.percent(totals.get("pk_pct"))],
		[tr(&"CAREER_PP_GOALS"), _count(totals, &"pp_goals")],
		[tr(&"CAREER_PP_POINTS"), _count(totals, &"pp_points")],
		[tr(&"CAREER_SH_GOALS"), _count(totals, &"sh_goals")],
		[tr(&"CAREER_PIM"), StatValue.minutes(totals.get("pim_seconds"))],
	])


# The heatmap view's rows, one a square and mode.
func show_goals(rows: Array) -> void:
	_heat_rows = rows
	var shown: Array = _merged(rows) if _mode == 0 else rows.filter(func(row: Dictionary) -> bool:
		return StatValue.whole(row.get("team_size")) == _mode)
	_map.configure(shown)
	# Goals from outside the zone are not drawn, so say how many there are.
	var outside: int = _map.outside_zone_goals()
	_map_note.text = tr(&"CAREER_MAP_NOTE") if outside == 0 \
			else tr(&"CAREER_MAP_NOTE_OUTSIDE") % outside


func _fetch() -> void:
	summarized.emit("")
	if not PlayerPrefs.share_gameplay_stats:
		_show_status(tr(&"CAREER_NEEDS_SHARING"))
		return
	if SteamManager.steam_id == 0:
		_show_status(tr(&"CAREER_NEEDS_STEAM"))
		return
	_show_status(tr(&"CAREER_LOADING"))
	var asked: int = _mode
	_reporter.fetch_totals(func(totals: Dictionary) -> void:
		if asked == _mode:
			show_totals(totals), asked)
	if _heat_rows.is_empty():
		_reporter.fetch_shot_heatmap(SteamManager.steam_id, show_goals)
	else:
		show_goals(_heat_rows)


# The ratios have to be worked out again on the server, so the totals refetch;
# the map's counts only add up, so it is sliced from the rows already here.
func _on_mode_selected(index: int) -> void:
	if _MODE_VALUES[index] == _mode:
		return
	_mode = _MODE_VALUES[index]
	_fetch()


# Pooled, the same square comes once a mode: drawn twice it would double its
# alpha and skew the peak the ramp is scaled to.
static func _merged(rows: Array) -> Array:
	var by_cell: Dictionary[Vector2i, int] = {}
	for entry: Variant in rows:
		var row: Dictionary = entry as Dictionary
		var cell := Vector2i(StatValue.whole(row.get("bucket_x")), StatValue.whole(row.get("bucket_z")))
		by_cell[cell] = by_cell.get(cell, 0) + StatValue.whole(row.get("goals"))
	var merged: Array = []
	for cell: Vector2i in by_cell:
		merged.append({"bucket_x": cell.x, "bucket_z": cell.y, "goals": by_cell[cell]})
	return merged


func _show_status(text: String) -> void:
	_status.text = text
	_status.visible = true
	_page.visible = false


static func _count(totals: Dictionary, key: StringName) -> String:
	return str(StatValue.whole(totals.get(key)))


func _build_hero_strip() -> Control:
	var strip: PanelContainer = _panel(10)
	var row := HBoxContainer.new()
	strip.add_child(row)
	_hero = HBoxContainer.new()
	_hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hero)
	var picker := OptionButton.new()
	picker.custom_minimum_size = Vector2(150, 40)
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picker.add_theme_font_size_override(&"font_size", 15)
	for mode: int in _MODE_VALUES:
		picker.add_item(tr(&"CAREER_ALL_MODES") if mode == 0 else "%dv%d" % [mode, mode])
	MenuStyle.apply_focus_ring(picker)
	SoundManager.wire_button(picker)
	picker.item_selected.connect(_on_mode_selected)
	row.add_child(picker)
	return strip


func _add_hero(caption: String, value: String, color: Color = MenuStyle.BROADCAST_CREAM) -> void:
	var column: VBoxContainer = LobbyRosterRow.column()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override(&"separation", -8)
	var figure: Label = LobbyRosterRow.label(68, color, MenuStyle.DISPLAY_FONT)
	figure.text = value
	figure.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(figure)
	var under: Label = LobbyRosterRow.label(14, MenuStyle.BROADCAST_DIM, MenuStyle.name_font_spaced())
	under.text = caption.to_upper()
	under.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(under)
	_hero.add_child(column)


# A titled panel of label and value lines, in one of the two columns.
func _add_group(column: int, title: String, rows: Array[Array]) -> void:
	var panel: PanelContainer = _panel(16)
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = rows.size() + 1.0
	_groups[column].add_child(panel)
	var lines := VBoxContainer.new()
	lines.add_theme_constant_override(&"separation", 2)
	panel.add_child(lines)
	lines.add_child(_heading(title))
	for row: Array in rows:
		var line := HBoxContainer.new()
		line.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var caption: Label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
		caption.text = row[0]
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(caption)
		var value: Label = LobbyRosterRow.label(24, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
		value.text = row[1]
		line.add_child(value)
		lines.add_child(line)


func _build_map_panel() -> Control:
	var panel: PanelContainer = _panel(16)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.5
	var column := VBoxContainer.new()
	column.add_theme_constant_override(&"separation", 8)
	panel.add_child(column)
	column.add_child(_heading(tr(&"CAREER_GOAL_MAP")))
	_map = CareerHeatMap.new()
	_map.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map.custom_minimum_size.y = 300.0
	column.add_child(_map)
	var legend := HBoxContainer.new()
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	legend.add_theme_constant_override(&"separation", 14)
	column.add_child(legend)
	var ramp := CareerHeatMap.Ramp.new()
	ramp.custom_minimum_size = Vector2(110, 10)
	ramp.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	legend.add_child(ramp)
	_map_note = LobbyRosterRow.label(13, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	legend.add_child(_map_note)
	return panel


static func _heading(text: String) -> Label:
	var heading := Label.new()
	heading.text = text
	MenuStyle.apply_heading(heading, 22)
	return heading


static func _panel(margin: int) -> PanelContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	style.set_corner_radius_all(4)
	style.set_content_margin_all(margin)
	style.content_margin_left = 22.0
	style.content_margin_right = 22.0
	panel.add_theme_stylebox_override(&"panel", style)
	return panel
