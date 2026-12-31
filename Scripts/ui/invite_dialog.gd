class_name InviteDialog
extends CanvasLayer

# Whether to leave what the player is doing for the friend whose invite he accepted,
# and whether his party comes too. It is over whatever scene is up, and stays while
# one replaces another. Escape stays put.

const _NOTES: Dictionary[PartyInviteRules.Question, StringName] = {
	PartyInviteRules.Question.LEAVE_GAME: &"INVITE_LEAVE_GAME",
	PartyInviteRules.Question.LEAVE_PARTY: &"INVITE_LEAVE_PARTY",
	PartyInviteRules.Question.BRING_PARTY: &"INVITE_BRING_PARTY",
}

var _card: QuestionCard = null
var _bring_btn: Button = null
var _go_btn: Button = null
var _stay_btn: Button = null
var _go: Callable = Callable()
var _bring: Callable = Callable()
var _was_blocked: bool = false


func _ready() -> void:
	# Over the loading screen too, and in a paused match.
	layer = 101
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	get_tree().scene_changed.connect(_on_scene_changed)


# `ends_a_match`: others are playing on this machine.
func ask(question: PartyInviteRules.Question, ends_a_match: bool, go: Callable,
		bring: Callable) -> void:
	_go = go
	_bring = bring
	if not visible:
		_was_blocked = GameManager.is_input_blocked()
	_build()
	var note: String = tr(_NOTES[question])
	if ends_a_match:
		note += " " + tr(&"CONFIRM_ENDS_FOR_ALL")
	_card.ask(tr(&"INVITE_QUESTION"), note)
	var may_bring: bool = question == PartyInviteRules.Question.BRING_PARTY
	_bring_btn.visible = may_bring
	_go_btn.text = tr(&"INVITE_GO_ALONE" if may_bring else &"INVITE_GO")
	visible = true
	GameManager.set_input_blocked(true)
	ControllerNav.grab_focus(_stay_btn)


# Anew for each question: the card wears the player's club, which he can change.
func _build() -> void:
	if _card != null:
		_card.queue_free()
	_card = QuestionCard.new()
	add_child(_card)
	_bring_btn = _card.add_answer(func() -> void: _close(_bring))
	_go_btn = _card.add_answer(func() -> void: _close(_go))
	_stay_btn = _card.add_answer(_stay)
	_bring_btn.text = tr(&"INVITE_BRING")
	_stay_btn.text = tr(&"INVITE_STAY")
	# Nothing walls off the scene behind, so the pad is kept to the row.
	for btn: Button in [_bring_btn, _go_btn, _stay_btn]:
		btn.focus_neighbor_top = ^"."
		btn.focus_neighbor_bottom = ^"."
	_stay_btn.focus_neighbor_right = ^"."


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		_stay()
		get_viewport().set_input_as_handled()


func _stay() -> void:
	_close(Callable())


func _close(then: Callable) -> void:
	visible = false
	GameManager.set_input_blocked(_was_blocked)
	if then.is_valid():
		then.call()


# Whatever menu had the input is gone with its scene.
func _on_scene_changed() -> void:
	_was_blocked = false
	if visible:
		GameManager.set_input_blocked(true)
