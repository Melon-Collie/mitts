class_name GoalGifPicker
extends MenuModal

# "Save a goal as a GIF": a plate per goal of the match, in scoring order.
# Picking one hands its index up; the goal then airs again while it is captured,
# behind the game-over screen (GameManager.save_goal_gif) or in the replay viewer
# (ReplayGoalSaver).

signal goal_picked(index: int)
signal closed

const _WIDTH: float = 640.0
const _CREST_PX: float = 56.0
# Past this the list scrolls.
const _LIST_MAX_HEIGHT: float = 512.0

var _plates: MenuPlateList = null
var _scroll: ScrollContainer = null


func _init() -> void:
	super()
	# Over the game-over screen, under the pause menu that Escape opens once this
	# has closed.
	layer = 6
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	_scroll.custom_minimum_size.x = _WIDTH
	_body.add_child(_scroll)
	_plates = MenuPlateList.new()
	_scroll.add_child(_plates)
	_close_on_outside_click()


# `clips` are GoalReplayStore entries in scoring order; a plate's index is its
# clip's. `can_save` false lists them without letting one be picked (a save is
# already under way). `clubs` are the two sides', `hint` says what a pick does,
# and `background` is the screen this covers.
func present(clips: Array[Dictionary], can_save: bool, clubs: Array[int], hint: String,
		background: Control) -> void:
	_title.text = tr(&"GOAL_PICKER_TITLE")
	_note.text = hint
	_plates.clear()
	for i: int in clips.size():
		var plate: MenuPlate = _build_plate(clips[i], clubs)
		if can_save:
			plate.pressed.connect(goal_picked.emit.bind(i))
		else:
			plate.disabled = true
			plate.focus_mode = Control.FOCUS_NONE
			plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
			plate.modulate.a = 0.5
		_plates.add_plate(plate)
	_scroll.custom_minimum_size.y = minf(_LIST_MAX_HEIGHT, _plates.get_combined_minimum_size().y)
	var first: Control = _plates.get_child(0) as Control if can_save and not clips.is_empty() else null
	_show_over(background, first)


# The period, the scorer over his helpers, and the crest of the club it counted for.
func _build_plate(clip: Dictionary, clubs: Array[int]) -> MenuPlate:
	var scorer: String = String(clip.get("scorer_name", ""))
	if scorer.is_empty():
		scorer = tr(&"INTERMISSION_GOAL_TAG")
	var assists := PackedStringArray()
	for key: String in ["assist1_name", "assist2_name"]:
		var assist: String = String(clip.get(key, ""))
		if not assist.is_empty():
			assists.append(assist)
	var line: String = tr(&"GOAL_PICKER_UNASSISTED") if assists.is_empty() \
			else tr(&"GOAL_PICKER_ASSISTS") % ", ".join(assists)
	var plate := MenuPlate.new(HudChrome.period_ordinal(int(clip.get("period", 0))), scorer, line)
	var team_id: int = int(clip.get("scoring_team_id", -1))
	if team_id >= 0:
		plate.add_crest(clubs[team_id], _CREST_PX)
	return plate


func close() -> void:
	var was_open: bool = visible
	super()
	if was_open:
		closed.emit()
