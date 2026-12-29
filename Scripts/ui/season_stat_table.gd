class_name SeasonStatTable
extends VBoxContainer
## Rows of season statistics under headings that sort them: pressing one puts its
## best first, pressing it again its worst.

enum Column {
	GAMES, GOALS, ASSISTS, POINTS, SHOTS, SHOOTING, HITS, BLOCKS, TAKEAWAYS, GAME_WINNERS,
	PENALTY_TIME, PP_GOALS, WINS, SHOTS_AGAINST, GOALS_AGAINST, SAVE_SHARE, GOALS_AGAINST_A_GAME,
	SHUTOUTS, GOALS_A_GAME, SHOTS_A_GAME, SHOTS_AGAINST_A_GAME, HITS_A_GAME, POWER_PLAY,
	PENALTY_KILL,
}

const Stat := SeasonStatLine.Stat

const _KEYS: Dictionary[Column, StringName] = {
	Column.GAMES: &"SEASON_COL_GAMES",
	Column.GOALS: &"COL_GOALS",
	Column.ASSISTS: &"COL_ASSISTS",
	Column.POINTS: &"COL_POINTS",
	Column.SHOTS: &"COL_SOG",
	Column.SHOOTING: &"SEASON_COL_SHOOTING",
	Column.HITS: &"COL_HITS",
	Column.BLOCKS: &"COL_BLOCKS",
	Column.TAKEAWAYS: &"SEASON_COL_TAKEAWAYS",
	Column.GAME_WINNERS: &"STAT_GWG",
	Column.PENALTY_TIME: &"SEASON_COL_PENALTY_TIME",
	Column.PP_GOALS: &"SEASON_COL_PP_GOALS",
	Column.WINS: &"SEASON_COL_WINS",
	Column.SHOTS_AGAINST: &"SEASON_COL_SHOTS_AGAINST",
	Column.GOALS_AGAINST: &"SEASON_COL_AGAINST",
	Column.SAVE_SHARE: &"SEASON_COL_SAVE_SHARE",
	Column.GOALS_AGAINST_A_GAME: &"SEASON_COL_AGAINST_A_GAME",
	Column.SHUTOUTS: &"SEASON_COL_SHUTOUTS",
	Column.GOALS_A_GAME: &"SEASON_COL_FOR_A_GAME",
	Column.SHOTS_A_GAME: &"SEASON_COL_SHOTS_A_GAME",
	Column.SHOTS_AGAINST_A_GAME: &"SEASON_COL_SHOTS_AGAINST_A_GAME",
	Column.HITS_A_GAME: &"SEASON_COL_HITS_A_GAME",
	Column.POWER_PLAY: &"SEASON_COL_POWER_PLAY",
	Column.PENALTY_KILL: &"SEASON_COL_PENALTY_KILL",
}
# Of these the best is the least.
const _FEWEST_FIRST: Array[Column] = [
	Column.GOALS_AGAINST, Column.GOALS_AGAINST_A_GAME, Column.SHOTS_AGAINST_A_GAME,
]
const _COUNTED: Dictionary[Column, SeasonStatLine.Stat] = {
	Column.GAMES: Stat.GAMES,
	Column.GOALS: Stat.GOALS,
	Column.ASSISTS: Stat.ASSISTS,
	Column.SHOTS: Stat.SHOTS,
	Column.HITS: Stat.HITS,
	Column.BLOCKS: Stat.BLOCKS,
	Column.TAKEAWAYS: Stat.TAKEAWAYS,
	Column.GAME_WINNERS: Stat.GAME_WINNERS,
	Column.PENALTY_TIME: Stat.PIM_SECONDS,
	Column.PP_GOALS: Stat.PP_GOALS,
	Column.WINS: Stat.WINS,
	Column.SHOTS_AGAINST: Stat.SHOTS_AGAINST,
	Column.GOALS_AGAINST: Stat.GOALS_AGAINST,
	Column.SHUTOUTS: Stat.SHUTOUTS,
}
const _A_GAME: Dictionary[Column, SeasonStatLine.Stat] = {
	Column.GOALS_AGAINST_A_GAME: Stat.GOALS_AGAINST,
	Column.GOALS_A_GAME: Stat.GOALS,
	Column.SHOTS_A_GAME: Stat.SHOTS,
	Column.SHOTS_AGAINST_A_GAME: Stat.SHOTS_AGAINST,
	Column.HITS_A_GAME: Stat.HITS,
}

