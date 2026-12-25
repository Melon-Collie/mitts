class_name TutorialHUD
extends CanvasLayer

# A tutorial's screen: the PracticeCard with the step being taught, the call when
# one is done, and what comes next at the end. TutorialManager drives it; its
# prose may hold PracticeCard.key_name lettering.

signal skip_pressed
signal reset_pressed

const COMPLETE_FLASH_S: float = 0.6
const HINT_DELAY_S: float = 8.0

var _tutorial_id: String = ""
var _card: PracticeCard = null
var _step: Label = null
var _title: Label = null
var _instruction: RichTextLabel = null
var _objective: Label = null
var _alert: RichTextLabel = null
var _hint: RichTextLabel = null
var _call: PracticeCall = null
var _results: PracticeResults = null
var _exit_confirm: ConfirmDialog = null


func _init(tutorial_id: String) -> void:
	# Over the match HUD, under the pause menu.
	layer = 10
	_tutorial_id = tutorial_id


func _ready() -> void:
	_card = PracticeCard.new(_part_name(_tutorial_id), _part_number(_tutorial_id))
	add_child(_card)
	_step = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	_card.body.add_child(_step)
	_title = LobbyRosterRow.label(34, MenuStyle.BROADCAST_CREAM, MenuStyle.display_font_spaced())
	_title.uppercase = true
	_card.body.add_child(_title)
	_instruction = PracticeCard.prose(19, MenuStyle.TEXT_BODY)
	_card.body.add_child(_instruction)
	_objective = LobbyRosterRow.label(22, MenuStyle.TEAL_HOVER, MenuStyle.NAME_FONT)
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card.body.add_child(_objective)
	_alert = PracticeCard.prose(18, MenuStyle.GOLD)
	_card.body.add_child(_alert)
	_hint = PracticeCard.prose(16, MenuStyle.TEXT_DIM)
	_card.body.add_child(_hint)
	_card.add_action(tr(&"TUTORIAL_RESET"), reset_pressed.emit)
	_card.add_action(tr(&"PRACTICE_SKIP"), skip_pressed.emit)
	_card.add_action(tr(&"TUTORIAL_EXIT_YES"), _show_exit_confirm)
	_call = PracticeCall.new()
	add_child(_call)
	_build_results()
	_exit_confirm = ConfirmDialog.new()
	_exit_confirm.confirmed.connect(_on_exit_confirmed)
	add_child(_exit_confirm)


# The next part leads; free play is the way out of the course.
func _build_results() -> void:
	_results = PracticeResults.new(_part_name(_tutorial_id), _part_number(_tutorial_id))
	var next_id: String = TutorialRegistry.get_next_id(_tutorial_id)
	if not next_id.is_empty():
		_results.add_choice(MenuPlate.new(str(TutorialRegistry.sequence_position(next_id)),
				_part_name(next_id),
				tr(TutorialRegistry.display_name_key(next_id) + PracticePopup.LINE_SUFFIX),
				tr(&"MENU_TUTORIAL_NEXT")), _on_continue_to_tutorial.bind(next_id))
	_results.add_choice(MenuPlate.new("", tr(&"GAME_OVER_RETURN_FREE_PLAY")), _exit_to_free_play)
	_results.left.connect(_exit_to_free_play)
	add_child(_results)


func _part_name(id: String) -> String:
	return tr(TutorialRegistry.display_name_key(id))


func _part_number(id: String) -> String:
	return tr(&"TUTORIAL_PART_N_OF_M") % [TutorialRegistry.sequence_position(id),
			TutorialRegistry.ALL_IDS.size()]


# ── Public API ────────────────────────────────────────────────────────────────

# A fresh card for a step, or for a new part of it; set_copy has its words.
func set_step(index: int, total: int) -> void:
	_show_steps_done(index, total, true)
	_step.text = tr(&"TUTORIAL_STEP") % [index + 1, total]
	_hint.visible = false
	_call.visible = false
	set_objective("")
	clear_alert()


func set_copy(title: String, instruction: String, hint: String) -> void:
	_title.text = title
	_instruction.text = instruction
	_hint.text = hint


# The goal or the count under the instruction ("Strips — 1 / 3").
func set_objective(text: String) -> void:
	_objective.text = text
	_objective.visible = not text.is_empty()


# What to put right now, as against the hint, which waits.
func set_alert(text: String) -> void:
	if text != _alert.text:
		_alert.text = text
	_alert.visible = not text.is_empty()


func has_alert() -> bool:
	return _alert.visible


func clear_alert() -> void:
	set_alert("")


func show_hint() -> void:
	_hint.visible = not _hint.text.is_empty()


# `done` steps of `total` are behind the player.
func flash_complete(done: int, total: int) -> void:
	_show_steps_done(done, total, false)
	_call.show_call(tr(&"TUTORIAL_STEP_DONE"), true)


func show_tutorial_complete() -> void:
	_card.visible = false
	_call.visible = false
	var last: bool = TutorialRegistry.get_next_id(_tutorial_id).is_empty()
	_results.open(tr(&"TUTORIAL_COMPLETE"), tr(&"TUTORIAL_ALL_DONE") if last else "")


func _show_steps_done(done: int, total: int, current: bool) -> void:
	var results: Array[bool] = []
	results.resize(done)
	results.fill(true)
	_card.marks.show_results(results, total, current)


# ── Leaving ───────────────────────────────────────────────────────────────────

func _exit_to_free_play() -> void:
	NetworkManager.is_tutorial_mode = false
	GameManager.return_to_free_play()


# _exit_to_free_play's teardown, into the rink again with the next part staged.
func _on_continue_to_tutorial(next_id: String) -> void:
	NetworkManager.is_tutorial_mode = false
	GameManager.on_scene_exit()
	NetworkManager.reset()
	NetworkManager.start_tutorial(next_id)
	get_tree().change_scene_to_file(Constants.SCENE_HOCKEY)


func _show_exit_confirm() -> void:
	_exit_confirm.open(tr(&"TUTORIAL_EXIT_ASK"), tr(&"TUTORIAL_EXIT_YES"), _card,
			tr(&"TUTORIAL_EXIT_NOTE"), tr(&"TUTORIAL_EXIT_NO"))


func _on_exit_confirmed() -> void:
	# Leaving counts as done, so the next launch does not route back into it.
	PlayerPrefs.mark_tutorial_complete(_tutorial_id)
	# Course-complete achievement check (no-op until every tutorial is done).
	GameManager.notify_tutorial_completed()
	_exit_to_free_play()
