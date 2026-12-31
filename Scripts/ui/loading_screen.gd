class_name LoadingScreen
extends CanvasLayer

signal cancel_pressed

var _status_label: Label = null
var _subtitle_label: Label = null
var _cancel_btn: Button = null
var _base_status: String = ""
var _dot_timer: float = 0.0
var _dot_count: int = 0

func _ready() -> void:
	layer = 100
	_build_ui()
	visible = false

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.07, 0.10, 1.0)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 20)
	center.add_child(vbox)

	var title := Label.new()
	title.text = "Mitts"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	MenuStyle.apply_heading(title, 64)
	vbox.add_child(title)

	_subtitle_label = Label.new()
	_subtitle_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle_label.add_theme_font_size_override("font_size", 18)
	_subtitle_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.60, 1.0))
	vbox.add_child(_subtitle_label)

	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 12)
	vbox.add_child(spacer)

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 22)
	_status_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.90, 1.0))
	vbox.add_child(_status_label)

	_cancel_btn = Button.new()
	_cancel_btn.text = "Cancel"
	_cancel_btn.custom_minimum_size = Vector2(200, 48)
	_cancel_btn.add_theme_font_size_override("font_size", 20)
	_cancel_btn.pressed.connect(func() -> void: cancel_pressed.emit())
	SoundManager.wire_button(_cancel_btn)
	var cancel_container := CenterContainer.new()
	cancel_container.add_child(_cancel_btn)
	vbox.add_child(cancel_container)

# Nothing else on the screen can be pressed, and what is behind it must not be.
func _focus_cancel() -> void:
	for side: Side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		_cancel_btn.set_focus_neighbor(side, ^".")
	ControllerNav.grab_focus(_cancel_btn)


func _process(delta: float) -> void:
	if not visible:
		return
	_dot_timer += delta
	if _dot_timer >= 0.4:
		_dot_timer = 0.0
		_dot_count = (_dot_count + 1) % 4
		_status_label.text = _base_status + ".".repeat(_dot_count)

# On the way to somebody else's machine, or back from one.
func show_travel(where: String, status: String) -> void:
	_subtitle_label.text = where
	set_status(status)
	visible = true
	_focus_cancel()


func set_status(text: String) -> void:
	_base_status = text
	_dot_count = 0
	_dot_timer = 0.0
	_status_label.text = text
