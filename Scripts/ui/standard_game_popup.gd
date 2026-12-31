class_name StandardGamePopup
extends MenuModal

# Setting up a game against bots: its size and how good they are. The rest is
# StandardGame's. A size too small for the party is off.

signal start_pressed(team_size: int, difficulty: int, open: bool)

const _CONTROL_PX: float = 360.0
const _LABEL_PX: float = 226.0
const _START_PX := Vector2(0.0, 58.0)

var _team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _difficulty: int = BotSkillProfile.Difficulty.NORMAL
var _sizes: PickStrip = null
var _levels: PickStrip = null
var _open_switch: OnOffSwitch = null
var _start_btn: Button = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_title.text = tr(&"PLAY_BOTS")
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 3)
	_body.add_child(rows)
	_sizes = PickStrip.new(GameRules.TEAM_SIZE_NAMES, _CONTROL_PX)
	_sizes.picked.connect(func(index: int) -> void:
		_team_size = GameRules.TEAM_SIZE_OPTIONS[index])
	rows.add_child(_row(&"LOBBY_MODE", _sizes))
	var levels: Array[String] = []
	for difficulty: int in BotSkillProfile.Difficulty.values():
		levels.append(LobbySettingsPanel.difficulty_name(difficulty))
	_levels = PickStrip.new(levels, _CONTROL_PX)
	_levels.picked.connect(func(index: int) -> void: _difficulty = index)
	rows.add_child(_row(&"PLAY_BOTS_LEVEL", _levels))
	_open_switch = OnOffSwitch.new(true)
	rows.add_child(_row(&"PLAY_BOTS_OPEN", _open_switch))
	_start_btn = Button.new()
	_start_btn.text = tr(&"PLAY_BOTS_START")
	_start_btn.custom_minimum_size = _START_PX
	MenuStyle.apply_primary_cta(_start_btn, 24)
	SoundManager.wire_button(_start_btn)
	_start_btn.pressed.connect(func() -> void:
		close()
		start_pressed.emit(_team_size, _difficulty, _open_switch.button_pressed))
	_body.add_child(_start_btn)


# Opens on the picks last played, moved up to a size `players` fit in.
func open(background: Control, players: int) -> void:
	_team_size = PlayerPrefs.standard_team_size
	_difficulty = PlayerPrefs.standard_difficulty
	var any_fits: bool = false
	for i: int in GameRules.TEAM_SIZE_OPTIONS.size():
		var fits: bool = StandardGame.fits(players, GameRules.TEAM_SIZE_OPTIONS[i])
		_sizes.segment(i).disabled = not fits
		if fits and not any_fits and not StandardGame.fits(players, _team_size):
			_team_size = GameRules.TEAM_SIZE_OPTIONS[i]
		any_fits = any_fits or fits
	_start_btn.disabled = not any_fits
	_sizes.select(GameRules.TEAM_SIZE_OPTIONS.find(_team_size))
	_levels.select(_difficulty)
	_open_switch.set_pressed_no_signal(PlayerPrefs.standard_open)
	_note.text = tr(&"PLAY_BOTS_RULES") if any_fits else tr(&"PLAY_BOTS_TOO_MANY")
	_show_over(background, _start_btn if any_fits else null)


func _row(key: StringName, control: Control) -> OptionsRow:
	return OptionsRow.new(tr(key), tr(key + &"_NOTE"), control, OptionsRow.Impact.UNRATED, _LABEL_PX)
