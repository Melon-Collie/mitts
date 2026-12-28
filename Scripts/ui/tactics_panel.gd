class_name TacticsPanel
extends VBoxContainer

# A team's four systems (AITeamTactics), a row a phase, and under them what the
# one picked on the lit row does.

signal picked(tactics: AITeamTactics)

const _LABEL_PX: float = 190.0
const _CONTROL_PX: float = 420.0
const _ABOUT_PX: float = 84.0
const _LOCKED_ALPHA: float = 0.6
const _PHASE_KEYS: Dictionary[String, StringName] = {
	"neutral_zone": &"TACTICS_NEUTRAL_ZONE", "forecheck": &"TACTICS_FORECHECK",
	"defensive_zone": &"TACTICS_DEFENSIVE_ZONE", "power_play": &"TACTICS_POWER_PLAY",
}
# What each system does, in AITeamTactics.NAMES' order.
const _ABOUT_KEYS: Dictionary[String, Array] = {
	"neutral_zone": [&"TACTICS_NEUTRAL_ZONE_0", &"TACTICS_NEUTRAL_ZONE_1",
			&"TACTICS_NEUTRAL_ZONE_2"],
	"forecheck": [&"TACTICS_FORECHECK_0", &"TACTICS_FORECHECK_1"],
	"defensive_zone": [&"TACTICS_DEFENSIVE_ZONE_0", &"TACTICS_DEFENSIVE_ZONE_1",
			&"TACTICS_DEFENSIVE_ZONE_2"],
	"power_play": [&"TACTICS_POWER_PLAY_0", &"TACTICS_POWER_PLAY_1"],
}
# The systems whose name is a word; the rest are numbers in any language.
const _NAME_KEYS: Dictionary[String, StringName] = {
	"hybrid": &"TACTICS_HYBRID", "man": &"TACTICS_MAN", "box+1": &"TACTICS_BOX",
	"umbrella": &"TACTICS_UMBRELLA",
}

# By phase, as AITeamTactics.NAMES has them: the system picked.
var _systems: Dictionary = {}
var _strips: Dictionary[String, PickStrip] = {}
var _rows: Dictionary[String, OptionsRow] = {}
var _lit_phase: String = ""
var _mark: Color = MenuStyle.TEAL
var _about: Label = null


func _init() -> void:
	add_theme_constant_override(&"separation", 3)


func _ready() -> void:
	for phase: String in AITeamTactics.NAMES:
		var titles: Array[String] = []
		for system: String in AITeamTactics.NAMES[phase]:
			titles.append(tr(_NAME_KEYS[system]) if _NAME_KEYS.has(system) else system)
		var strip := PickStrip.new(titles, _CONTROL_PX)
		strip.picked.connect(_on_picked.bind(phase))
		var row := OptionsRow.new(tr(phase_key(phase)), "", strip, OptionsRow.Impact.UNRATED,
				_LABEL_PX)
		row.reached.connect(func(_row: OptionsRow) -> void: _light(phase))
		_strips[phase] = strip
		_rows[phase] = row
		add_child(row)
	_about = LobbyRosterRow.label(17, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_about.custom_minimum_size.y = _ABOUT_PX
	_about.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	add_child(_about)
	_lit_phase = AITeamTactics.NAMES.keys()[0]


static func phase_key(phase: String) -> StringName:
	return _PHASE_KEYS[phase]


static func about_key(phase: String, system: int) -> StringName:
	return _ABOUT_KEYS[phase][system]


# `mark` is the color of the lit row's edge.
func show_tactics(tactics: AITeamTactics, may_edit: bool, mark: Color) -> void:
	_systems = tactics.to_dict()
	_mark = mark
	for phase: String in _strips:
		_strips[phase].select(_index(phase))
		_strips[phase].modulate.a = 1.0 if may_edit else _LOCKED_ALPHA
		for i: int in AITeamTactics.NAMES[phase].size():
			_strips[phase].segment(i).disabled = not may_edit
	_light(_lit_phase)


# What the pad lands on: the system picked for the first phase.
func first_control() -> Control:
	var phase: String = AITeamTactics.NAMES.keys()[0]
	return _strips[phase].segment(_index(phase))


func _index(phase: String) -> int:
	return AITeamTactics.NAMES[phase].find(_systems[phase])


func _light(phase: String) -> void:
	_rows[_lit_phase].set_lit(false, _mark)
	_lit_phase = phase
	_rows[phase].set_lit(true, _mark)
	_about.text = tr(about_key(phase, _index(phase)))


func _on_picked(system: int, phase: String) -> void:
	_systems[phase] = AITeamTactics.NAMES[phase][system]
	_light(phase)
	picked.emit(AITeamTactics.from_dict(_systems))
