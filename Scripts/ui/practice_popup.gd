class_name PracticePopup
extends MenuModal

# Picks a tutorial from the course, or a drill. Both lists come from their
# registries, so a new entry there is a new line here.

signal tutorial_picked(id: String)
signal drill_picked(id: String)

const _WIDTH: float = 520.0

var _rows: VBoxContainer = null


func _init() -> void:
	super()
	layer = 21
	_close_on_outside_click()
	_body.custom_minimum_size.x = _WIDTH
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override(&"separation", 8)
	_body.add_child(_rows)


# Lands the pad on the first part not done yet.
func open_tutorials(background: Control) -> void:
	_clear()
	_title.text = tr(&"MENU_TUTORIAL")
	var ids: Array[String] = TutorialRegistry.ALL_IDS
	var next: Button = null
	for i: int in ids.size():
		var id: String = ids[i]
		var done: bool = PlayerPrefs.is_tutorial_complete(id)
		var plate := MenuPlate.new(str(i + 1), tr(TutorialRegistry.display_name_key(id)),
				tr(&"MENU_TUTORIAL_DONE") if done else "")
		plate.pressed.connect(func() -> void:
			close()
			tutorial_picked.emit(id))
		_rows.add_child(plate)
		if next == null and not done:
			next = plate
	_show_over(background, next if next != null else _first_row())


func open_drills(background: Control) -> void:
	_clear()
	_title.text = tr(&"MENU_DRILLS")
	for id: String in DrillRegistry.ALL_IDS:
		var plate := MenuPlate.new("", tr(DrillRegistry.display_name_key(id)))
		plate.pressed.connect(func() -> void:
			close()
			drill_picked.emit(id))
		_rows.add_child(plate)
	_show_over(background, _first_row())


func _first_row() -> Button:
	return _rows.get_child(0) as Button


func _clear() -> void:
	for row: Node in _rows.get_children():
		_rows.remove_child(row)
		row.queue_free()
