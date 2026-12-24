class_name SideMenuPlayerCard
extends SideMenuItem

# The banner across the top of the side menu: the player as a broadcast would
# title them, in their club's colors with its crest running off the edge.
# Pressing it opens the player screen.

const _HEIGHT: float = 188.0
const _CREST_PX: float = 250.0
const _CREST_OFF_EDGE: float = 0.3
const _CREST_REST_ALPHA: float = 0.32
const _CREST_LIT_ALPHA: float = 0.6
const _STRIPE_PX: float = 6.0
const _STRIPE_LIT_PX: float = 12.0
const _NUMBER_SIZE: int = 78
const _NAME_SIZE: int = 36
const _DETAIL_SIZE: int = 14
const _EDIT_PX: float = 16.0
const _EDIT_REST_ALPHA: float = 0.75

var _base: ColorRect = null
var _stripe: ColorRect = null
var _crest: ClubCrest = null
var _number: Label = null
var _name: Label = null
var _detail: Label = null
var _edit: HBoxContainer = null


func _init() -> void:
	super()
	custom_minimum_size.y = _HEIGHT
	clip_contents = true

	_base = ColorRect.new()
	_base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_base)

	_crest = ClubCrest.new(_CREST_PX)
	_crest.anchor_left = 1.0
	_crest.anchor_right = 1.0
	_crest.anchor_top = 0.5
	_crest.anchor_bottom = 0.5
	_crest.offset_left = -_CREST_PX * (1.0 - _CREST_OFF_EDGE)
	_crest.offset_right = _CREST_PX * _CREST_OFF_EDGE
	_crest.offset_top = -_CREST_PX * 0.5
	_crest.offset_bottom = _CREST_PX * 0.5
	_crest.modulate.a = _CREST_REST_ALPHA
	add_child(_crest)

	_stripe = ColorRect.new()
	_stripe.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_stripe.offset_top = -_STRIPE_PX
	_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stripe)

	var lines: VBoxContainer = LobbyRosterRow.column()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.offset_left = SideMenuRow.LEFT_PX
	lines.offset_right = -SideMenuRow.LEFT_PX
	lines.offset_bottom = -_STRIPE_PX
	lines.add_theme_constant_override(&"separation", -6)
	add_child(lines)

	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 18)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lines.add_child(top)
	_number = LobbyRosterRow.label(_NUMBER_SIZE, Color.WHITE, MenuStyle.DISPLAY_FONT)
	top.add_child(_number)
	_edit = _build_edit()
	top.add_child(_edit)

	_name = LobbyRosterRow.label(_NAME_SIZE, Color.WHITE, MenuStyle.DISPLAY_FONT)
	_name.clip_text = true
	_name.resized.connect(_fit_name)
	lines.add_child(_name)
	_detail = LobbyRosterRow.label(_DETAIL_SIZE, Color.WHITE, MenuStyle.name_font_spaced())
	_detail.clip_text = true
	_detail.uppercase = true
	lines.add_child(_detail)


func show_player(draft: PlayerDraft) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(draft.color_slot, 0)
	var ink: Color = colors["text"]
	_base.color = colors["base"]
	_stripe.color = colors["stripe"]
	_crest.set_club(draft.color_slot)
	for label: Label in [_number, _name, _detail]:
		label.add_theme_color_override(&"font_color", ink)
	_edit.modulate = Color(ink, _edit.modulate.a)
	_number.text = str(draft.jersey_number)
	_name.text = draft.player_name.to_upper()
	_fit_name()
	_detail.text = "%s · %s" % [PlayerRules.position_name(draft.position),
			tr(&"MENU_SHOOTS_LEFT") if draft.is_left_handed else tr(&"MENU_SHOOTS_RIGHT")]
	if Titles.is_known(draft.title_id):
		_detail.text += " · " + TrophyCopy.title_name(draft.title_id)


func _tween_light(tween: Tween, lit: bool) -> void:
	tween.tween_property(_crest, "modulate:a",
			_CREST_LIT_ALPHA if lit else _CREST_REST_ALPHA, _LIGHT_S)
	tween.tween_property(_stripe, "offset_top",
			-_STRIPE_LIT_PX if lit else -_STRIPE_PX, _LIGHT_S)
	tween.tween_property(_edit, "modulate:a", 1.0 if lit else _EDIT_REST_ALPHA, _LIGHT_S)


func _fit_name() -> void:
	MenuStyle.fit_label_to_width(_name, _NAME_SIZE)


func _build_edit() -> HBoxContainer:
	var edit := HBoxContainer.new()
	edit.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edit.modulate.a = _EDIT_REST_ALPHA
	edit.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pencil := TextureRect.new()
	pencil.texture = load("res://Assets/Icons/edit.svg") as Texture2D
	pencil.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pencil.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	pencil.custom_minimum_size = Vector2(_EDIT_PX, _EDIT_PX)
	pencil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	edit.add_child(pencil)
	var label: Label = LobbyRosterRow.label(_DETAIL_SIZE, Color.WHITE, MenuStyle.name_font_spaced())
	label.text = tr(&"MENU_EDIT_PLAYER")
	label.uppercase = true
	edit.add_child(label)
	return edit
