class_name SeasonGameLine
extends PanelContainer

# One game of a season on one line: the player's own, against whom and how it
# went, or somebody else's, both clubs and the score.

signal watch_pressed

const _HEIGHT_PX: float = 44.0
const _CREST_PX: float = 30.0
const _NUMBER_PX: float = 34.0
const _ABBR_PX: float = 58.0
const _WATCH_PX: float = 36.0

var _row: HBoxContainer = null


func _init() -> void:
	custom_minimum_size.y = _HEIGHT_PX
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ground(MenuStyle.SURFACE_ELEV)
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.add_theme_constant_override(&"separation", 12)
	add_child(_row)


# A game of `club`'s, by its number (or its round, in the playoffs). `is_next`
# puts it on the club's own colors.
static func own(game: SeasonGame, club: int, is_next: bool = false) -> SeasonGameLine:
	var line := SeasonGameLine.new()
	var won: bool = game.is_won_by(club)
	var ink: Color = MenuStyle.TEXT_BODY if won else MenuStyle.TEXT_DIM
	var quiet: Color = MenuStyle.TEXT_DIM
	if is_next:
		var colors: Dictionary = TeamColorRegistry.get_ui_colors(club, 0)
		line._ground(colors["base"])
		ink = colors["text"]
		quiet = ink
	if not game.in_playoffs:
		var number: Label = LobbyRosterRow.label(16, quiet, MenuStyle.NAME_FONT)
		number.text = str(game.round_index + 1)
		number.custom_minimum_size.x = _NUMBER_PX
		line._row.add_child(number)
	line._add_crest(game.opponent_of(club))
	var who: Label = LobbyRosterRow.label(20, ink, MenuStyle.display_font_spaced())
	who.text = SeasonCopy.opponent_line(game, club)
	who.uppercase = true
	who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line._row.add_child(who)
	if game.in_playoffs:
		var round_label: Label = LobbyRosterRow.label(16, quiet, MenuStyle.NAME_FONT)
		round_label.text = TournamentCopy.round_name(game.round_index)
		line._row.add_child(round_label)
	if game.is_played:
		var score: Label = LobbyRosterRow.label(24, ink, MenuStyle.DISPLAY_FONT)
		score.text = SeasonCopy.result_text(game, club)
		line._row.add_child(score)
	elif is_next:
		var next: Label = LobbyRosterRow.label(16, ink, MenuStyle.name_font_spaced())
		next.text = TournamentCopy.t(&"SEASON_NEXT")
		line._row.add_child(next)
	return line


# A game between two other clubs, the visitors first.
static func other(game: SeasonGame) -> SeasonGameLine:
	var line := SeasonGameLine.new()
	for club: int in [game.away, game.home]:
		var ink: Color = MenuStyle.TEXT_BODY if game.is_won_by(club) else MenuStyle.TEXT_DIM
		line._add_crest(club)
		var abbr: Label = LobbyRosterRow.label(20, ink, MenuStyle.display_font_spaced())
		abbr.text = TeamColorRegistry.get_preset_abbr(club)
		abbr.custom_minimum_size.x = _ABBR_PX
		abbr.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line._row.add_child(abbr)
		var score: Label = LobbyRosterRow.label(24, ink, MenuStyle.DISPLAY_FONT)
		score.text = str(game.score_of(club))
		line._row.add_child(score)
	var overtime: Label = LobbyRosterRow.label(16, MenuStyle.TEXT_DIM, MenuStyle.NAME_FONT)
	overtime.text = TournamentCopy.t(&"SEASON_OT") if game.overtime else ""
	overtime.custom_minimum_size.x = _NUMBER_PX
	overtime.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	line._row.add_child(overtime)
	return line


# Room for a way into the game's replay at the end of the line, and the button
# in it when there is one: null when not. Every line of a list takes the room,
# so its scores stay in one column.
func add_watch(has_replay: bool) -> Button:
	if not has_replay:
		var gap := Control.new()
		gap.custom_minimum_size.x = _WATCH_PX
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_row.add_child(gap)
		return null
	var watch := Button.new()
	watch.text = "▶"
	watch.custom_minimum_size = Vector2(_WATCH_PX, _WATCH_PX)
	watch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	watch.add_theme_font_size_override(&"font_size", 15)
	MenuStyle.apply_focus_ring(watch)
	SoundManager.wire_button(watch)
	watch.pressed.connect(watch_pressed.emit)
	_row.add_child(watch)
	return watch


func _add_crest(club: int) -> void:
	var crest := ClubCrest.new(_CREST_PX, club)
	crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_row.add_child(crest)


func _ground(color: Color) -> void:
	var ground := StyleBoxFlat.new()
	ground.bg_color = color
	ground.content_margin_left = 16.0
	ground.content_margin_right = 16.0
	add_theme_stylebox_override(&"panel", ground)
