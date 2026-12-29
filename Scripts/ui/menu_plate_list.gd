class_name MenuPlateList
extends VBoxContainer

# A column of MenuPlates that lights one at a time, whichever the pointer or the
# pad reached last.

const _GAP_PX: int = 6

var _lit: SideMenuItem = null


func _init() -> void:
	add_theme_constant_override(&"separation", _GAP_PX)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func add_plate(plate: MenuPlate) -> void:
	plate.pointed.connect(_light)
	plate.unpointed.connect(func(item: SideMenuItem) -> void:
		if item == _lit:
			_light(null))
	add_child(plate)


func clear() -> void:
	_lit = null
	for plate: Node in get_children():
		remove_child(plate)
		plate.queue_free()


func _light(item: SideMenuItem) -> void:
	if item == _lit:
		return
	# A plate taken out of the list reports the pointer leaving on its way.
	if _lit != null and _lit.is_inside_tree():
		_lit.set_lit(false)
	_lit = item
	if item != null and item.is_inside_tree():
		item.set_lit(true)
