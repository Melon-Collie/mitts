class_name OptionsTab
extends VBoxContainer

# Base class for a single tab of the Options screen. Each subclass owns only its
# own controls and its own slice of the settings dict; the parent OptionsPanel
# merges every tab's read_controls() into one dictionary and drives Apply /
# Cancel / Defaults across all of them.
#
# Lifecycle: the parent instantiates the tab, calls build() to populate it, wraps
# it in a scroll viewport, and connects `changed` and each row's `reached`.
# Control handlers must call _notify_changed() (never poke the parent directly)
# so the parent can recompute the Apply-enabled state.
#
# Subclasses override _build_content / read_controls / apply_values, and
# problem() when the tab can be in an un-appliable state (e.g. a binding
# conflict).

signal changed

const _CONTROL_H: float = 40.0
const _CHOICE_PX: float = 320.0
const _SLIDER_PX: float = 420.0
const _VALUE_PX: float = 84.0
const _CONTROL_FONT_PX: int = 17
const _NOTE_FONT_PX: int = 16
# The row's explanation is its name's key with this on the end.
const _NOTE_SUFFIX: StringName = &"_NOTE"

var _rows: Array[OptionsRow] = []


# Builds the tab's content. Sets the shared box layout, then defers to the
# subclass's _build_content(). Called by the parent before the tab is added to
# the tree.
func build() -> void:
	add_theme_constant_override("separation", 3)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_content()


func rows() -> Array[OptionsRow]:
	return _rows

# --- Subclass seam -----------------------------------------------------------

# Populate `self` (a VBoxContainer) with rows. Override.
func _build_content() -> void:
	pass

# This tab's slice of the settings dict (keys must be disjoint across tabs and
# their union must equal OptionsPanel._snapshot()'s keys). Override.
func read_controls() -> Dictionary:
	return {}

# Push a values dict (shaped like read_controls / OptionsPanel._snapshot) back
# into this tab's controls. Reads only its own keys. Override.
func apply_values(_v: Dictionary) -> void:
	pass

# What keeps this tab from being applied, in the player's words; empty when
# nothing does.
func problem() -> String:
	return ""

# Control handlers call this instead of touching the parent; the parent listens
# on `changed` and recomputes the Apply-enabled state.
func _notify_changed() -> void:
	changed.emit()

# --- Rows --------------------------------------------------------------------

func _section(key: StringName) -> void:
	if get_child_count() > 0:
		var air := Control.new()
		air.custom_minimum_size.y = 14
		add_child(air)
	var heading: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM, MenuStyle.display_font_spaced())
	heading.text = tr(key)
	heading.uppercase = true
	add_child(_indented(heading))


# A note on the whole section, under its heading.
func _section_note(key: StringName) -> void:
	var words: Label = _note_label()
	words.text = tr(key)
	add_child(_indented(words))


func _add_row(key: StringName, control: Control,
		impact: OptionsRow.Impact = OptionsRow.Impact.UNRATED) -> OptionsRow:
	var row := OptionsRow.new(tr(key), tr(key + _NOTE_SUFFIX), control, impact)
	_rows.append(row)
	add_child(row)
	return row


func _add_toggle(key: StringName, on: bool,
		impact: OptionsRow.Impact = OptionsRow.Impact.UNRATED) -> OnOffSwitch:
	var toggle := OnOffSwitch.new(on)
	toggle.toggled.connect(func(_p: bool) -> void: _notify_changed())
	_add_row(key, toggle, impact)
	return toggle


# `on_pick` runs before the change is reported.
func _add_choice(key: StringName, item_keys: Array[String], selected: int,
		impact: OptionsRow.Impact = OptionsRow.Impact.UNRATED,
		on_pick: Callable = Callable()) -> OptionButton:
	var choice: OptionButton = _choice(on_pick)
	for item_key: String in item_keys:
		choice.add_item(tr(item_key))
	choice.selected = selected
	_add_row(key, choice, impact)
	return choice


# `reads` turns the slider's value into the words beside it.
func _add_slider(key: StringName, lowest: float, highest: float, step: float, value: float,
		reads: Callable, impact: OptionsRow.Impact = OptionsRow.Impact.UNRATED) -> HSlider:
	var slider: HSlider = _slider(lowest, highest, step, value)
	var readout: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_BODY, MenuStyle.DISPLAY_FONT)
	readout.custom_minimum_size.x = _VALUE_PX
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	readout.text = reads.call(value)
	slider.value_changed.connect(func(v: float) -> void: readout.text = reads.call(v))
	_add_row(key, _beside(slider, readout), impact)
	return slider


func _add_color(key: StringName, color: Color, on_change: Callable) -> ColorPickerButton:
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(_CHOICE_PX, _CONTROL_H - 4.0)
	picker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	picker.color = color
	picker.edit_alpha = false
	SoundManager.wire_button(picker)
	picker.color_changed.connect(on_change)
	_add_row(key, picker)
	return picker

# --- Widgets -----------------------------------------------------------------

func _choice(on_pick: Callable = Callable()) -> OptionButton:
	var choice := OptionButton.new()
	choice.custom_minimum_size = Vector2(_CHOICE_PX, _CONTROL_H)
	choice.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	choice.add_theme_font_size_override("font_size", _CONTROL_FONT_PX)
	SoundManager.wire_button(choice)
	choice.item_selected.connect(func(_i: int) -> void:
		if on_pick.is_valid():
			on_pick.call()
		_notify_changed())
	return choice


# The wheel is the page's, so scrolling past a slider never moves it.
func _slider(lowest: float, highest: float, step: float, value: float) -> HSlider:
	var slider := HSlider.new()
	slider.min_value = lowest
	slider.max_value = highest
	slider.step = step
	slider.value = value
	slider.scrollable = false
	slider.custom_minimum_size.x = _SLIDER_PX
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(func(_v: float) -> void: _notify_changed())
	return slider


func _beside(slider: HSlider, readout: Control) -> HBoxContainer:
	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 12)
	pair.add_child(slider)
	pair.add_child(readout)
	return pair


func _note_label() -> Label:
	var words: Label = LobbyRosterRow.label(_NOTE_FONT_PX, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	words.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return words


# In line with the rows' names.
func _indented(content: Control) -> MarginContainer:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", OptionsRow.PAD_PX)
	margin.add_theme_constant_override("margin_right", OptionsRow.PAD_PX)
	margin.add_child(content)
	return margin


static func _percent(value: float) -> String:
	return "%d%%" % roundi(value * 100.0)
