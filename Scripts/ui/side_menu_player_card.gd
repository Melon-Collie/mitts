class_name SideMenuPlayerCard
extends SideMenuItem

# The banner across the top of the side menu: the player as a broadcast would
# title them, in their club's colors with its sleeve at the edge.
# Pressing it opens the player screen.

const _HEIGHT: float = 188.0
const _SLEEVE_PX: float = 400.0
const _STRIPE_PX: float = 6.0
const _STRIPE_LIT_PX: float = 12.0
const _NUMBER_SIZE: int = 78
const _NAME_SIZE: int = 36
const _DETAIL_SIZE: int = 14
const _EDIT_PX: float = 16.0
const _EDIT_REST_ALPHA: float = 0.75

var _banner: SleeveBanner = null
var _number: Label = null
var _name: Label = null
var _detail: Label = null
var _title: Label = null
var _edit: HBoxContainer = null


func _init() -> void:
	super()
	custom_minimum_size.y = _HEIGHT

	_banner = SleeveBanner.new(SleeveStripes.new(_SLEEVE_PX), _STRIPE_PX)
	_banner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_banner)

	var lines: VBoxContainer = LobbyRosterRow.column()
	lines.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lines.offset_left = SideMenuRow.LEFT_PX
	lines.offset_right = -_banner.sleeve.reach_px()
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
	lines.add_child(_name)
	_detail = LobbyRosterRow.label(_DETAIL_SIZE, Color.WHITE, MenuStyle.name_font_spaced())
	_detail.clip_text = true
	lines.add_child(_detail)
	_title = LobbyRosterRow.label(_DETAIL_SIZE, Color.WHITE, MenuStyle.name_font_spaced())
	_title.clip_text = true
	lines.add_child(_title)
	for label: Label in [_name, _detail, _title]:
		label.resized.connect(_fit)


func show_player(draft: PlayerDraft) -> void:
	_banner.set_club(draft.color_slot)
	var ink: Color = _banner.ink()
	for label: Label in [_number, _name, _detail, _title]:
		label.add_theme_color_override(&"font_color", ink)
	_edit.modulate = Color(ink, _edit.modulate.a)
	_number.text = str(draft.jersey_number)
	_name.text = draft.player_name.to_upper()
	_detail.text = place_line(draft).to_upper()
	_title.visible = Titles.is_known(draft.title_id)
	_title.text = TrophyCopy.title_name(draft.title_id).to_upper() if _title.visible else ""
	_fit()


# Position and shooting side.
static func place_line(draft: PlayerDraft) -> String:
	return "%s · %s" % [PlayerRules.position_name(draft.position),
			TrophyCopy.t(&"MENU_SHOOTS_LEFT" if draft.is_left_handed else &"MENU_SHOOTS_RIGHT")]


# The same on a line with the title worn, if any.
static func detail_line(draft: PlayerDraft) -> String:
	var line: String = place_line(draft)
	if Titles.is_known(draft.title_id):
		line += " · " + TrophyCopy.title_name(draft.title_id)
	return line


func _tween_light(tween: Tween, lit: bool) -> void:
	tween.tween_property(_banner.stripe, "offset_top",
			-_STRIPE_LIT_PX if lit else -_STRIPE_PX, _LIGHT_S)
	tween.tween_property(_edit, "modulate:a", 1.0 if lit else _EDIT_REST_ALPHA, _LIGHT_S)


# Sized to stay off the stripes, whatever the name or the language.
func _fit() -> void:
	MenuStyle.fit_label_to_width(_name, _NAME_SIZE)
	MenuStyle.fit_label_to_width(_detail, _DETAIL_SIZE)
	MenuStyle.fit_label_to_width(_title, _DETAIL_SIZE)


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
