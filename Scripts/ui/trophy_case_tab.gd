class_name TrophyCaseTab
extends VBoxContainer

# The Trophy Case (docs/game-pucks-plan.md): how many Game Pucks are earned,
# then every one, in catalogue order, one card each showing what earns it — its
# description, a ladder's tiers, or a combo's prerequisite pucks ticked as they
# are earned — and what it unlocks. Read-only: it shows what TrophyService and
# the Steam counters already hold.

const _CARD_WIDTH: float = 290.0
const _SCROLL_STEP_PX: int = 90
const _EARNED := MenuStyle.GOLD
const _CHECK: String = "✓"
const _OPEN: String = "○"

var _scroll: ScrollContainer = null
var _cards: HFlowContainer = null
var _count: Label = null
var _of: Label = null
var _bar: _Bar = null
var _steam_note: Label = null
var _earned: int = 0
var _total: int = 0


func _init() -> void:
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override(&"separation", 16)
	var summary := HBoxContainer.new()
	summary.add_theme_constant_override(&"separation", 16)
	add_child(summary)
	_count = _label("", 52, _EARNED, true)
	summary.add_child(_count)
	_of = _label("", 20, MenuStyle.TEXT_BODY, true)
	summary.add_child(_of)
	_bar = _Bar.new(14.0)
	_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary.add_child(_bar)
	_steam_note = _label(tr(&"TROPHY_NEEDS_STEAM"), 14, MenuStyle.TEXT_DIM, false)
	add_child(_steam_note)

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.focus_mode = Control.FOCUS_ALL
	add_child(_scroll)
	_cards = HFlowContainer.new()
	_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cards.add_theme_constant_override(&"h_separation", 12)
	_cards.add_theme_constant_override(&"v_separation", 12)
	_scroll.add_child(_cards)


func refresh() -> void:
	var ledger: TrophyLedger = PlayerPrefs.trophy_ledger
	if TrophyService.import_steam_unlocks(ledger):
		PlayerPrefs.save()
	_steam_note.visible = not SteamManager.is_available
	show_trophies(SteamStatRecorder.new().totals(), ledger)
	_scroll.scroll_vertical = 0


func tally() -> String:
	return tr(&"TROPHY_PROGRESS") % [_earned, _total]


# Nothing here takes focus but the list, so up and down scroll it while it has
# the pad, and the pad leaves it upward from the top. Read here because pad
# buttons never reach a plain Control's gui_input.
func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var held: Control = ControllerNav.focus_owner(self)
	if held != null and held != _scroll:
		return
	if event.is_action_pressed(&"ui_down", true):
		_scroll.scroll_vertical += _SCROLL_STEP_PX
	elif event.is_action_pressed(&"ui_up", true) and _scroll.scroll_vertical > 0:
		_scroll.scroll_vertical -= _SCROLL_STEP_PX
	else:
		return
	get_viewport().set_input_as_handled()


func show_trophies(totals: Dictionary, ledger: TrophyLedger) -> void:
	for child: Node in _cards.get_children():
		_cards.remove_child(child)
		child.queue_free()
	_earned = 0
	_total = 0
	for entry: Dictionary in GamePucks.ALL:
		var id: String = entry["id"]
		if GamePucks.is_ladder(entry):
			var reached: int = GamePuckRules.tiers_reached(entry, totals)
			_earned += reached
			_total += GamePucks.tiers_of(entry).size()
			_cards.add_child(_ladder_card(entry, totals, reached))
			continue
		_total += 1
		if GamePucks.is_combo(entry):
			if GamePuckRules.requirement_met(id, totals, ledger):
				_earned += 1
			_cards.add_child(_combo_card(entry, totals, ledger))
		else:
			if ledger.has(id):
				_earned += 1
			_cards.add_child(_puck_card(entry, ledger))
	_count.text = str(_earned)
	_of.text = tr(&"TROPHY_OF_TOTAL") % _total
	_bar.set_filled(float(_earned) / float(_total))


func _combo_card(entry: Dictionary, totals: Dictionary, ledger: TrophyLedger) -> Control:
	var id: String = entry["id"]
	var has_it: bool = GamePuckRules.requirement_met(id, totals, ledger)
	var col := _card(has_it)
	col.add_child(_head(TrophyCopy.puck_name(id), has_it))
	var needs: Array[String] = GamePucks.needs_of(entry)
	var status: String = tr(&"TROPHY_EARNED") if has_it else tr(&"TROPHY_PROGRESS") % [
		GamePuckRules.combo_progress(entry, totals, ledger), needs.size()]
	col.add_child(_label(status, 12, _EARNED if has_it else MenuStyle.TEXT_MUTED, false))
	for req: String in needs:
		var met: bool = GamePuckRules.requirement_met(req, totals, ledger)
		var line: String = "%s %s" % [_CHECK if met else _OPEN, TrophyCopy.requirement_name(req)]
		var need: Dictionary = GamePucks.find(GamePucks.requirement_puck(req))
		var target: int = GamePucks.requirement_target(req)
		if target > 0 and not met and GamePucks.is_ladder(need):
			var field: String = String((need["cond"] as Dictionary)["field"])
			line = tr(&"TROPHY_REQUIREMENT_PROGRESS") % [
				line, GamePuckRules.counter(totals, field), target]
		col.add_child(_label(line, 14, MenuStyle.TEXT_BODY if met else MenuStyle.TEXT_DIM, false))
	_add_unlocks(col, TrophyCopy.unlock_lines(id), has_it)
	return col.get_parent() as Control


