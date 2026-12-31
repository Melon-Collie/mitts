class_name PlayerHeadRows
extends RefCounted

# The player screen's HEAD page: a ready-made face or a random one, then every
# feature of the head on its own (FaceConfig), the hair and beard, and last the
# helmet and its face gear, the rows the case shows with the helmet on. Edits go straight to the
# screen's draft (PlayerDraft.set_face / set_gear).

const _FACE: int = LockerMannequin.Focus.FACE
const _HELMET: int = LockerMannequin.Focus.HELMET
const _MARKS_A_LINE: int = 4
# The listed features: row label, FaceConfig field, option names.
const _LISTS: Array[Array] = [
	[&"PLAYER_FACE_SHAPE_LABEL", &"shape", FaceStyleRegistry.SHAPE_NAME_KEYS],
	[&"PLAYER_EYES_LABEL", &"eyes", FaceStyleRegistry.EYES_NAME_KEYS],
	[&"PLAYER_BROWS_LABEL", &"brows", FaceStyleRegistry.BROWS_NAME_KEYS],
	[&"PLAYER_NOSE_LABEL", &"nose", FaceStyleRegistry.NOSE_NAME_KEYS],
	[&"PLAYER_MOUTH_LABEL", &"mouth", FaceStyleRegistry.MOUTH_NAME_KEYS],
]

var _make_row: Callable = Callable()
var _reach: Callable = Callable()
var _draft: Callable = Callable()
var _edited: Callable = Callable()
var _rng := RandomNumberGenerator.new()

var _preset_btn: OptionButton = null
var _random_btn: Button = null
var _skin_buttons: Array[Button] = []
var _lists: Dictionary[StringName, OptionButton] = {}
var _eye_color_buttons: Array[Button] = []
var _mark_buttons: Array[Button] = []
var _hair_btn: OptionButton = null
var _facial_btn: OptionButton = null
var _hair_color_buttons: Array[Button] = []
var _helmet_btns: Array[Button] = []
var _face_gear_btns: Array[Button] = []


# The callables are StickPaintRows'.
func _init(make_row: Callable, reach: Callable, draft: Callable, edited: Callable) -> void:
	_make_row = make_row
	_reach = reach
	_draft = draft
	_edited = edited
	_build_look()
	_build_features()
	_build_hair()
	_helmet_btns = PlayerRowKit.segmented(make_row.call(&"PLAYER_HELMET_LABEL", _HELMET),
			_names(GearModelRegistry.HELMET_NAME_KEYS),
			func(i: int) -> void: _edit_gear(&"helmet_model", i))
	reach.call(_helmet_btns, _HELMET)
	_face_gear_btns = PlayerRowKit.segmented(make_row.call(&"PLAYER_FACE_GEAR_LABEL", _HELMET),
			_names(GearModelRegistry.FACE_NAME_KEYS),
			func(i: int) -> void: _edit_gear(&"helmet_face", i))
	reach.call(_face_gear_btns, _HELMET)


func _build_look() -> void:
	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 6)
	line.custom_minimum_size = Vector2(PlayerRowKit.FIELD_W, 0)
	(_make_row.call(&"PLAYER_FACE_PRESET_LABEL", _FACE) as Container).add_child(line)
	# The first item stands for a face that is no preset.
	var names: Array[StringName] = [&"FACE_PRESET_CUSTOM"]
	for preset: Dictionary in FacePresets.ALL:
		names.append(preset.name)
	_preset_btn = PlayerRowKit.option_list(line, names, func(i: int) -> void: _edit_look(
			func(face: FaceConfig, gear: GearStyleConfig) -> void:
				FacePresets.apply(i - 1, face, gear)))
	_preset_btn.custom_minimum_size.x = 0.0
	_preset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_random_btn = PlayerRowKit.segmented(line, [tr(&"PLAYER_FACE_RANDOM")],
			func(_i: int) -> void: _edit_look(
			func(face: FaceConfig, gear: GearStyleConfig) -> void:
				FacePresets.randomize_look(face, gear, _rng)))[0]
	_random_btn.toggle_mode = false
	(_random_btn.get_parent() as Control).custom_minimum_size.x = PlayerRowKit.FIELD_W * 0.4
	_reach.call([_preset_btn, _random_btn], _FACE)


