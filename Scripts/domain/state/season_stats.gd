class_name SeasonStats
extends RefCounted
## Everybody's running totals over a season's schedule or its playoffs, and which
## of the games they hold.

var lines: Array[SeasonStatLine] = []

var _counted := PackedByteArray()  # one a game, 1 once its box score is in


func _init(game_count: int = 0) -> void:
	_counted.resize(game_count)


func is_counted(game: int) -> bool:
	return game >= 0 and game < _counted.size() and _counted[game] != 0


# Adds a game's box score. Each game counts once; an empty box marks one nobody
# kept the statistics of.
func count_game(game: int, box: Array[SeasonStatLine]) -> void:
	if game < 0 or game >= _counted.size() or is_counted(game):
		return
	_counted[game] = 1
	for line: SeasonStatLine in box:
		_row_for(line).add_line(line)


func of_kind(kind: SeasonStatLine.Kind) -> Array[SeasonStatLine]:
	return lines.filter(func(line: SeasonStatLine) -> bool: return line.kind == kind)


func to_dict() -> Dictionary:
	var rows: Array = []
	for line: SeasonStatLine in lines:
		rows.append(line.to_array())
	return {"counted": _counted.duplicate(), "lines": rows}


# Empty totals for anything that is not `game_count` games' worth of them, a save
# from before a season kept any included. Rows of a club outside `clubs` are dropped.
static func from_variant(value: Variant, game_count: int, clubs: Array[int]) -> SeasonStats:
	var stats := SeasonStats.new(game_count)
	if not value is Dictionary:
		return stats
	var raw: Dictionary = value
	var counted: Variant = raw.get("counted")
	var rows: Variant = raw.get("lines")
	if not counted is PackedByteArray or (counted as PackedByteArray).size() != game_count \
			or not rows is Array:
		return stats
	stats._counted = (counted as PackedByteArray).duplicate()
	for row: Variant in (rows as Array):
		var line: SeasonStatLine = SeasonStatLine.from_variant(row)
		if line != null and clubs.has(line.club):
			stats.lines.append(line)
	return stats


func _row_for(game: SeasonStatLine) -> SeasonStatLine:
	for line: SeasonStatLine in lines:
		if line.is_same(game):
			return line
	var row := SeasonStatLine.new(game.kind, game.club)
	row.person = game.person
	lines.append(row)
	row.player_name = game.player_name
	return row
