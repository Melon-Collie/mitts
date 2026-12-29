class_name BracketPanel
extends Control
## A tournament drawn as a bracket: its two halves come in from the sides to the
## final, with the cup and its champion over it and the player's next game under
## it. A winner's way on is drawn in its club's color, and the game the player
## plays next is framed.

const SIZE := Vector2(1808.0, 780.0)

const _COLUMN_PX: float = 312.0
const _COLUMN_GAP_PX: float = 62.0
const _LINE_GAP_PX: float = 2.0
const _CELL := Vector2(_COLUMN_PX, BracketLine.HEIGHT_PX * 2.0 + _LINE_GAP_PX)
# Each game's column, counted from the left, and the height of its middle.
const _COLUMNS: Array[int] = [0, 0, 4, 4, 1, 3, 2]
const _MIDDLES: Array[float] = [230.0, 590.0, 230.0, 590.0, 410.0, 410.0, 410.0]
const _HEADED_ROUNDS: Array[int] = [0, 1, 2, 1, 0]
const _CUP_PX: float = 150.0
const _CUP_TOP: float = 48.0
const _CUP_AIR_PX: float = 12.0
const _CHAMPION := Rect2(748.0, 212.0, _COLUMN_PX, 92.0)
const _NEXT_TOP: float = 530.0
const _NEXT_CREST_PX: float = 120.0
const _WAY_PX: float = 2.0
const _WON_WAY_PX: float = 5.0
const _FRAME_PX: float = 4.0
const _FRAME_GAP_PX: float = 5.0
const _PLAY_IN_S: float = 0.9

var _lines: Array[BracketLine] = []  # two a game: game * 2 + line
# The color of the way out of each game, the final's leading to the cup.
var _ways: Array[Color] = []
var _way_won: Array[bool] = []
var _next_game: int = TournamentRules.NO_GAME
var _drawn: float = 1.0  # how much of the won ways shows, 0..1
var _cup: CupEmblem = null
var _champion_plate: ClubBanner = null
var _champion_name: Label = null
var _next: HBoxContainer = null
var _next_home: ClubCrest = null
var _next_away: ClubCrest = null
var _status: Label = null


func _init() -> void:
	custom_minimum_size = SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ways.resize(TournamentState.GAME_COUNT)
	_way_won.resize(TournamentState.GAME_COUNT)
	for column: int in _HEADED_ROUNDS.size():
		_add_heading(column)
	for game: int in TournamentState.GAME_COUNT:
		for line: int in 2:
			var made := BracketLine.new()
			made.position = _cell(game).position \
					+ Vector2(0.0, line * (BracketLine.HEIGHT_PX + _LINE_GAP_PX))
			made.size = Vector2(_COLUMN_PX, BracketLine.HEIGHT_PX)
			_lines.append(made)
			add_child(made)
	_build_champion()
	_build_next()


func show_state(state: TournamentState) -> void:
	_next_game = TournamentRules.player_game(state)
	for game: int in TournamentState.GAME_COUNT:
		for line: int in 2:
			_lines[game * 2 + line].show_game(state, game, line)
		var winner: int = TournamentRules.winner(state, game)
		_way_won[game] = winner != TournamentRules.NO_CLUB
		_ways[game] = MenuStyle.TEXT_SEP
		if _way_won[game]:
			_ways[game] = TeamColorRegistry.readable_on(
					TeamColorRegistry.get_ui_colors(winner, 0)["base"], MenuStyle.BROADCAST_BG)
	_show_champion(TournamentRules.champion(state))
	_show_next(state)
	queue_redraw()


# Draws the won ways in from their games.
func play_in() -> void:
	_draw_ways_to(0.0)
	var tween: Tween = create_tween()
	tween.tween_method(_draw_ways_to, 0.0, 1.0, _PLAY_IN_S) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


func _draw_ways_to(share: float) -> void:
	_drawn = share
	queue_redraw()


func _draw() -> void:
	for game: int in TournamentState.GAME_COUNT:
		var way: PackedVector2Array = _way_from(game, _way_won[game])
		draw_polyline(way, MenuStyle.TEXT_SEP, _WAY_PX)
		if _way_won[game] and _drawn > 0.0:
			draw_polyline(_first_part(way, _drawn), _ways[game], _WON_WAY_PX)
	if _next_game != TournamentRules.NO_GAME:
		draw_rect(_cell(_next_game).grow(_FRAME_GAP_PX), MenuStyle.BROADCAST_CREAM, false,
				_FRAME_PX)


static func _cell(game: int) -> Rect2:
	return Rect2(Vector2(_COLUMNS[game] * (_COLUMN_PX + _COLUMN_GAP_PX),
			_MIDDLES[game] - _CELL.y * 0.5), _CELL)


