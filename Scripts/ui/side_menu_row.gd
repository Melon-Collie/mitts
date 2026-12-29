class_name SideMenuRow
extends SideMenuItem

# One line of the side menu. Lit, a bar in the player's club colors sweeps in
# behind it from the left and the lettering steps over.

enum Rank { LEAD, MAIN, SMALL }

const LEFT_PX: float = 34.0
const _RIGHT_PX: float = 28.0
const _STEP_PX: float = 12.0
const _STRIPE_PX: float = 8.0
# How far a row that can't be used just now fades.
const _OFF_ALPHA: float = 0.4
const _NOTE_SIZE: int = 15
const _HEIGHTS: Dictionary[Rank, float] = {Rank.LEAD: 78.0, Rank.MAIN: 54.0, Rank.SMALL: 42.0}
const _SIZES: Dictionary[Rank, int] = {Rank.LEAD: 56, Rank.MAIN: 34, Rank.SMALL: 22}

var _rest: Color = MenuStyle.BROADCAST_CREAM
var _lit_text: Color = MenuStyle.BROADCAST_CREAM
var _bar: ColorRect = null
var _stripe: ColorRect = null
var _label: Label = null
var _note: Label = null


func _init(title: String, rank: Rank) -> void:
	super()
	custom_minimum_size.y = _HEIGHTS[rank]
	if rank == Rank.SMALL:
		_rest = MenuStyle.TEXT_DIM

	_bar = ColorRect.new()
	_bar.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_bar.clip_contents = true
	_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_bar)
	_stripe = ColorRect.new()
	_stripe.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_stripe.offset_right = _STRIPE_PX
	_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bar.add_child(_stripe)

	_label = LobbyRosterRow.label(_SIZES[rank], _rest, MenuStyle.display_font_spaced())
	_label.text = title
	_label.uppercase = true
	_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_label.offset_left = LEFT_PX
	add_child(_label)

	_note = LobbyRosterRow.label(_NOTE_SIZE, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_note.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_note.offset_right = -_RIGHT_PX
	add_child(_note)


# A few words at the right end: where the player stands with what it opens.
func set_note(note: String) -> void:
	_note.text = note


func set_title(title: String) -> void:
	_label.text = title


func set_usable(on: bool) -> void:
	disabled = not on
	focus_mode = Control.FOCUS_ALL if on else Control.FOCUS_NONE
	mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	modulate.a = 1.0 if on else _OFF_ALPHA


# Where a mark can follow the lettering, clear of it lit or not.
func lettering_end() -> float:
	return LEFT_PX + _label.get_minimum_size().x + _STEP_PX * 1.5


func set_club(club: int) -> void:
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_bar.color = colors["base"]
	# Read against the panel, since a dark club's bar barely parts from it.
	_stripe.color = TeamColorRegistry.readable_on(colors["stripe"], MenuStyle.BROADCAST_BG)
	_lit_text = colors["text"]


func _tween_light(tween: Tween, lit: bool) -> void:
	_letter(lit)
	tween.tween_property(_bar, "anchor_right", 1.0 if lit else 0.0, _LIGHT_S)
	tween.tween_property(_label, "offset_left", LEFT_PX + (_STEP_PX if lit else 0.0), _LIGHT_S)


func _letter(lit: bool) -> void:
	_label.add_theme_color_override(&"font_color", _lit_text if lit else _rest)
	_note.add_theme_color_override(&"font_color", _lit_text if lit else MenuStyle.TEXT_DIM)
