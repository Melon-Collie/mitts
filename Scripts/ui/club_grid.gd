class_name ClubGrid
extends GridContainer

# Every club as a tile in its own colors, the chosen one framed.

signal picked(club: int)

const _COLUMNS: int = 4
const _GAP_PX: int = 6
const _POPUP_TILE := Vector2(200.0, 64.0)

var _tiles: Dictionary[int, ClubTile] = {}


func _init(tile_size: Vector2 = _POPUP_TILE) -> void:
	columns = _COLUMNS
	add_theme_constant_override(&"h_separation", _GAP_PX)
	add_theme_constant_override(&"v_separation", _GAP_PX)
	for club: int in TeamColorRegistry.get_all_slots():
		var tile := ClubTile.new(club, tile_size)
		tile.pressed.connect(picked.emit.bind(club))
		_tiles[club] = tile
		add_child(tile)


func select(chosen: int) -> void:
	for club: int in _tiles:
		_tiles[club].set_chosen(club == chosen)


func button(club: int) -> Button:
	return _tiles.get(club)
