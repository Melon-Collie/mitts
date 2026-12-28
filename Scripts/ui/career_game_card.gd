class_name CareerGameCard
extends PanelContainer

# A past game as a line of results: how it went for you, when, the scoreboard
# line of both clubs with who played for each, and what can be opened from it.
# Meant to be scanned: the deep numbers are on the analytics screen.

signal watch_pressed(game: CareerGame)
signal highlights_pressed(game: CareerGame)
signal analytics_pressed(game: CareerGame)

const _RESULT_PX: float = 76.0
const _WHEN_PX: float = 164.0
const _BADGE_PX: float = 118.0
const _CREST_PX: float = 58.0
const _LINE_PX: float = 40.0
const _PERIOD_PX: float = 30.0
const _TOTAL_PX: float = 46.0
const _REGULATION_PERIODS: int = 3
# Room for one overtime on every card, so the totals line up down the list.
const _PERIOD_COLUMNS: int = 4
const _RESULT_KEYS: Dictionary[String, StringName] = {
	"win": &"CAREER_RESULT_WIN", "loss": &"CAREER_RESULT_LOSS", "draw": &"CAREER_RESULT_DRAW",
}


var _watch: Button = null


func _init(game: CareerGame) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	style.set_corner_radius_all(4)
	add_theme_stylebox_override(&"panel", style)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 22)
	add_child(row)
	row.add_child(_result(game.outcome))
	row.add_child(_when(game))
	row.add_child(_linescore(game))
	row.add_child(_actions(game))


func focus_watch() -> void:
	ControllerNav.grab_focus(_watch)


func _result(outcome: String) -> Control:
	var won: bool = outcome == &"win"
	var block := ColorRect.new()
	block.color = MenuStyle.GOLD if won else MenuStyle.SURFACE_ELEV
	block.custom_minimum_size.x = _RESULT_PX
	var letter: Label = LobbyRosterRow.label(46,
			MenuStyle.ON_TEAL if won else MenuStyle.TEXT_DIM, MenuStyle.DISPLAY_FONT)
	letter.text = tr(_RESULT_KEYS[outcome]) if _RESULT_KEYS.has(outcome) else "–"
	letter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	letter.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	block.add_child(letter)
	return block


func _when(game: CareerGame) -> Control:
	var col: VBoxContainer = LobbyRosterRow.column()
	col.custom_minimum_size.x = _WHEN_PX
	var date: Label = LobbyRosterRow.label(19, MenuStyle.TEXT_BODY, MenuStyle.NAME_FONT)
	date.text = game.date.left(10) if not game.date.is_empty() else tr(&"CAREER_LOCAL_REPLAY")
	col.add_child(date)
	var details := PackedStringArray()
	if game.date.length() > 11:
		details.append(game.date.substr(11))
	if game.team_size > 0:
		details.append("%dv%d" % [game.team_size, game.team_size])
	if game.is_local_only:
		details.append(tr(&"CAREER_LOCAL"))
	var detail: Label = LobbyRosterRow.label(13, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	detail.text = " · ".join(details)
	col.add_child(detail)
	if not game.you.is_empty():
		var you: Label = LobbyRosterRow.label(14, MenuStyle.GOLD, MenuStyle.NAME_FONT)
		you.text = game.you
		col.add_child(you)
	return col


# The scorebug's two rows with the periods filled in, and the names after them.
func _linescore(game: CareerGame) -> Control:
	var count: int = 0
	if game.periods.size() >= 2 and game.periods[0] is Array and game.periods[1] is Array:
		count = mini((game.periods[0] as Array).size(), (game.periods[1] as Array).size())
	var lines: VBoxContainer = LobbyRosterRow.column()
	lines.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lines.add_theme_constant_override(&"separation", 4)
	if count > 0:
		var heads := PackedStringArray()
		for i: int in count:
			heads.append(str(i + 1) if i < _REGULATION_PERIODS else tr(&"CAREER_OVERTIME"))
		lines.add_child(_headings(heads))
	for side: int in 2:
		lines.add_child(_side_line(game, side, count))
	return _padded(lines)


func _headings(heads: PackedStringArray) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 0)
	var gap := Control.new()
	gap.custom_minimum_size.x = _BADGE_PX
	row.add_child(gap)
	for head: String in heads:
		row.add_child(_cell(head, 12, MenuStyle.TEXT_MUTED, _PERIOD_PX, MenuStyle.NAME_FONT))
	return row


