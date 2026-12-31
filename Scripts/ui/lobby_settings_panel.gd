class_name LobbySettingsPanel
extends VBoxContainer

# The match's settings, a row each, for the lobby and for setting up a
# tournament. Whoever may not change them gets the same rows dimmed.
#
# In a lobby every value is synced for display: this emits settings_changed and
# LobbyManager broadcasts it. The two difficulties are also the host's own saved
# preferences, which is where the match reads them, so changing one saves it;
# a client's panel only shows the host's.
#
# A tournament's panel (`for_tournament`) has no Overtime row, which an
# elimination game always has, nor the one on late joiners, who only watch one;
# its difficulties belong to the tournament
# being set up: they leave the preferences alone.

signal settings_changed(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int,
		team_size: int, bot_difficulty: int, goalie_difficulty: int, fighting: bool,
		drop_in: bool)
# The row the mouse or the pad came to.
signal reached(row: OptionsRow)

const _PERIODS_MAX: int = 3
const _DUR_MIN_MINUTES: int = 1
const _DUR_MAX_MINUTES: int = 10
const _LABEL_PX: float = 226.0
const _CONTROL_PX: float = 330.0
const _STEP_BUTTON := Vector2(60.0, 38.0)
const _NOTE_SUFFIX: StringName = &"_NOTE"
const _READ_ONLY_ALPHA: float = 0.6
const _DIFFICULTY_KEYS: Array[StringName] = [
	&"OPTIONS_DIFFICULTY_EASY", &"OPTIONS_DIFFICULTY_NORMAL", &"OPTIONS_DIFFICULTY_HARD",
]

var _num_periods: int
var _period_duration: float
var _ot_enabled: bool
var _rule_set: int
var _team_size: int
var _bot_difficulty: int
var _goalie_difficulty: int
var _fighting: bool
var _drop_in: bool
var _is_host: bool
var _for_tournament: bool

var _rows: Array[OptionsRow] = []
var _lit_row: OptionsRow = null
var _mark: Color = MenuStyle.TEAL

var _mode: PickStrip = null
var _periods: PickStrip = null
var _length_value: Label = null
var _shorter: Button = null
var _longer: Button = null
var _overtime: OnOffSwitch = null
var _rules: PickStrip = null
var _fighting_switch: OnOffSwitch = null
var _drop_in_switch: OnOffSwitch = null
var _bots: PickStrip = null
var _goalies: PickStrip = null


func _init(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int, is_host: bool,
		team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL,
		goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL,
		fighting: bool = GameRules.FIGHTING_ENABLED,
		for_tournament: bool = false, drop_in: bool = true) -> void:
	_is_host = is_host
	_for_tournament = for_tournament
	add_theme_constant_override(&"separation", 3)
	_build()
	apply_settings(num_periods, period_duration, ot_enabled, rule_set, team_size, bot_difficulty,
			goalie_difficulty, fighting, drop_in)


func apply_settings(num_periods: int, period_duration: float, ot_enabled: bool, rule_set: int,
		team_size: int = GameRules.DEFAULT_TEAM_SIZE,
		bot_difficulty: int = BotSkillProfile.Difficulty.NORMAL,
		goalie_difficulty: int = GoalieSkillProfile.Difficulty.NORMAL,
		fighting: bool = GameRules.FIGHTING_ENABLED, drop_in: bool = true) -> void:
	_num_periods = num_periods
	_period_duration = period_duration
	_ot_enabled = ot_enabled
	_rule_set = rule_set
	_team_size = team_size
	_bot_difficulty = bot_difficulty
	_goalie_difficulty = goalie_difficulty
	_fighting = fighting
	_drop_in = drop_in
	_mode.select(maxi(GameRules.TEAM_SIZE_OPTIONS.find(_team_size), 0))
	_periods.select(_num_periods - 1)
	_show_length()
	if _overtime != null:
		_overtime.set_pressed_no_signal(_ot_enabled)
	_rules.select(_rule_set)
	_fighting_switch.set_pressed_no_signal(_fighting)
	if _drop_in_switch != null:
		_drop_in_switch.set_pressed_no_signal(_drop_in)
	_bots.select(_bot_difficulty)
	_goalies.select(_goalie_difficulty)


static func difficulty_name(difficulty: int) -> String:
	return TranslationServer.translate(_DIFFICULTY_KEYS[difficulty])


# A match's settings in one line.
static func summary(team_size: int, num_periods: int, period_duration: float, rule_set: int,
		bot_difficulty: int) -> String:
	var mode: String = GameRules.TEAM_SIZE_NAMES[
			maxi(GameRules.TEAM_SIZE_OPTIONS.find(team_size), 0)]
	var rules: String = GameRules.RULE_SET_NAMES[rule_set]
	if rule_set == GameRules.RuleSet.OFF:
		rules = TranslationServer.translate(&"LOBBY_RULES_OFF")
	return TranslationServer.translate(&"LOBBY_SUMMARY") % [mode, num_periods,
			int(period_duration / 60.0), rules, difficulty_name(bot_difficulty)]


func rows() -> Array[OptionsRow]:
	return _rows


# The color of the lit row's edge.
func set_mark(mark: Color) -> void:
	_mark = mark
	_light(_lit_row if _lit_row != null else _rows[0])


# ── Rows ─────────────────────────────────────────────────────────────────────

