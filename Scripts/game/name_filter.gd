class_name NameFilter

# The longest player name: what the settings field takes, what a saved name
# loads as, and what the host keeps of a joining peer's.
const MAX_LENGTH: int = 16

# A .txt is not a resource, so an export packs it only because each preset's
# include_filter names it (test_name_filter.gd holds the two together).
const WORD_LIST_PATH := "res://data/censored_words.txt"

static var _words: Array[String] = []
static var _loaded: bool = false

static func _ensure_loaded() -> void:
	if _loaded:
		return
	var file := FileAccess.open(WORD_LIST_PATH, FileAccess.READ)
	if not file:
		push_error("NameFilter: %s is missing, so no name is filtered" % WORD_LIST_PATH)
		_loaded = true
		return
	while not file.eof_reached():
		var word: String = _as_a_name_holds_it(file.get_line())
		if not word.is_empty():
			_words.append(word)
	_loaded = true

static func _normalize(name: String) -> String:
	var s: String = name.to_lower()
	s = s.replace("4", "a").replace("@", "a")
	s = s.replace("3", "e")
	s = s.replace("0", "o")
	s = s.replace("1", "i").replace("!", "i")
	s = s.replace("5", "s").replace("$", "s")
	return s

# A listed word in the form a name can contain it: names are letters and digits
# only and are compared normalized, so a word kept with its spaces or its own
# digits matches nothing.
static func _as_a_name_holds_it(word: String) -> String:
	var normalized: String = _normalize(word)
	var kept: String = ""
	for i: int in range(normalized.length()):
		var c: String = normalized[i]
		if is_alphanumeric(c):
			kept += c
	return kept


static func is_alphanumeric(player_name: String) -> bool:
	for i: int in range(player_name.length()):
		var code: int = player_name.unicode_at(i)
		var digit: bool = code >= 48 and code <= 57
		var upper: bool = code >= 65 and code <= 90
		var lower: bool = code >= 97 and code <= 122
		if not (digit or upper or lower):
			return false
	return true

static func is_clean(player_name: String) -> bool:
	_ensure_loaded()
	var normalized: String = _normalize(player_name)
	for word: String in _words:
		if normalized.contains(word):
			return false
	return true
