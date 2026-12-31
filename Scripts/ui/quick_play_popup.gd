class_name QuickPlayPopup
extends MenuModal

# What Quick Play should look for: a size, or any. How good the bots are is for the
# game it starts when there is none to join (StandardGame). A size too small for the
# party is off.

signal start_pressed(team_size: int, difficulty: int)

const _CONTROL_PX: float = 360.0
const _LABEL_PX: float = 226.0
const _START_PX := Vector2(0.0, 58.0)

# In the strip's order.
var _picks: Array[int] = GameRules.TEAM_SIZE_OPTIONS.duplicate()
var _team_size: int = QuickPlayRules.ANY_SIZE
var _difficulty: int = BotSkillProfile.Difficulty.NORMAL
var _sizes: PickStrip = null
var _levels: PickStrip = null
var _start_btn: Button = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_title.text = tr(&"QUICK_PLAY")
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 3)
	_body.add_child(rows)
	_picks.append(QuickPlayRules.ANY_SIZE)
	var sizes: Array[String] = GameRules.TEAM_SIZE_NAMES.duplicate()
	sizes.append(tr(&"QUICK_PLAY_ANY_SIZE"))
	_sizes = PickStrip.new(sizes, _CONTROL_PX)
	_sizes.picked.connect(func(index: int) -> void: _team_size = _picks[index])
	rows.add_child(_row(&"LOBBY_MODE", _sizes))
	var levels: Array[String] = []
	for difficulty: int in BotSkillProfile.Difficulty.values():
		levels.append(LobbySettingsPanel.difficulty_name(difficulty))
	_levels = PickStrip.new(levels, _CONTROL_PX)
	_levels.picked.connect(func(index: int) -> void: _difficulty = index)
	rows.add_child(_row(&"QUICK_PLAY_LEVEL", _levels))
	_start_btn = Button.new()
	_start_btn.text = tr(&"QUICK_PLAY_START")
	_start_btn.custom_minimum_size = _START_PX
	MenuStyle.apply_primary_cta(_start_btn, 24)
	SoundManager.wire_button(_start_btn)
	_start_btn.pressed.connect(func() -> void:
		close()
		start_pressed.emit(_team_size, _difficulty))
	_body.add_child(_start_btn)


# Opens on what was last asked for, or any size if `players` have outgrown it.
func open(background: Control, players: int) -> void:
	_team_size = PlayerPrefs.quick_play_size
	_difficulty = PlayerPrefs.quick_play_difficulty
	if _team_size != QuickPlayRules.ANY_SIZE and not StandardGame.fits(players, _team_size):
		_team_size = QuickPlayRules.ANY_SIZE
	var any_fits: bool = StandardGame.fits(players, StandardGame.size_for(players))
	for i: int in _picks.size():
		_sizes.segment(i).disabled = not any_fits if _picks[i] == QuickPlayRules.ANY_SIZE \
				else not StandardGame.fits(players, _picks[i])
	_start_btn.disabled = not any_fits
	_sizes.select(_picks.find(_team_size))
	_levels.select(_difficulty)
	_note.text = tr(&"QUICK_PLAY_LINE") if any_fits else tr(&"QUICK_PLAY_TOO_MANY")
	_show_over(background, _start_btn if any_fits else null)


func _row(key: StringName, control: Control) -> OptionsRow:
	return OptionsRow.new(tr(key), tr(key + &"_NOTE"), control, OptionsRow.Impact.UNRATED, _LABEL_PX)