const _ROW_PX: float = 42.0
const _RANK_PX: float = 40.0
const _CREST_PX: float = 30.0
const _NUMBER_PX: float = 44.0
const _POSITION_PX: float = 56.0
const _GAP_PX: int = 10
const _SIDE_PX: float = 16.0
# The scroll bar's, kept clear beside the headings so they stand over the rows.
const _BAR_PX: float = 7.0

var _columns: Array[Column] = []
var _lines: Array[SeasonStatLine] = []
var _player_club: int = -1
var _sorted_by: Column = Column.GAMES
var _best_first: bool = true
var _headings: HBoxContainer = null
var _heading_btns: Dictionary[Column, Button] = {}
var _rows: VBoxContainer = null
var _scroll: ScrollContainer = null


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 4)
	var over := MarginContainer.new()
	over.add_theme_constant_override(&"margin_left", int(_SIDE_PX))
	over.add_theme_constant_override(&"margin_right", int(_SIDE_PX + _BAR_PX))
	add_child(over)
	_headings = _row_box()
	over.add_child(_headings)
	_scroll = ScrollContainer.new()
	_scroll.follow_focus = true
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	add_child(_scroll)
	var inset := MarginContainer.new()
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.add_theme_constant_override(&"margin_right", 6)
	_scroll.add_child(inset)
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 2)
	inset.add_child(_rows)


# Shows `lines` under `columns`, sorted by `by`. The sort already picked is kept
# where these are the columns already up.
func show_lines(lines: Array[SeasonStatLine], columns: Array[Column], by: Column,
		player_club: int) -> void:
	_lines = lines
	_player_club = player_club
	if columns != _columns:
		_columns = columns
		_sorted_by = by
		_best_first = true
		_build_headings()
	_scroll.scroll_vertical = 0
	_show_rows()


func sort_by(column: Column) -> void:
	_best_first = not _best_first if column == _sorted_by else true
	_sorted_by = column
	_show_rows()


func heading(column: Column) -> Button:
	return _heading_btns[column]


# What a column sorts by. The column is last so that it can be bound.
static func value_of(line: SeasonStatLine, column: Column) -> float:
	if _COUNTED.has(column):
		return line.count(_COUNTED[column])
	if _A_GAME.has(column):
		return line.per_game(_A_GAME[column])
	match column:
		Column.POINTS:
			return line.points()
		Column.SHOOTING:
			return line.shooting_share()
		Column.SAVE_SHARE:
			return line.save_share()
		Column.POWER_PLAY:
			return line.power_play_share()
	return line.penalty_kill_share()


static func text_of(line: SeasonStatLine, column: Column) -> String:
	var value: float = value_of(line, column)
	match column:
		Column.PENALTY_TIME:
			return StatValue.minutes(value)
		Column.SHOOTING:
			return StatValue.percent(value * 100.0, line.count(Stat.SHOTS) > 0)
		Column.POWER_PLAY:
			return StatValue.percent(value * 100.0, line.count(Stat.PP_CHANCES) > 0)
		Column.PENALTY_KILL:
			return StatValue.percent(value * 100.0, line.count(Stat.KILLS_FACED) > 0)
		Column.SAVE_SHARE:
			# As hockey writes it: .912, and 1.000.
			return "%.3f" % value if value >= 0.9995 else ("%.3f" % value).trim_prefix("0")
	return "%.1f" % value if _A_GAME.has(column) else str(int(value))


