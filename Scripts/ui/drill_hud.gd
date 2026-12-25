class_name DrillHUD
extends CanvasLayer

# A practice drill's screen: the PracticeCard with the score and every attempt so
# far, the call after each one, and the results. The words are the drill's rows in
# locale/translations.csv: its display-name key with each of COPY_SUFFIXES on it.
# The drill's manager drives it.

signal retry_pressed
signal exit_pressed
# Gives up on the attempt being taken, for a drill where one can go wrong with
# the puck out of reach (enable_skip).
signal skip_pressed

const COPY_SUFFIXES: Array[StringName] = [&"_HINT", &"_NOUN", &"_ATTEMPT", &"_MAKE", &"_MISS",
	&"_ALL", &"_MOST", &"_SOME", &"_NONE"]

# The drill's display-name key.
var _name_key: String = ""
var _card: PracticeCard = null
var _score: Label = null
var _attempt: Label = null
var _called: Label = null
var _call: PracticeCall = null
var _results: PracticeResults = null
var _taken: Array[bool] = []


func _init(drill_id: String) -> void:
	# Over the match HUD, under the pause menu.
	layer = 10
	_name_key = DrillRegistry.display_name_key(drill_id)


func _ready() -> void:
	_card = PracticeCard.new(tr(_name_key))
	add_child(_card)
	var tally := HBoxContainer.new()
	tally.add_theme_constant_override(&"separation", 16)
	_card.body.add_child(tally)
	_score = LobbyRosterRow.label(64, MenuStyle.BROADCAST_CREAM, MenuStyle.DISPLAY_FONT)
	tally.add_child(_score)
	var about: VBoxContainer = LobbyRosterRow.column()
	tally.add_child(about)
	var noun: Label = LobbyRosterRow.label(20, MenuStyle.BROADCAST_CREAM, MenuStyle.NAME_FONT)
	noun.text = _copy(&"_NOUN")
	about.add_child(noun)
	_attempt = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	about.add_child(_attempt)
	_called = LobbyRosterRow.label(28, MenuStyle.GOLD, MenuStyle.display_font_spaced())
	_called.uppercase = true
	_called.visible = false
	_card.body.add_child(_called)
	var hint: RichTextLabel = PracticeCard.prose(16, MenuStyle.TEXT_DIM)
	hint.text = _copy(&"_HINT")
	_card.body.add_child(hint)
	_call = PracticeCall.new()
	add_child(_call)
	_build_results()


func _build_results() -> void:
	_results = PracticeResults.new(tr(_name_key))
	_results.add_choice(MenuPlate.new("", tr(&"DRILL_TRY_AGAIN")), retry_pressed.emit)
	_results.add_choice(MenuPlate.new("", tr(&"GAME_OVER_RETURN_FREE_PLAY")), exit_pressed.emit)
	_results.left.connect(exit_pressed.emit)
	add_child(_results)


func enable_skip() -> void:
	_card.add_action(tr(&"PRACTICE_SKIP"), skip_pressed.emit)


# What this attempt asks for: the lit target, the pass being staged.
func show_called(text: String) -> void:
	_called.text = text
	_called.visible = true


func set_progress(attempt_number: int, total: int, makes: int) -> void:
	if attempt_number == 1:
		_taken.clear()
	_count_skipped(attempt_number - 1)
	_card.visible = true
	_call.visible = false
	_card.marks.show_results(_taken, total, true)
	_score.text = str(makes)
	_attempt.text = _copy(&"_ATTEMPT") % [attempt_number, total]


func flash_result(made: bool, makes: int, total: int) -> void:
	_taken.append(made)
	_card.marks.show_results(_taken, total, false)
	_score.text = str(makes)
	_call.show_call(_copy(&"_MAKE" if made else &"_MISS"), made)


func show_results(makes: int, total: int) -> void:
	_count_skipped(total)
	_card.visible = false
	_call.visible = false
	_results.open("%d / %d" % [makes, total], _copy(verdict(makes, total)), _taken)


# Which of the drill's lines sums up the score.
static func verdict(makes: int, total: int) -> StringName:
	if makes == total:
		return &"_ALL"
	if makes == 0:
		return &"_NONE"
	return &"_MOST" if makes * 2 >= total else &"_SOME"


# A skipped attempt gets no call, and counts as a miss.
func _count_skipped(attempts: int) -> void:
	while _taken.size() < attempts:
		_taken.append(false)


func _copy(suffix: StringName) -> String:
	return tr(_name_key + suffix)
