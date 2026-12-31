class_name SeasonStatBook
extends RefCounted
## Every player's numbers over a stretch of a season, a line each.

# By SeasonStatLine.key.
var _lines: Dictionary[String, SeasonStatLine] = {}


func is_empty() -> bool:
	return _lines.is_empty()


# One game's lines, added to their players' totals.
func add_game(game: Array[SeasonStatLine]) -> void:
	for line: SeasonStatLine in game:
		if _lines.has(line.key):
			_lines[line.key].add(line)
		else:
			_lines[line.key] = SeasonStatLine.from_variant(line.to_array())


# Null for a player who has not played.
func line_of(key: String) -> SeasonStatLine:
	return _lines.get(key)


func skaters() -> Array[SeasonStatLine]:
	return _lines.values().filter(func(line: SeasonStatLine) -> bool: return not line.is_goalie())


func goalies() -> Array[SeasonStatLine]:
	return _lines.values().filter(func(line: SeasonStatLine) -> bool: return line.is_goalie())


func to_array() -> Array:
	return _lines.values().map(func(line: SeasonStatLine) -> Array: return line.to_array())


# Null for anything that is not a book.
static func from_variant(value: Variant) -> SeasonStatBook:
	if not value is Array:
		return null
	var book := SeasonStatBook.new()
	for raw: Variant in (value as Array):
		var line: SeasonStatLine = SeasonStatLine.from_variant(raw)
		if line == null:
			return null
		book._lines[line.key] = line
	return book
