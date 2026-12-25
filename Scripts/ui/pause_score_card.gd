class_name PauseScoreCard
extends VBoxContainer

# The score across the top of the pause menu, away first: each club's half in its
# own colors, over a line saying whether the game has stopped.

const _HALF_PX: float = 156.0
const _CREST_PX: float = 190.0
const _STRIPE_PX: float = 6.0
const _SCORE_PX: int = 96
const _STATUS_PX: float = 44.0

var _halves: Array[ClubBanner] = []
var _abbrs: Array[Label] = []
var _scores: Array[Label] = []
var _status: Label = null


func _init() -> void:
	add_theme_constant_override(&"separation", 0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 0)
	add_child(row)
	for side: int in 2:
		row.add_child(_build_half())
	_status = LobbyRosterRow.label(20, MenuStyle.TEXT_DIM, MenuStyle.display_font_spaced())
	_status.uppercase = true
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var strip := PanelContainer.new()
	strip.custom_minimum_size.y = _STATUS_PX
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(0, 0))
	strip.add_child(_status)
	add_child(strip)


# -1 for a club not known yet.
func show_clubs(home: int, away: int) -> void:
	var clubs: Array[int] = [away, home]
	for i: int in 2:
		_halves[i].set_club(maxi(clubs[i], 0))
		_abbrs[i].text = TeamColorRegistry.get_preset_abbr(maxi(clubs[i], 0))
		for label: Label in [_abbrs[i], _scores[i]]:
			label.add_theme_color_override(&"font_color", _halves[i].ink())


func show_score(home: int, away: int) -> void:
	_scores[0].text = str(away)
	_scores[1].text = str(home)


func show_status(text: String, stopped: bool) -> void:
	_status.text = text
	_status.add_theme_color_override(&"font_color",
			MenuStyle.GOLD if stopped else MenuStyle.TEXT_DIM)


func _build_half() -> ClubBanner:
	var half := ClubBanner.new(_CREST_PX, _STRIPE_PX, 1.0)
	half.custom_minimum_size.y = _HALF_PX
	half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_halves.append(half)
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lettering.offset_left = 22.0
	lettering.offset_bottom = -_STRIPE_PX
	lettering.add_theme_constant_override(&"separation", -14)
	half.add_child(lettering)
	var abbr: Label = LobbyRosterRow.label(24, Color.WHITE, MenuStyle.display_font_spaced())
	lettering.add_child(abbr)
	_abbrs.append(abbr)
	var score: Label = LobbyRosterRow.label(_SCORE_PX, Color.WHITE, MenuStyle.DISPLAY_FONT)
	lettering.add_child(score)
	_scores.append(score)
	return half
