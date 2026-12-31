extends GutTest

# What a player who accepts an invite is offered, and that the game does not hear his
# answer.

const Question = PartyInviteRules.Question

var _dialog: InviteDialog = null
var _answered: Array[String] = []


func before_each() -> void:
	_answered = []
	GameManager.set_input_blocked(false)
	_dialog = InviteDialog.new()
	add_child_autofree(_dialog)


func after_each() -> void:
	GameManager.set_input_blocked(false)


func _ask(question: Question) -> void:
	_dialog.ask(question, false, func() -> void: _answered.append("go"),
			func() -> void: _answered.append("bring"))


func _button(field: String) -> Button:
	return _dialog.get(field) as Button


func test_only_a_leader_can_bring_everyone() -> void:
	for question: Question in [Question.LEAVE_GAME, Question.LEAVE_PARTY, Question.BRING_PARTY]:
		_ask(question)
		assert_eq(_button("_bring_btn").visible, question == Question.BRING_PARTY)


func test_each_answer_does_what_it_says() -> void:
	_ask(Question.BRING_PARTY)
	_button("_bring_btn").pressed.emit()
	_ask(Question.BRING_PARTY)
	_button("_go_btn").pressed.emit()
	_ask(Question.BRING_PARTY)
	_button("_stay_btn").pressed.emit()
	assert_eq(_answered, ["bring", "go"] as Array[String])
	assert_false(_dialog.visible)


func test_escape_stays() -> void:
	_ask(Question.LEAVE_GAME)
	var escape := InputEventAction.new()
	escape.action = &"ui_cancel"
	escape.pressed = true
	_dialog.call("_unhandled_input", escape)
	assert_false(_dialog.visible)
	assert_eq(_answered, [] as Array[String])


func test_the_skater_is_still_while_it_is_up() -> void:
	_ask(Question.LEAVE_GAME)
	assert_true(GameManager.is_input_blocked())
	_button("_stay_btn").pressed.emit()
	assert_false(GameManager.is_input_blocked())


func test_a_menu_behind_it_keeps_the_input() -> void:
	GameManager.set_input_blocked(true)
	_ask(Question.LEAVE_GAME)
	_ask(Question.LEAVE_GAME)
	_button("_stay_btn").pressed.emit()
	assert_true(GameManager.is_input_blocked())


func test_a_menu_gone_with_its_scene_does_not() -> void:
	GameManager.set_input_blocked(true)
	_ask(Question.LEAVE_GAME)
	_dialog.call("_on_scene_changed")
	assert_true(GameManager.is_input_blocked(), "still asking")
	_button("_stay_btn").pressed.emit()
	assert_false(GameManager.is_input_blocked())
