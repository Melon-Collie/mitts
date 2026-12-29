class_name ControllerKeyboard
extends MenuModal

# An on-screen keyboard for the pad. Steam's own only comes up in Big Picture and
# on a Deck, so a desktop pad player would have no other way to type. Closing it
# drops what was typed; the field that opened it gets the text from `submitted`.

signal submitted(text: String)

const _ROWS: Array[StringName] = [&"1234567890", &"QWERTYUIOP", &"ASDFGHJKL", &"ZXCVBNM"]
# On the end of the last row, for a field that takes more than letters and digits.
const _PUNCTUATION: String = ".,?"
const _KEY := Vector2(58.0, 54.0)
const _KEY_GAP_PX: int = 6
const _WIDE_KEY := Vector2(150.0, 54.0)
const _SPACE_KEY := Vector2(300.0, 54.0)
const _LIT_STRIPE_PX: int = 4
const _FIELD_PAD_PX: float = 14.0
const _LINE_HEIGHT: float = 44.0
const _PARAGRAPH_HEIGHT: float = 128.0
const _LINE_FONT_PX: int = 36
const _PARAGRAPH_FONT_PX: int = 22
const _CARET: String = "_"

var _text: String = ""
var _max_len: int = 0
var _window: Control = null
var _preview: Label = null
var _count: Label = null
var _keys: Array[Button] = []
# Space and the punctuation.
var _sentence_keys: Array[Button] = []
var _lit := StyleBoxFlat.new()


func _ready() -> void:
	layer = 40  # over every menu
	_lit.set_corner_radius_all(4)
	_lit.border_width_bottom = _LIT_STRIPE_PX
	_body.add_child(_build_field())
	_count = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_body.add_child(_count)

	var grid := VBoxContainer.new()
	grid.add_theme_constant_override(&"separation", _KEY_GAP_PX)
	_body.add_child(grid)
	var row: HBoxContainer = null
	for chars: StringName in _ROWS:
		row = _add_line(grid)
		for ch: String in String(chars):
			_add_key(row, ch, _KEY, _type.bind(ch))
	for ch: String in _PUNCTUATION:
		_sentence_keys.append(_add_key(row, ch, _KEY, _type.bind(ch)))

	var last: HBoxContainer = _add_line(grid)
	_add_key(last, tr(&"KEYBOARD_DELETE"), _WIDE_KEY, _backspace)
	_sentence_keys.append(_add_key(last, tr(&"KEYBOARD_SPACE"), _SPACE_KEY, _type.bind(" ")))
	_add_key(last, tr(&"KEYBOARD_DONE"), _WIDE_KEY, _done)


# `takes_sentences` adds a space bar and punctuation, and room for a paragraph.
# `background` is the form this covers.
func open(title: String, initial: String, max_len: int, background: Control,
		takes_sentences: bool = false) -> void:
	_title.text = title
	_text = initial
	_max_len = max_len
	for key: Button in _sentence_keys:
		key.visible = takes_sentences
	_window.custom_minimum_size.y = _PARAGRAPH_HEIGHT if takes_sentences else _LINE_HEIGHT
	var font: Font = MenuStyle.display_font_spaced()
	if takes_sentences:
		font = MenuStyle.UI_FONT
	_preview.add_theme_font_override(&"font", font)
	_preview.add_theme_font_size_override(&"font_size",
			_PARAGRAPH_FONT_PX if takes_sentences else _LINE_FONT_PX)
	_refresh()
	_show_over(background, _keys[0])
	_wear()


# The text hangs from the bottom of its window, so a long one shows its end.
func _build_field() -> PanelContainer:
	var field := PanelContainer.new()
	var well := StyleBoxFlat.new()
	well.bg_color = MenuStyle.SURFACE_INPUT
	well.set_corner_radius_all(4)
	well.set_content_margin_all(_FIELD_PAD_PX)
	field.add_theme_stylebox_override(&"panel", well)
	_window = Control.new()
	_window.clip_contents = true
	field.add_child(_window)
	_preview = LobbyRosterRow.label(_LINE_FONT_PX, MenuStyle.TEXT_TITLE, MenuStyle.UI_FONT)
	_preview.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_preview.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_window.add_child(_preview)
	return field


func _add_line(grid: VBoxContainer) -> HBoxContainer:
	var line := HBoxContainer.new()
	line.alignment = BoxContainer.ALIGNMENT_CENTER
	line.add_theme_constant_override(&"separation", _KEY_GAP_PX)
	grid.add_child(line)
	return line


func _add_key(line: HBoxContainer, lettering: String, key_size: Vector2,
		handler: Callable) -> Button:
	var key := Button.new()
	key.text = lettering
	key.custom_minimum_size = key_size
	key.add_theme_font_override(&"font", MenuStyle.display_font_spaced())
	key.add_theme_font_size_override(&"font_size", 26)
	var rest := StyleBoxFlat.new()
	rest.bg_color = MenuStyle.SURFACE_ELEV
	rest.set_corner_radius_all(4)
	for state: StringName in [&"normal", &"pressed"]:
		key.add_theme_stylebox_override(state, rest)
	for state: StringName in [&"hover", &"focus"]:
		key.add_theme_stylebox_override(state, _lit)
	SoundManager.wire_button(key)
	key.pressed.connect(handler)
	line.add_child(key)
	_keys.append(key)
	return key


# The key the pad is on is lit in the club's colors, like a row of the side menu.
func _wear() -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(PlayerDraft.from_prefs().color_slot, 0)
	_lit.bg_color = colors["base"]
	_lit.border_color = TeamColorRegistry.readable_on(colors["stripe"], MenuStyle.BROADCAST_BG)
	for key: Button in _keys:
		for state: StringName in [&"font_focus_color", &"font_hover_color", &"font_pressed_color"]:
			key.add_theme_color_override(state, _band.ink())


func _type(ch: String) -> void:
	if _text.length() < _max_len:
		_text += ch
		_refresh()


func _backspace() -> void:
	_text = _text.left(maxi(_text.length() - 1, 0))
	_refresh()


func _done() -> void:
	close()
	submitted.emit(_text)


func _refresh() -> void:
	_preview.text = _text + _CARET
	_count.text = tr(&"TEXT_COUNT") % [_text.length(), _max_len]
