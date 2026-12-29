class_name BracketLine
extends Control

# One club's line in a bracket game, on its own colors: seed, crest, name and
# score. A beaten club goes dark, and a club not yet known leaves an empty plate.

const HEIGHT_PX: float = 60.0

const _STRIPE_PX: float = 4.0
const _PLAYER_BAR_PX: float = 7.0
const _LEFT_PX: float = 16.0
const _RIGHT_PX: float = 14.0
const _CREST_PX: float = 42.0
const _SEED_PX: float = 14.0
const _NAME_FONT_PX: int = 25
const _SCORE_FONT_PX: int = 30
const _OVERTIME_FONT_PX: int = 21
const _EMPTY := Color(MenuStyle.SURFACE_ELEV, 0.55)
const _LOST_STRENGTH: float = 0.45

# Says "this club is yours".
var player_bar: ColorRect = null

var _fill: ColorRect = null
var _stripe: ColorRect = null
var _row: HBoxContainer = null
var _seed: Label = null
var _crest: ClubCrest = null
var _name: Label = null
var _score: Label = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill = _block(Control.PRESET_FULL_RECT)
	_stripe = _block(Control.PRESET_BOTTOM_WIDE)
	_stripe.offset_top = -_STRIPE_PX
	player_bar = _block(Control.PRESET_LEFT_WIDE)
	player_bar.offset_right = _PLAYER_BAR_PX
	player_bar.color = MenuStyle.BROADCAST_CREAM
	_row = HBoxContainer.new()
	_row.add_theme_constant_override(&"separation", 8)
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_row.offset_left = _LEFT_PX
	_row.offset_right = -_RIGHT_PX
	add_child(_row)
	_seed = LobbyRosterRow.label(17, Color.WHITE, MenuStyle.NAME_FONT)
	_seed.custom_minimum_size.x = _SEED_PX
	_row.add_child(_seed)
	_crest = ClubCrest.new(_CREST_PX)
	_crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(_crest)
	_name = LobbyRosterRow.label(_NAME_FONT_PX, Color.WHITE, MenuStyle.display_font_spaced())
	_name.uppercase = true
	_name.clip_text = true
	_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_row.add_child(_name)
	_score = LobbyRosterRow.label(_SCORE_FONT_PX, Color.WHITE, MenuStyle.DISPLAY_FONT)
	_row.add_child(_score)


func show_game(state: TournamentState, game: int, line: int) -> void:
	var club: int = TournamentRules.entrant(state, game, line)
	var known: bool = club != TournamentRules.NO_CLUB
	_row.visible = known
	_stripe.visible = known
	player_bar.visible = known and club == state.player_club
	_fill.color = _EMPTY
	if not known:
		return
	var winner: int = TournamentRules.winner(state, game)
	_wear(club, winner != TournamentRules.NO_CLUB and club != winner)
	_seed.text = str(TournamentRules.seed_of(state, club) + 1)
	_name.text = TournamentCopy.club_name(club)
	_score.text = ""
	if state.is_played(game):
		_show_score(state.home_score(game) if club == TournamentRules.home_club(state, game)
				else state.away_score(game), club == winner and state.went_to_overtime(game))


func _wear(club: int, lost: bool) -> void:
	_crest.set_club(club)
	var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
	_stripe.visible = not lost
	_stripe.color = colors["stripe"]
	_fill.color = MenuStyle.SURFACE_ELEV if lost else colors["base"]
	_crest.ground = _fill.color
	_crest.strength = _LOST_STRENGTH if lost else 1.0
	var ink: Color = MenuStyle.TEXT_DIM if lost else colors["text"]
	for label: Label in [_seed, _name, _score]:
		label.add_theme_color_override(&"font_color", ink)


func _show_score(score: int, won_in_overtime: bool) -> void:
	_score.text = TournamentCopy.t(&"TOURNAMENT_SCORE_OT") % score if won_in_overtime \
			else str(score)
	_score.add_theme_font_size_override(&"font_size",
			_OVERTIME_FONT_PX if won_in_overtime else _SCORE_FONT_PX)


func _block(preset: Control.LayoutPreset) -> ColorRect:
	var block := ColorRect.new()
	block.set_anchors_and_offsets_preset(preset)
	block.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(block)
	return block
