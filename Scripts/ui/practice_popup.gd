class_name PracticePopup
extends MenuModal

# Picks a tutorial from the course, or a drill. Both lists come from their
# registries, so a new entry there is a new line here.

signal tutorial_picked(id: String)
signal drill_picked(id: String)

# A part's name key with this on the end is the line about it.
const LINE_SUFFIX: StringName = &"_LINE"

const _WIDTH: float = 720.0

var _rows: MenuPlateList = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_body.custom_minimum_size.x = _WIDTH
	_rows = MenuPlateList.new()
	_body.add_child(_rows)


# Lands the pad on the first part not done yet.
func open_tutorials(background: Control) -> void:
	_rows.clear()
	_title.text = tr(&"MENU_TUTORIAL")
	var ids: Array[String] = TutorialRegistry.ALL_IDS
	var next: Button = null
	for i: int in ids.size():
		var id: String = ids[i]
		var done: bool = PlayerPrefs.is_tutorial_complete(id)
		var is_next: bool = next == null and not done
		var note: String = ""
		if done:
			note = tr(&"MENU_TUTORIAL_DONE")
		elif is_next:
			note = tr(&"MENU_TUTORIAL_NEXT")
		var name_key: String = TutorialRegistry.display_name_key(id)
		var plate := MenuPlate.new(str(i + 1), tr(name_key), tr(name_key + LINE_SUFFIX), note)
		plate.pressed.connect(func() -> void:
			close()
			tutorial_picked.emit(id))
		_rows.add_plate(plate)
		if is_next:
			next = plate
	_show_over(background, next if next != null else _first_row())


func open_drills(background: Control) -> void:
	_rows.clear()
	_title.text = tr(&"MENU_DRILLS")
	for id: String in DrillRegistry.ALL_IDS:
		var name_key: String = DrillRegistry.display_name_key(id)
		var plate := MenuPlate.new("", tr(name_key), tr(name_key + LINE_SUFFIX))
		plate.pressed.connect(func() -> void:
			close()
			drill_picked.emit(id))
		_rows.add_plate(plate)
	_show_over(background, _first_row())


func _first_row() -> Button:
	return _rows.get_child(0) as Button

