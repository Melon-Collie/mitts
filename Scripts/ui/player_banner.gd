class_name PlayerBanner
extends SleeveBanner

# The band across the top of a full screen: the player's number, name and place on
# the team in their club's colors, or just the screen's name in them, and its ×.

signal close_pressed

const SIDE_PX: int = 56

const _HEIGHT_PX: float = 132.0
const _SLEEVE_PX: float = 620.0
const _CLOSE_PX: float = 44.0
# Between the last stripe and the ×.
const _CLOSE_GAP_PX: float = 12.0
const _STRIPE_PX: float = 6.0
const _TITLE_PX: int = 72

var _number: Label = null
var _name: Label = null
var _detail: Label = null


func _init() -> void:
	super(SleeveStripes.new(_SLEEVE_PX, true, SIDE_PX + _CLOSE_PX + _CLOSE_GAP_PX), _STRIPE_PX)
	custom_minimum_size.y = _HEIGHT_PX
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.offset_left = SIDE_PX
	row.offset_right = -SIDE_PX
	row.offset_bottom = -_STRIPE_PX
	row.add_theme_constant_override(&"separation", 26)
	add_child(row)
	_number = LobbyRosterRow.label(96, Color.WHITE, MenuStyle.DISPLAY_FONT)
	row.add_child(_number)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lettering)
	_name = LobbyRosterRow.label(44, Color.WHITE, MenuStyle.display_font_spaced())
	lettering.add_child(_name)
	_detail = LobbyRosterRow.label(15, Color.WHITE, MenuStyle.name_font_spaced())
	_detail.uppercase = true
	lettering.add_child(_detail)
	var close_btn: Button = close_button_on_club()
	close_btn.pressed.connect(close_pressed.emit)
	row.add_child(close_btn)


# `more` follows the player's own line.
func show_player(draft: PlayerDraft, more: String = "") -> void:
	set_club(draft.color_slot)
	for label: Label in [_number, _name, _detail]:
		label.add_theme_color_override(&"font_color", ink())
	_number.text = str(draft.jersey_number)
	_name.text = draft.player_name.to_upper()
	var who: String = SideMenuPlayerCard.detail_line(draft)
	_detail.text = who if more.is_empty() else "%s   |   %s" % [who, more]


# For a screen that is not about the player. `note` is a line under the title.
func show_title(club: int, title: String, note: String = "") -> void:
	set_club(club)
	_number.hide()
	_detail.visible = not note.is_empty()
	_detail.text = note
	_detail.add_theme_color_override(&"font_color", ink())
	_name.text = title.to_upper()
	_name.add_theme_font_size_override(&"font_size", _TITLE_PX)
	_name.add_theme_color_override(&"font_color", ink())


# A × for a band in club colors, on its own dark ground, whatever the cuff's color.
static func close_button_on_club() -> Button:
	var btn: Button = MenuStyle.close_button()
	btn.flat = false
	btn.custom_minimum_size = Vector2(_CLOSE_PX, _CLOSE_PX)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ground := StyleBoxFlat.new()
	ground.bg_color = Color(MenuStyle.BROADCAST_BG, 0.85)
	ground.set_corner_radius_all(4)
	btn.add_theme_stylebox_override(&"normal", ground)
	btn.add_theme_color_override(&"font_color", MenuStyle.TEXT_BODY)
	MenuStyle.apply_focus_ring(btn)
	SoundManager.wire_button(btn)
	return btn