# From a game's inner edge to the line its winner takes in the next one, or from
# the final up to the champion's plate, or to the cup while nobody has won it.
static func _way_from(game: int, won: bool) -> PackedVector2Array:
	var from: Rect2 = _cell(game)
	if game == TournamentRules.FINAL:
		return PackedVector2Array([Vector2(from.get_center().x, from.position.y),
				Vector2(from.get_center().x,
						_CHAMPION.end.y if won else _CUP_TOP + _CUP_PX + _CUP_AIR_PX)])
	var fed: int = TournamentRules.next_game(game)
	var to: Rect2 = _cell(fed)
	var rightward: bool = to.position.x > from.position.x
	var out := Vector2(from.end.x if rightward else from.position.x, from.get_center().y)
	var into := Vector2(to.position.x if rightward else to.end.x, to.position.y
			+ (game % 2) * (BracketLine.HEIGHT_PX + _LINE_GAP_PX) + BracketLine.HEIGHT_PX * 0.5)
	var bend_x: float = (out.x + into.x) * 0.5
	return PackedVector2Array([out, Vector2(bend_x, out.y), Vector2(bend_x, into.y), into])


static func _first_part(way: PackedVector2Array, share: float) -> PackedVector2Array:
	var length: float = 0.0
	for i: int in range(1, way.size()):
		length += way[i - 1].distance_to(way[i])
	var left: float = length * share
	var part := PackedVector2Array([way[0]])
	for i: int in range(1, way.size()):
		var step: float = way[i - 1].distance_to(way[i])
		if step >= left:
			part.append(way[i - 1].move_toward(way[i], left))
			break
		part.append(way[i])
		left -= step
	return part


func _add_heading(column: int) -> void:
	var heading: Label = LobbyRosterRow.label(24, MenuStyle.TEXT_DIM,
			MenuStyle.display_font_spaced())
	heading.text = TournamentCopy.round_name(_HEADED_ROUNDS[column])
	heading.uppercase = true
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.position.x = column * (_COLUMN_PX + _COLUMN_GAP_PX)
	heading.size.x = _COLUMN_PX
	add_child(heading)


func _build_champion() -> void:
	_cup = CupEmblem.new(_CUP_PX)
	_cup.position = Vector2(_CHAMPION.get_center().x - _CUP_PX * 0.5, _CUP_TOP)
	_cup.size = Vector2(_CUP_PX, _CUP_PX)
	add_child(_cup)
	_champion_plate = ClubBanner.new(_CHAMPION.size.y * 1.15, 5.0, 1.0)
	_champion_plate.position = _CHAMPION.position
	_champion_plate.size = _CHAMPION.size
	add_child(_champion_plate)
	_champion_name = LobbyRosterRow.label(32, Color.WHITE, MenuStyle.display_font_spaced())
	_champion_name.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_champion_name.offset_left = 18.0
	_champion_plate.add_child(_champion_name)


func _show_champion(club: int) -> void:
	var known: bool = club != TournamentRules.NO_CLUB
	_cup.set_won(known)
	_champion_plate.visible = known
	_champion_name.text = TournamentCopy.club_name(club).to_upper() if known else ""
	if known:
		_champion_plate.set_club(club)
		_champion_name.add_theme_color_override(&"font_color", _champion_plate.ink())


func _build_next() -> void:
	var under: VBoxContainer = LobbyRosterRow.column()
	under.alignment = BoxContainer.ALIGNMENT_BEGIN
	under.add_theme_constant_override(&"separation", 10)
	under.position = Vector2(_COLUMN_PX + _COLUMN_GAP_PX, _NEXT_TOP)
	under.size.x = SIZE.x - under.position.x * 2.0
	add_child(under)
	_next = HBoxContainer.new()
	_next.alignment = BoxContainer.ALIGNMENT_CENTER
	_next.add_theme_constant_override(&"separation", 36)
	under.add_child(_next)
	_next_home = ClubCrest.new(_NEXT_CREST_PX)
	_next.add_child(_next_home)
	var versus: Label = LobbyRosterRow.label(44, MenuStyle.TEXT_DIM, MenuStyle.DISPLAY_FONT)
	versus.text = TournamentCopy.t(&"TOURNAMENT_VS")
	_next.add_child(versus)
	_next_away = ClubCrest.new(_NEXT_CREST_PX)
	_next.add_child(_next_away)
	_status = LobbyRosterRow.label(34, MenuStyle.BROADCAST_CREAM, MenuStyle.display_font_spaced())
	_status.uppercase = true
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	under.add_child(_status)


func _show_next(state: TournamentState) -> void:
	_status.text = TournamentCopy.status_line(state)
	_next.visible = _next_game != TournamentRules.NO_GAME
	if _next.visible:
		_next_home.set_club(TournamentRules.home_club(state, _next_game))
		_next_away.set_club(TournamentRules.away_club(state, _next_game))
