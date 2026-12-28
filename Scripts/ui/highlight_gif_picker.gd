class_name HighlightGifPicker
extends MenuModal

# "Save a GIF": a plate per highlight of the match, in the order they happened.
# Picking one hands its index up; the play then airs again while it is captured,
# behind the game-over screen (GameManager.save_highlight_gif) or in the replay viewer
# (ReplayHighlightSaver).

signal picked(index: int)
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


# `clips` are HighlightStore entries in order; a plate's index is its
# clip's. `can_save` false lists them without letting one be picked (a save is
# already under way). `clubs` are the two sides', `hint` says what a pick does,
# and `background` is the screen this covers.
func present(clips: Array[Dictionary], can_save: bool, clubs: Array[int], hint: String,
		background: Control) -> void:
	_title.text = tr(&"GIF_PICKER_TITLE")
	_note.text = hint
	_plates.clear()
	for i: int in clips.size():
		var plate: MenuPlate = _build_plate(clips[i], clubs)
		if can_save:
			plate.pressed.connect(picked.emit.bind(i))
		else:
			plate.disabled = true
			plate.focus_mode = Control.FOCUS_NONE
			plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
			plate.modulate.a = 0.5
		_plates.add_plate(plate)
	_scroll.custom_minimum_size.y = minf(_LIST_MAX_HEIGHT, _plates.get_combined_minimum_size().y)
	var first: Control = _plates.get_child(0) as Control if can_save and not clips.is_empty() else null
	_show_over(background, first)


# The period, whose play it was over what it was, and the crest of his club.
func _build_plate(clip: Dictionary, clubs: Array[int]) -> MenuPlate:
	var play: Highlight = clip.get("highlight") as Highlight
	var is_goal: bool = play == null or play.type == Highlight.Type.GOAL
	var who: String = String(clip.get("scorer_name" if is_goal else "by_name", ""))
	var what: String = tr(&"REPLAY_GOAL")
	if not is_goal:
		what = tr(&"REPLAY_SAVE" if play.type == Highlight.Type.SAVE else &"REPLAY_HIT")
	var line: String = "%s  ·  %s" % [what, _assists(clip)] if is_goal else _against(what, clip)
	var plate := MenuPlate.new(HudChrome.period_ordinal(int(clip.get("period", 0))),
			what if who.is_empty() else who, line)
	var team_id: int = int(clip.get("scoring_team_id", -1)) if is_goal else play.team_id
	if team_id >= 0:
		plate.add_crest(clubs[team_id], _CREST_PX)
	return plate


func _assists(clip: Dictionary) -> String:
	var names := PackedStringArray()
	for key: String in ["assist1_name", "assist2_name"]:
		var assist: String = String(clip.get(key, ""))
		if not assist.is_empty():
			names.append(assist)
	return tr(&"GIF_PICKER_UNASSISTED") if names.is_empty() \
			else tr(&"GIF_PICKER_ASSISTS") % ", ".join(names)


func _against(what: String, clip: Dictionary) -> String:
	var on: String = String(clip.get("on_name", ""))
	return what if on.is_empty() else tr(&"GIF_PICKER_ON") % [what, on]


func close() -> void:
	var was_open: bool = visible
	super()
	if was_open:
		closed.emit()
