class_name SeasonSetupPopup
extends TournamentSetupPopup
## TournamentSetupPopup for a season: it also asks how many games to play before
## the playoffs. `length` holds the answer when start_pressed fires.

const _LENGTHS_PX: float = 640.0
const _LENGTH_NOTES: Dictionary[int, StringName] = {
	6: &"SEASON_LENGTH_6_NOTE",
	11: &"SEASON_LENGTH_11_NOTE",
	22: &"SEASON_LENGTH_22_NOTE",
	44: &"SEASON_LENGTH_44_NOTE",
}

var length: int = SeasonRules.DEFAULT_LENGTH

var _lengths: PickStrip = null
var _length_note: Label = null
var _clock_note: Label = null


func open() -> void:
	length = SeasonRules.DEFAULT_LENGTH
	super()
	_lengths.select(SeasonRules.LENGTHS.find(length))
	_show_length()


func _title() -> String:
	return tr(&"SEASON_NEW")


func _start_text() -> String:
	return tr(&"SEASON_SETUP_START")


func _way_key() -> StringName:
	return &"SEASON_SETUP_LENGTH"


func _build_way(way: VBoxContainer) -> void:
	var names: Array[String] = []
	for games: int in SeasonRules.LENGTHS:
		names.append(str(games))
	_lengths = PickStrip.new(names, _LENGTHS_PX)
	_lengths.picked.connect(func(index: int) -> void:
		length = SeasonRules.LENGTHS[index]
		_show_length())
	way.add_child(_lengths)
	_length_note = _way_note("")
	way.add_child(_length_note)
	_clock_note = _way_note("")
	way.add_child(_clock_note)


func _on_settings_changed(num_periods: int, period_duration: float, ot_enabled: bool,
		rule_set: int, team_size: int, bot_difficulty: int, goalie_difficulty: int,
		fighting: bool, drop_in: bool) -> void:
	super(num_periods, period_duration, ot_enabled, rule_set, team_size, bot_difficulty,
			goalie_difficulty, fighting, drop_in)
	_show_length()


func _show_length() -> void:
	_length_note.text = "%s %s" % [tr(_LENGTH_NOTES[length]), tr(&"SEASON_SETUP_NOTE")]
	var minutes: int = roundi(length * _draft.num_periods * _draft.period_duration / 60.0)
	_clock_note.text = tr(&"SEASON_SETUP_CLOCK") % [floori(minutes / 60.0), minutes % 60]
