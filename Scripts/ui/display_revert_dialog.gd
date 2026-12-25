class_name DisplayRevertDialog
extends CanvasLayer

# Post-apply safety net for display changes. After a window mode / resolution /
# monitor switch, this asks "Keep these display settings?" with a live countdown
# and auto-reverts when it hits zero — so a pick that blanks or mis-sizes the
# screen recovers on its own without the player needing to see the buttons. The
# revert action is supplied by the caller (OptionsPanel) as a Callable; this
# dialog only owns the countdown and the choice. Frees itself on resolution.


const _REVERT_DEFAULT_SECONDS: float = 15.0

var _card: QuestionCard = null
var _keep_btn: Button = null
var _remaining: float = 0.0
var _on_revert: Callable = Callable()
# Controller focus scope: the Options panel underneath (walled off while we're
# up) and the control focus returns to once we resolve.
var _focus_background: Control = null
var _focus_restore: Control = null


func _ready() -> void:
	layer = 23  # above ConfirmDialog (22) and the Options overlay
	_card = QuestionCard.new()
	add_child(_card)
	_keep_btn = _card.add_answer(_on_keep)
	_keep_btn.text = tr(&"DISPLAY_REVERT_KEEP")
	_card.add_answer(_do_revert).text = tr(&"DISPLAY_REVERT_NOW")
	_card.ask(tr(&"DISPLAY_REVERT_ASK"))
	visible = false
	set_process(false)


# `background` is the Options panel this covers; pass it so the pad lands on Keep
# and can't step back onto the options behind — a display change the player can
# only confirm with the mouse is a trap on a controller (the timeout would revert
# a setting they actually wanted).
func open(seconds: float, on_revert: Callable, background: Control = null) -> void:
	_remaining = seconds if seconds > 0.0 else _REVERT_DEFAULT_SECONDS
	_on_revert = on_revert
	_focus_background = background
	_focus_restore = ControllerNav.focus_owner(self)
	_update_count()
	visible = true
	set_process(true)
	ControllerNav.open_modal(_focus_background, self, _keep_btn)


func _process(delta: float) -> void:
	_remaining -= delta
	if _remaining <= 0.0:
		_do_revert()
		return
	_update_count()


func _update_count() -> void:
	_card.set_note(tr(&"DISPLAY_REVERT_COUNT") % ceili(_remaining))


# Escape reverts — the safe default, matching the auto-timeout, since a player
# who can't read the dialog can still mash it to recover.
func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		_do_revert()
		get_viewport().set_input_as_handled()


func _on_keep() -> void:
	_close()
	queue_free()


func _do_revert() -> void:
	_close()
	if _on_revert.is_valid():
		_on_revert.call()
	queue_free()


func _close() -> void:
	set_process(false)
	visible = false
	ControllerNav.close_modal(_focus_background, _focus_restore)
