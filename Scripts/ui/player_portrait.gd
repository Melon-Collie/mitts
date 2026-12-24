class_name PlayerPortrait
extends Control

# One player's head and shoulders in the team kit, for a roster card. Drawn as
# they come on and then left as a picture.

# How far up a medium build the frame starts, and how much of him it holds: a
# head's clearance over the helmet down to the chest.
const _FROM_M: float = 1.24
const _TALL_M: float = 0.70
# Behind him, the club's primary this far to black: a jersey is the color of the
# card it is on, home or away.
const _BACKING_DARK: float = 0.62

var _size_px: Vector2 = Vector2.ZERO
var _inward: float = 1.0
var _backing: ColorRect = null
var _stage: FigureStage = null
var _shown_key: String = ""


# `inward` is the side he turns toward, as FigureStage has it.
func _init(size_px: Vector2, inward: float) -> void:
	_size_px = size_px
	_inward = inward
	custom_minimum_size = size_px
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	_backing = ColorRect.new()
	_backing.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_backing.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_backing)


# Null shows nobody. The same look in the same club's colors stays as drawn.
func show_player(look: PlayerLook, club: int, team_id: int) -> void:
	visible = look != null
	var key: String = "" if look == null else "%d/%d/%s" % [club, team_id, look.figure_key()]
	if key == _shown_key:
		return
	_shown_key = key
	if _stage != null:
		_stage.clear()
	if look == null:
		return
	_backing.color = (TeamColorRegistry.get_preset(club)["primary"] as Color).darkened(_BACKING_DARK)
	if _stage == null:
		var px_per_m: float = _size_px.y / _TALL_M
		_stage = FigureStage.new(_size_px, px_per_m, -_FROM_M * px_per_m)
		_stage.holds_still = true
		_stage.size = _size_px
		add_child(_stage)
	# Every build is drawn to one height, so the heads line up across the cards.
	_stage.add_figure(look, false, TeamColorRegistry.get_colors(club, team_id),
			FigurePoses.Pose.READY, _size_px.x * 0.5, _inward, 0.0,
			float(PlayerAttributes.HEIGHT_MEDIUM) / float(look.attributes.height))