func _build() -> void:
	_mode = _add_picks(&"LOBBY_MODE", GameRules.TEAM_SIZE_NAMES, _on_mode_picked)
	var counts: Array[String] = []
	for count: int in range(1, _PERIODS_MAX + 1):
		counts.append(str(count))
	_periods = _add_picks(&"LOBBY_PERIODS", counts, _on_periods_picked)
	_add_row(&"LOBBY_PERIOD_LENGTH", _build_length())
	if not _for_tournament:
		_overtime = _add_switch(&"LOBBY_OVERTIME", _on_overtime_toggled)
	_rules = _add_picks(&"LOBBY_RULES", [tr(&"OPTIONS_OFF").to_upper(),
			GameRules.RULE_SET_NAMES[GameRules.RuleSet.ARCADE].to_upper(),
			GameRules.RULE_SET_NAMES[GameRules.RuleSet.NHL]], _on_rules_picked)
	_fighting_switch = _add_switch(&"LOBBY_FIGHTING", _on_fighting_toggled)
	var levels: Array[String] = []
	for key: StringName in _DIFFICULTY_KEYS:
		levels.append(tr(key).to_upper())
	_bots = _add_picks(&"LOBBY_BOTS", levels, _on_bot_difficulty_picked)
	_goalies = _add_picks(&"LOBBY_GOALIES", levels, _on_goalie_difficulty_picked)
	if not _for_tournament:
		_drop_in_switch = _add_switch(&"LOBBY_DROP_IN", _on_drop_in_toggled)


func _add_row(key: StringName, control: Control) -> void:
	if not _is_host:
		control.modulate.a = _READ_ONLY_ALPHA
		for node: Node in [control] + control.get_children():
			if node is Button:
				(node as Button).disabled = true
	var row := OptionsRow.new(tr(key), tr(key + _NOTE_SUFFIX), control,
			OptionsRow.Impact.UNRATED, _LABEL_PX)
	row.reached.connect(_on_row_reached)
	_rows.append(row)
	add_child(row)


func _add_picks(key: StringName, titles: Array[String], on_picked: Callable) -> PickStrip:
	var strip := PickStrip.new(titles, _CONTROL_PX)
	strip.picked.connect(on_picked)
	_add_row(key, strip)
	return strip


func _add_switch(key: StringName, on_toggled: Callable) -> OnOffSwitch:
	var toggle := OnOffSwitch.new(false)
	toggle.toggled.connect(on_toggled)
	_add_row(key, toggle)
	return toggle


func _build_length() -> HBoxContainer:
	var line := HBoxContainer.new()
	line.custom_minimum_size.x = _CONTROL_PX
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_shorter = _step_button("−", -1)
	line.add_child(_shorter)
	_length_value = LobbyRosterRow.label(24, MenuStyle.TEXT_BODY, MenuStyle.DISPLAY_FONT)
	_length_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_length_value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(_length_value)
	_longer = _step_button("+", 1)
	line.add_child(_longer)
	return line


func _step_button(sign_text: String, step: int) -> Button:
	var btn := Button.new()
	btn.text = sign_text
	btn.custom_minimum_size = _STEP_BUTTON
	btn.add_theme_font_size_override(&"font_size", 20)
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	btn.pressed.connect(_on_length_stepped.bind(step))
	return btn


func _minutes() -> int:
	return int(_period_duration / 60.0)


func _show_length() -> void:
	_length_value.text = tr(&"LOBBY_MINUTES") % _minutes()
	if _is_host:
		_shorter.disabled = _minutes() <= _DUR_MIN_MINUTES
		_longer.disabled = _minutes() >= _DUR_MAX_MINUTES


func _light(row: OptionsRow) -> void:
	if _lit_row != null and _lit_row != row:
		_lit_row.set_lit(false, _mark)
	_lit_row = row
	row.set_lit(true, _mark)


# ── Changes ──────────────────────────────────────────────────────────────────

func _on_row_reached(row: OptionsRow) -> void:
	_light(row)
	reached.emit(row)


func _on_mode_picked(index: int) -> void:
	_team_size = GameRules.TEAM_SIZE_OPTIONS[index]
	_emit_settings()


func _on_periods_picked(index: int) -> void:
	_num_periods = index + 1
	_emit_settings()


func _on_length_stepped(step: int) -> void:
	_period_duration = clampi(_minutes() + step, _DUR_MIN_MINUTES, _DUR_MAX_MINUTES) * 60.0
	_show_length()
	_emit_settings()


func _on_overtime_toggled(on: bool) -> void:
	_ot_enabled = on
	_emit_settings()


func _on_rules_picked(index: int) -> void:
	_rule_set = index
	_emit_settings()


func _on_fighting_toggled(on: bool) -> void:
	_fighting = on
	_emit_settings()


func _on_drop_in_toggled(on: bool) -> void:
	_drop_in = on
	_emit_settings()


func _on_bot_difficulty_picked(index: int) -> void:
	_bot_difficulty = index
	if not _for_tournament:
		PlayerPrefs.bot_difficulty = index
		PlayerPrefs.save()
	_emit_settings()


func _on_goalie_difficulty_picked(index: int) -> void:
	_goalie_difficulty = index
	if not _for_tournament:
		PlayerPrefs.goalie_difficulty = index
		PlayerPrefs.save()
	_emit_settings()


func _emit_settings() -> void:
	settings_changed.emit(_num_periods, _period_duration, _ot_enabled, _rule_set, _team_size,
			_bot_difficulty, _goalie_difficulty, _fighting, _drop_in)
