class_name PracticeResults
extends MenuModal

# The end of a tutorial or a drill: how it went, over what to do next. Closing
# it with nothing picked is leaving.

signal left

const _WIDTH: float = 640.0

var _marks: PracticeMarks = null
var _headline: Label = null
var _line: Label = null
var _choices: MenuPlateList = null


func _init(title: String, note: String = "") -> void:
	super()
	_title.text = title
	_note.text = note
	_body.custom_minimum_size.x = _WIDTH
	_headline = LobbyRosterRow.label(76, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
	_headline.uppercase = true
	_body.add_child(_headline)
	_marks = PracticeMarks.new()
	_body.add_child(_marks)
	_line = LobbyRosterRow.label(20, MenuStyle.TEXT_BODY, MenuStyle.UI_FONT)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.add_child(_line)
	_choices = MenuPlateList.new()
	_body.add_child(_choices)


# The first one added is what the pad lands on.
func add_choice(plate: MenuPlate, picked: Callable) -> void:
	plate.pressed.connect(func() -> void:
		dismiss()
		picked.call())
	_choices.add_plate(plate)


func open(headline: String, line: String, results: Array[bool] = []) -> void:
	_headline.text = headline
	_line.text = line
	_line.visible = not line.is_empty()
	_marks.show_results(results, results.size(), false)
	_marks.visible = not results.is_empty()
	_show_over(null, _choices.get_child(0) as Control)


# Down, with something picked.
func dismiss() -> void:
	super.close()


func close() -> void:
	if not visible:
		return
	dismiss()
	left.emit()