# A person's row stands out from the bots'.
static func ink_for(line: SeasonStatLine) -> Color:
	return MenuStyle.TEXT_BODY if line.person == SeasonStatLine.BOT else MenuStyle.GOLD


func _build_headings() -> void:
	SeasonHomePage.empty(_headings)
	_heading_btns.clear()
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_headings.add_child(space)
	for column: Column in _columns:
		var btn := Button.new()
		btn.text = tr(_KEYS[column])
		btn.flat = true
		btn.custom_minimum_size = Vector2(_column_px(), 34.0)
		btn.add_theme_font_override(&"font", MenuStyle.name_font_spaced())
		btn.add_theme_font_size_override(&"font_size", 15)
		MenuStyle.apply_focus_ring(btn)
		SoundManager.wire_button(btn)
		btn.pressed.connect(sort_by.bind(column))
		_heading_btns[column] = btn
		_headings.add_child(btn)


func _show_rows() -> void:
	for column: Column in _heading_btns:
		var held: bool = column == _sorted_by
		for state: StringName in [&"font_color", &"font_focus_color"]:
			_heading_btns[column].add_theme_color_override(state,
					MenuStyle.TEAL if held else MenuStyle.TEXT_DIM)
	SeasonHomePage.empty(_rows)
	var fewest_first: bool = (_sorted_by in _FEWEST_FIRST) == _best_first
	var order: Array[SeasonStatLine] = SeasonStatRules.ranked(_lines,
			value_of.bind(_sorted_by), fewest_first)
	for rank: int in order.size():
		_rows.add_child(_row(order[rank], rank))


func _row(line: SeasonStatLine, rank: int) -> Control:
	var ours: bool = line.club == _player_club
	var plate: PanelContainer = SeasonHomePage.plate(_ROW_PX,
			MenuStyle.SURFACE_ELEV if ours else MenuStyle.PANEL_BG)
	# The pad scrolls the table by walking its rows.
	plate.focus_mode = Control.FOCUS_ALL
	plate.mouse_filter = Control.MOUSE_FILTER_PASS
	var ring := Panel.new()
	ring.add_theme_stylebox_override(&"panel", MenuStyle.focus_ring_box())
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.visible = false
	plate.focus_entered.connect(ring.show)
	plate.focus_exited.connect(ring.hide)
	var row: HBoxContainer = _row_box()
	plate.add_child(row)
	plate.add_child(ring)
	var ink: Color = ink_for(line)
	_letter(row, str(rank + 1), 16, MenuStyle.TEXT_DIM, _RANK_PX)
	var crest := ClubCrest.new(_CREST_PX, line.club)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(crest)
	var of_club: bool = line.kind == SeasonStatLine.Kind.CLUB
	if not of_club:
		_letter(row, str(line.number), 18, MenuStyle.TEXT_DIM, _NUMBER_PX)
	var who: Label = LobbyRosterRow.label(22, ink, MenuStyle.display_font_spaced())
	who.text = TournamentCopy.club_name(line.club) if of_club else line.player_name
	who.uppercase = true
	who.clip_text = true
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(who)
	if line.kind == SeasonStatLine.Kind.SKATER:
		_letter(row, PlayerRules.position_name(line.slot), 15, MenuStyle.TEXT_DIM, _POSITION_PX)
	for column: Column in _columns:
		var number: Label = _letter(row, text_of(line, column), 21,
				ink if column == _sorted_by else ink.darkened(0.25), _column_px())
		number.add_theme_font_override(&"font", MenuStyle.DISPLAY_FONT)
	return plate


# Fewer columns stand further apart.
func _column_px() -> float:
	return clampf(1180.0 / maxi(_columns.size(), 1), 84.0, 124.0)


static func _letter(row: HBoxContainer, text: String, font_px: int, color: Color,
		width_px: float) -> Label:
	var label: Label = LobbyRosterRow.label(font_px, color, MenuStyle.NAME_FONT)
	label.text = text
	label.custom_minimum_size.x = width_px
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(label)
	return label


static func _row_box() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", _GAP_PX)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return row