func _side_line(game: CareerGame, side: int, periods: int) -> Control:
	var row := HBoxContainer.new()
	row.custom_minimum_size.y = _LINE_PX
	row.add_theme_constant_override(&"separation", 0)
	var stripe := ColorRect.new()
	stripe.color = game.stripes()[side]
	stripe.custom_minimum_size.x = 6.0
	row.add_child(stripe)
	var badge := TeamBadge.new(_BADGE_PX - 6.0, _CREST_PX, 24, 34.0)
	badge.set_team(game.clubs[side], TeamColorRegistry.get_preset_abbr(game.clubs[side])
			if game.knows_clubs() else tr(&"CAREER_HOME" if side == 0 else &"CAREER_AWAY"))
	row.add_child(badge)
	for i: int in maxi(periods, _PERIOD_COLUMNS):
		var goals: String = str(StatValue.whole((game.periods[side] as Array)[i])) \
				if i < periods else ""
		row.add_child(_cell(goals, 17, MenuStyle.TEXT_DIM, _PERIOD_PX, MenuStyle.NAME_FONT))
	var ahead: bool = game.score[side] >= game.score[1 - side]
	row.add_child(_cell(str(game.score[side]), 34,
			MenuStyle.BROADCAST_CREAM if ahead else MenuStyle.TEXT_DIM, _TOTAL_PX,
			MenuStyle.DISPLAY_FONT))
	var names: Label = LobbyRosterRow.label(14, game.inks()[side], MenuStyle.NAME_FONT)
	names.text = "  " + "  ·  ".join(game.rosters[side])
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	names.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(names)
	return row


func _cell(text: String, font_size: int, color: Color, width: float, font: Font) -> Label:
	var cell: Label = LobbyRosterRow.label(font_size, color, font)
	cell.text = text
	cell.custom_minimum_size.x = width
	cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return cell


func _actions(game: CareerGame) -> Control:
	var col: VBoxContainer = LobbyRosterRow.column()
	col.add_theme_constant_override(&"separation", 8)
	var watch: Button = _action("▶  " + tr(&"CAREER_WATCH"), game.path.is_empty(),
			tr(&"CAREER_WATCH_MISSING"))
	watch.pressed.connect(func() -> void: watch_pressed.emit(game))
	_watch = watch
	var highlights: Button = _action(tr(&"CAREER_HIGHLIGHTS"), game.path.is_empty(),
			tr(&"CAREER_WATCH_MISSING"))
	highlights.pressed.connect(func() -> void: highlights_pressed.emit(game))
	var replay := HBoxContainer.new()
	replay.add_theme_constant_override(&"separation", 8)
	replay.add_child(watch)
	replay.add_child(highlights)
	col.add_child(replay)
	var analytics: Button = _action(tr(&"CAREER_ANALYTICS"), game.shots <= 0,
			tr(&"CAREER_ANALYTICS_MISSING"))
	analytics.pressed.connect(func() -> void: analytics_pressed.emit(game))
	col.add_child(analytics)
	var margin: MarginContainer = _padded(col)
	margin.add_theme_constant_override(&"margin_right", 18)
	return margin


func _action(text: String, missing: bool, why: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(140, 40)
	btn.add_theme_font_override(&"font", MenuStyle.NAME_FONT)
	btn.add_theme_font_size_override(&"font_size", 15)
	btn.disabled = missing
	btn.tooltip_text = why if missing else ""
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	return btn


static func _padded(content: Control) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = content.size_flags_horizontal
	margin.add_theme_constant_override(&"margin_top", 12)
	margin.add_theme_constant_override(&"margin_bottom", 12)
	margin.add_child(content)
	return margin
