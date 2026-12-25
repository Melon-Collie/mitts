class_name ClubPickerPopup
extends MenuModal

# Picks a club for one side of the lobby. Choosing one closes it.

signal picked(club: int)

var _grid: ClubGrid = null


func _init() -> void:
	super()
	_grid = ClubGrid.new()
	_grid.picked.connect(_on_picked)
	_body.add_child(_grid)


func open(title: String, note: String, club: int, background: Control) -> void:
	_title.text = title
	_note.text = note
	_grid.select(club)
	_show_over(background, _grid.button(club))


func _on_picked(club: int) -> void:
	close()
	picked.emit(club)
