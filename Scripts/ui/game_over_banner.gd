class_name GameOverBanner
extends Control

# The final result across the top of the screen, in the winning club's colors:
# what it means to the player on the left, the score in the middle, the winner's
# crest running off the right. Edged in gold for a victory, darkened for a
# defeat, plain for a tie. What it did to a tournament hangs under the score.

const HEIGHT: float = 184.0

const _STRIPE_PX: float = 8.0
const _CREST_PX: float = 380.0
const _DEFEAT_SHADE := Color(MenuStyle.BROADCAST_BG, 0.66)
const _SCORE_WIDTH: float = 660.0
const _BADGE := Vector2(156.0, 104.0)
const _BADGE_CREST_PX: float = 190.0
const _HEADLINE_PX: int = 88
# A club's name runs longer than a word about the player's own night.
const _CLUB_HEADLINE_PX: int = 58
const _SCORE_PX: int = 116
const _OUTCOME_PX: int = 22
const _CUP_OUTCOME_PX: int = 44
const _CUP_PX: float = 68.0
const _CUP_OVERSCALE: float = 1.35

var _ground: ClubBanner = null
var _shade: ColorRect = null
var _gold_edge: ColorRect = null
var _headline: Label = null
var _headline_px: int = _HEADLINE_PX
var _winner_line: Label = null
var _badges: Array[TeamBadge] = []
var _scores: Array[Label] = []
var _stripes: Array[ColorRect] = []
var _outcome: PanelContainer = null
var _outcome_label: Label = null
var _cup: CupEmblem = null
var _cup_tween: Tween = null


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	custom_minimum_size.y = HEIGHT
	var plain := ColorRect.new()
	plain.color = MenuStyle.BROADCAST_BG
	_fill(plain)
	_ground = ClubBanner.new(_CREST_PX, _STRIPE_PX, 1.0)
	_fill(_ground)
	_shade = ColorRect.new()
	_shade.color = _DEFEAT_SHADE
	_fill(_shade)
	_gold_edge = ColorRect.new()
	_gold_edge.color = MenuStyle.GOLD
	_gold_edge.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_gold_edge.offset_top = -_STRIPE_PX
	add_child(_gold_edge)
	_build_outcome()
	_build_lettering()
	_build_score()


func show_result(summary: GameOverSummary) -> void:
	var tied: bool = summary.home_score == summary.away_score
	var home_won: bool = summary.home_score > summary.away_score
	var winner: int = summary.home_club if home_won else summary.away_club
	var in_colors: bool = not tied and winner >= 0
	var won: bool = summary.personal == GameOverSummary.Personal.VICTORY
	var lost: bool = summary.personal == GameOverSummary.Personal.DEFEAT
	_ground.visible = in_colors
	if in_colors:
		_ground.set_club(winner)
	_shade.visible = lost
	_gold_edge.visible = won

	var ink: Color = _ground.ink() if in_colors and not lost else MenuStyle.BROADCAST_CREAM
	_headline.add_theme_color_override(&"font_color", ink)
	_winner_line.add_theme_color_override(&"font_color", ink)
	_winner_line.visible = won or lost
	_winner_line.text = summary.result_text
	_headline.text = summary.result_text
	if won or lost:
		_headline.text = tr(&"GAME_OVER_VICTORY") if won else tr(&"GAME_OVER_DEFEAT")
	_headline_px = _HEADLINE_PX if won or lost else _CLUB_HEADLINE_PX
	_fit_headline()

	# Away first, as the scorebug lists them.
	var clubs: Array[int] = [summary.away_club, summary.home_club]
	var goals: Array[int] = [summary.away_score, summary.home_score]
	for i: int in 2:
		var club: int = clubs[i]
		_badges[i].set_team(club, TeamColorRegistry.get_preset_abbr(club) if club >= 0 else "")
		_stripes[i].color = TeamColorRegistry.get_preset(club).primary if club >= 0 \
				else MenuStyle.TEXT_DIM
		_scores[i].text = str(goals[i])
		var beaten: bool = goals[i] < goals[1 - i]
		_scores[i].add_theme_color_override(&"font_color",
				MenuStyle.TEXT_DIM if beaten else MenuStyle.BROADCAST_CREAM)


