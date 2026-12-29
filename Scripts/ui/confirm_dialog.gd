class_name ConfirmDialog
extends CanvasLayer

# A yes-or-no question over a menu. Escape answers no.

signal confirmed
signal cancelled

var _card: QuestionCard = null
var _yes_btn: Button = null
var _no_btn: Button = null
# Controller focus scope, captured per open(): the menu behind us (focus is
# walled off there while we're up) and the control focus returns to on close.
var _focus_background: Control = null
var _focus_restore: Control = null


func _ready() -> void:
	layer = 22
	visible = false
	_card = QuestionCard.new()
	add_child(_card)
	_yes_btn = _card.add_answer(_on_confirm)
	_no_btn = _card.add_answer(_on_cancel)


# `yes` names what happens ("Exit Game"), and `note` what else it costs; `no` is
# Cancel unless given. `background` is the menu this covers; pass it so the D-pad
# can't walk onto the buttons behind the scrim. Focus lands on the no, the safe
# default, and returns to whatever was focused when the question was raised.
func open(question: String, yes: String, background: Control = null, note: String = "",
		no: String = "") -> void:
	_card.ask(question, note)
	_yes_btn.text = yes
	_no_btn.text = no if not no.is_empty() else tr(&"EDITOR_CANCEL")
	_focus_background = background
	_focus_restore = ControllerNav.focus_owner(self)
	visible = true
	ControllerNav.open_modal(_focus_background, self, _no_btn)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		_on_cancel()
		get_viewport().set_input_as_handled()


func _on_confirm() -> void:
	_close()
	confirmed.emit()


func _on_cancel() -> void:
	_close()
	cancelled.emit()


func _close() -> void:
	visible = false
	ControllerNav.close_modal(_focus_background, _focus_restore)
	_focus_background = null
	_focus_restore = null