func _build_features() -> void:
	var tones: Array[Color] = []
	for tone: int in SkinToneRegistry.DISPLAY_ORDER:
		tones.append(SkinToneRegistry.TONES[tone])
	_skin_buttons = PlayerRowKit.swatches(_make_row.call(&"PLAYER_SKIN_LABEL", _FACE), tones, [],
			func(i: int) -> void: _edit_face(&"skin_tone", SkinToneRegistry.DISPLAY_ORDER[i]))
	_reach.call(_skin_buttons, _FACE)
	for row: Array in _LISTS:
		var field: StringName = row[1]
		var keys: Array[StringName] = []
		keys.assign(row[2] as Array)
		_lists[field] = PlayerRowKit.option_list(_make_row.call(row[0], _FACE), keys,
				func(i: int) -> void: _edit_face(field, i))
		_reach.call([_lists[field]], _FACE)
		if field == &"eyes":
			_eye_color_buttons = PlayerRowKit.swatches(
					_make_row.call(&"PLAYER_EYE_COLOR_LABEL", _FACE), FaceStyleRegistry.EYE_COLORS,
					_names(FaceStyleRegistry.EYE_COLOR_NAME_KEYS),
					func(i: int) -> void: _edit_face(&"eye_color", i))
			_reach.call(_eye_color_buttons, _FACE)
	var marks: Array[String] = _names(FaceStyleRegistry.MARK_NAME_KEYS)
	var box: VBoxContainer = _make_row.call(&"PLAYER_MARKS_LABEL", _FACE)
	for first: int in range(0, marks.size(), _MARKS_A_LINE):
		_mark_buttons.append_array(PlayerRowKit.segmented(box,
				marks.slice(first, first + _MARKS_A_LINE),
				func(i: int) -> void: _toggle_mark(first + i)))
	for btn: Button in _mark_buttons:
		btn.add_theme_font_size_override("font_size", 15)
		btn.tooltip_text = btn.text
	_reach.call(_mark_buttons, _FACE)


func _build_hair() -> void:
	# The picker skips retired styles, so an item's id is the style.
	_hair_btn = PlayerRowKit.option_button(_make_row.call(&"PLAYER_HAIR_LABEL", _FACE),
			func(i: int) -> void: _edit_gear(&"hair_style", _hair_btn.get_item_id(i)))
	for style: int in HairStyleRegistry.pickable_hair():
		_hair_btn.add_item(tr(HairStyleRegistry.HAIR_NAME_KEYS[style]), style)
	_facial_btn = PlayerRowKit.option_list(_make_row.call(&"PLAYER_BEARD_LABEL", _FACE),
			HairStyleRegistry.FACIAL_NAME_KEYS,
			func(i: int) -> void: _edit_gear(&"facial_hair", i))
	_hair_color_buttons = PlayerRowKit.swatches(
			_make_row.call(&"PLAYER_HAIR_COLOR_LABEL", _FACE), HairStyleRegistry.COLORS,
			_names(HairStyleRegistry.COLOR_NAME_KEYS),
			func(i: int) -> void: _edit_gear(&"hair_color", i))
	_reach.call([_hair_btn, _facial_btn], _FACE)
	_reach.call(_hair_color_buttons, _FACE)


func show(draft: PlayerDraft) -> void:
	var face: FaceConfig = draft.face()
	var gear: GearStyleConfig = draft.gear()
	_preset_btn.select(FacePresets.matching(face, gear) + 1)
	PlayerRowKit.select(_skin_buttons, SkinToneRegistry.DISPLAY_ORDER.find(face.skin_tone))
	for field: StringName in _lists:
		_lists[field].select(int(face.get(field)))
	PlayerRowKit.select(_eye_color_buttons, face.eye_color)
	for mark: int in _mark_buttons.size():
		_mark_buttons[mark].set_pressed_no_signal(face.has_mark(mark))
	_hair_btn.select(_hair_btn.get_item_index(gear.hair_style))
	_facial_btn.select(gear.facial_hair)
	PlayerRowKit.select(_hair_color_buttons, gear.hair_color)
	PlayerRowKit.select(_helmet_btns, gear.helmet_model)
	PlayerRowKit.select(_face_gear_btns, gear.helmet_face)


func _edit_face(field: StringName, value: int) -> void:
	_edit_look(func(face: FaceConfig, _gear: GearStyleConfig) -> void: face.set(field, value))


func _edit_gear(field: StringName, value: int) -> void:
	_edit_look(func(_face: FaceConfig, gear: GearStyleConfig) -> void: gear.set(field, value))


func _toggle_mark(mark: int) -> void:
	_edit_look(func(face: FaceConfig, _gear: GearStyleConfig) -> void:
		face.set_mark(mark, not face.has_mark(mark)))


# `change(face, gear)` edits both in place.
func _edit_look(change: Callable) -> void:
	var draft: PlayerDraft = _draft.call()
	var face: FaceConfig = draft.face()
	var gear: GearStyleConfig = draft.gear()
	change.call(face, gear)
	draft.set_face(face)
	draft.set_gear(gear)
	_edited.call()


static func _names(keys: Array[StringName]) -> Array[String]:
	var out: Array[String] = []
	for key: StringName in keys:
		out.append(TranslationServer.translate(key))
	return out