func _ladder_card(entry: Dictionary, totals: Dictionary, reached: int) -> Control:
	var tiers: Array[int] = GamePucks.tiers_of(entry)
	var done: bool = reached == tiers.size()
	var col := _card(done)
	var id: String = entry["id"]
	var field: String = String((entry["cond"] as Dictionary)["field"])
	var value: int = GamePuckRules.counter(totals, field)
	var head := HBoxContainer.new()
	head.add_child(_label(TrophyCopy.puck_name(id).to_upper(), 20, MenuStyle.BROADCAST_CREAM, true))
	var count := _label(str(value), 28, _EARNED if reached > 0 else MenuStyle.TEXT_DIM, true)
	count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	head.add_child(count)
	col.add_child(head)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for i: int in tiers.size():
		row.add_child(_tier_mark(tiers[i], i < reached))
	col.add_child(row)
	if not done:
		var bar := _Bar.new(5.0)
		bar.set_filled(float(value) / float(tiers[reached]))
		col.add_child(bar)
	var next: String = tr(&"TROPHY_LADDER_DONE") if done \
			else TrophyCopy.puck_desc(id, tiers[reached])
	col.add_child(_label(next, 13, _EARNED if done else MenuStyle.TEXT_DIM, false))
	for i: int in tiers.size():
		var lines: Array[String] = []
		for line: String in TrophyCopy.unlock_lines("%s@%d" % [id, tiers[i]]):
			lines.append(tr(&"TROPHY_TIER_UNLOCK") % [TrophyCopy.puck_name(id, tiers[i]), line])
		_add_unlocks(col, lines, i < reached)
	return col.get_parent() as Control


func _puck_card(entry: Dictionary, ledger: TrophyLedger) -> Control:
	var id: String = entry["id"]
	var has_it: bool = ledger.has(id)
	var col := _card(has_it)
	var secret: bool = bool(entry.get("hidden", false)) and not has_it
	col.add_child(_head(tr(&"TROPHY_HIDDEN") if secret else TrophyCopy.puck_name(id), has_it))
	var desc := _label(tr(&"TROPHY_HIDDEN_DESC") if secret else TrophyCopy.puck_desc(id),
			13, MenuStyle.TEXT_DIM, false)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(desc)
	var when: String = tr(&"TROPHY_NOT_YET")
	if has_it:
		var at: int = ledger.earned_at(id)
		when = tr(&"TROPHY_EARNED_ON") % Time.get_date_string_from_unix_time(at) \
				if at > 0 else tr(&"TROPHY_EARNED")
	col.add_child(_label(when, 12, _EARNED if has_it else MenuStyle.TEXT_MUTED, false))
	if not secret:
		_add_unlocks(col, TrophyCopy.unlock_lines(id), has_it)
	return col.get_parent() as Control


# A single puck's or a combo's head: its mark and its name.
func _head(text: String, has_it: bool) -> HBoxContainer:
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(_PuckMark.new(has_it))
	head.add_child(_label(text.to_upper(), 18, _EARNED if has_it else MenuStyle.BROADCAST_CREAM, true))
	return head


func _add_unlocks(col: VBoxContainer, lines: Array[String], unlocked: bool) -> void:
	for line: String in lines:
		var l := _label(line, 13, _EARNED if unlocked else MenuStyle.TEXT_BODY, false)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		col.add_child(l)


# A tier: its puck, filled when reached, over its target.
func _tier_mark(target: int, reached: bool) -> Control:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	var mark := _PuckMark.new(reached)
	mark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	col.add_child(mark)
	var num := _label(str(target), 11, _EARNED if reached else MenuStyle.TEXT_MUTED, false)
	num.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(num)
	return col


# A panel holding a column, with a gold edge when earned; returns the column, and
# the panel is its parent.
func _card(lit: bool) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(_CARD_WIDTH, 0)
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.SURFACE_ELEV if lit else MenuStyle.BROADCAST_BG
	style.set_corner_radius_all(4)
	style.border_width_left = 5
	style.border_color = _EARNED if lit else MenuStyle.TEXT_SEP
	style.set_content_margin_all(14)
	style.content_margin_left = 18.0
	panel.add_theme_stylebox_override("panel", style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	return col


func _label(text: String, font_size: int, color: Color, display: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_override("font", MenuStyle.DISPLAY_FONT if display else MenuStyle.UI_FONT)
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	return l


# A puck seen from above: a filled disc when earned, a ring when not.
class _PuckMark extends Control:
	const RADIUS: float = 11.0
	var _earned: bool = false

	func _init(earned: bool) -> void:
		_earned = earned
		custom_minimum_size = Vector2(RADIUS * 2.0 + 2.0, RADIUS * 2.0 + 2.0)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		if _earned:
			draw_circle(c, RADIUS, MenuStyle.GOLD)
			draw_arc(c, RADIUS * 0.62, 0.0, TAU, 24, Color(0, 0, 0, 0.25), 1.5, true)
		else:
			draw_arc(c, RADIUS, 0.0, TAU, 32, MenuStyle.TEXT_MUTED, 1.5, true)


# How far along something is: a gold run in a dark track.
class _Bar extends Control:
	var _filled: float = 0.0

	func _init(height: float) -> void:
		custom_minimum_size.y = height
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_filled(filled: float) -> void:
		_filled = clampf(filled, 0.0, 1.0)
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), MenuStyle.TEXT_SEP)
		draw_rect(Rect2(Vector2.ZERO, Vector2(size.x * _filled, size.y)), MenuStyle.GOLD)
