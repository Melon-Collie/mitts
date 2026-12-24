class_name SideMenuItem
extends Button

# Something the side menu can have selected: the player card or a row. It says
# when the pointer or the focus comes and goes; the menu decides which one item
# is lit (set_lit), so a hovered row and a focused one are never lit together.

signal pointed(item: SideMenuItem)
signal unpointed(item: SideMenuItem)

const _LIGHT_S: float = 0.14

var _light: Tween = null


func _init() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var bare := StyleBoxEmpty.new()
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed",
			&"disabled", &"focus"]:
		add_theme_stylebox_override(state, bare)
	SoundManager.wire_button(self)
	mouse_entered.connect(func() -> void: pointed.emit(self))
	mouse_exited.connect(func() -> void: unpointed.emit(self))
	focus_entered.connect(_on_focus_entered)
	focus_exited.connect(func() -> void: unpointed.emit(self))


func set_lit(lit: bool) -> void:
	if _light != null:
		_light.kill()
	_light = create_tween().set_parallel()
	_light.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tween_light(_light, lit)


func _on_focus_entered() -> void:
	if ControllerNav.active():
		SoundManager.play_ui(SoundManager.Sound.UI_HOVER)
	pointed.emit(self)


# Overridden: adds what lighting up (or going out) moves to `tween`.
func _tween_light(_tween: Tween, _lit: bool) -> void:
	pass