# What the result did to the player's tournament, empty for nothing to say yet.
func set_outcome(outcome: String, won_cup: bool) -> void:
	_outcome.visible = not outcome.is_empty()
	_cup.visible = won_cup
	_outcome_label.text = outcome
	_outcome_label.uppercase = won_cup
	_outcome_label.add_theme_font_size_override(&"font_size",
			_CUP_OUTCOME_PX if won_cup else _OUTCOME_PX)
	_outcome_label.add_theme_color_override(&"font_color",
			MenuStyle.GOLD if won_cup else MenuStyle.BROADCAST_CREAM)


# The cup lands the way a first star does: a spring from an overscale.
func play_cup(delay: float) -> void:
	stop_cup()
	_outcome.modulate.a = 0.0
	_cup_tween = create_tween()
	_cup_tween.tween_interval(delay)
	_cup_tween.tween_callback(func() -> void:
		_outcome.pivot_offset = Vector2(_outcome.size.x * 0.5, 0.0)
		_outcome.scale = Vector2.ONE * _CUP_OVERSCALE)
	_cup_tween.tween_property(_outcome, "modulate:a", 1.0, 0.2)
	_cup_tween.parallel().tween_property(_outcome, "scale", Vector2.ONE, 0.5) \
		.set_trans(Tween.TRANS_SPRING).set_ease(Tween.EASE_OUT)


func stop_cup() -> void:
	if _cup_tween != null:
		_cup_tween.kill()
	_outcome.modulate.a = 1.0
	_outcome.scale = Vector2.ONE


func _fit_headline() -> void:
	MenuStyle.fit_label_to_width(_headline, _headline_px)


func _build_lettering() -> void:
	var column: VBoxContainer = LobbyRosterRow.column()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.anchor_right = 0.5
	column.offset_right = -_SCORE_WIDTH * 0.5 - _STRIPE_PX
	column.offset_left = PlayerBanner.SIDE_PX
	column.offset_bottom = -_STRIPE_PX
	_headline = LobbyRosterRow.label(_HEADLINE_PX, Color.WHITE, MenuStyle.display_font_spaced())
	# Tall type carries more leading than the banner has room for.
	_headline.add_theme_constant_override(&"line_spacing", 0)
	_headline.clip_text = true
	_headline.resized.connect(_fit_headline)
	column.add_child(_headline)
	_winner_line = LobbyRosterRow.label(26, Color.WHITE, MenuStyle.display_font_spaced())
	column.add_child(_winner_line)
	add_child(column)


# [stripe|AWAY]  2  FINAL  3  [HOME|stripe]
func _build_score() -> void:
	var plate := ColorRect.new()
	plate.color = MenuStyle.BROADCAST_BG
	plate.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	plate.offset_left = -_SCORE_WIDTH * 0.5
	plate.offset_right = _SCORE_WIDTH * 0.5
	plate.offset_bottom = HEIGHT
	add_child(plate)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"separation", 0)
	plate.add_child(row)
	var parts: Array[Array] = [[], []]
	for i: int in 2:
		var stripe := ColorRect.new()
		stripe.custom_minimum_size.x = _STRIPE_PX
		_stripes.append(stripe)
		var badge := TeamBadge.new(_BADGE.x, _BADGE_CREST_PX, 38, 30.0,
				HORIZONTAL_ALIGNMENT_CENTER, i == 1)
		_badges.append(badge)
		var score: Label = LobbyRosterRow.label(_SCORE_PX, Color.WHITE, MenuStyle.DISPLAY_FONT)
		score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_scores.append(score)
		parts[i] = [stripe, badge, score]
	parts[1].reverse()
	for part: Control in parts[0]:
		row.add_child(part)
	var tag: Label = LobbyRosterRow.label(20, MenuStyle.TEXT_DIM, MenuStyle.display_font_spaced())
	tag.text = tr(&"FINAL")
	row.add_child(tag)
	for part: Control in parts[1]:
		row.add_child(part)


func _build_outcome() -> void:
	_outcome = PanelContainer.new()
	_outcome.add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(30, 8))
	_outcome.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_outcome.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_outcome.visible = false
	add_child(_outcome)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override(&"separation", 18)
	_outcome.add_child(row)
	_cup = CupEmblem.new(_CUP_PX)
	_cup.set_won(true)
	_cup.visible = false
	row.add_child(_cup)
	_outcome_label = LobbyRosterRow.label(_OUTCOME_PX, Color.WHITE, MenuStyle.display_font_spaced())
	row.add_child(_outcome_label)


func _fill(layer: Control) -> void:
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
