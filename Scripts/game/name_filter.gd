class_name NameFilter

# The longest player name: what the settings field takes, what a saved name
# loads as, and what the host keeps of a joining peer's.
const MAX_LENGTH: int = 16

# A .txt is not a resource, so an export packs it only because each preset's
# include_filter names it (test_name_filter.gd holds the two together).
const WORD_LIST_PATH := "res://data/censored_words.txt"

# Real names that hold a listed word ("Hancock"), one a line.
const REAL_NAMES_PATH := "res://data/allowed_names.txt"
# Listed words too short to look for inside a name, being in thousands of real
# ones (Smith, Cassidy, Essex): each is refused only standing as a word.
const WHOLE_WORD_ONLY: Array[String] = ["ass", "cum", "sex", "sm", "tit", "xx"]

static var _words: Array[String] = []
static var _real_names: Array[String] = []
static var _loaded: bool = false

static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_words = _read_list(WORD_LIST_PATH)
	_real_names = _read_list(REAL_NAMES_PATH)
	# Longest first, so a name inside a longer one is not cut out of it.
	_real_names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())


static func _read_list(path: String) -> Array[String]:
	var entries: Array[String] = []
	var file := FileAccess.open(path, FileAccess.READ)
	if not file:
		push_error("NameFilter: %s is missing" % path)
		return entries
	while not file.eof_reached():
		var entry: String = _as_a_name_holds_it(file.get_line())
		if not entry.is_empty():
			entries.append(entry)
	return entries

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
	var searched: String = _normalize(player_name)
	for real: String in _real_names:
		searched = searched.replace(real, " ")
	var standing: Array[String] = _words_in(player_name)
	for word: String in _words:
		if word in standing:
			return false
		if word not in WHOLE_WORD_ONLY and searched.contains(word):
			return false
	return true


# The words a name reads as, normalized: the whole of it, and its pieces split
# where a capital follows a small letter and where digits begin or end. Digits
# split a name only as typed, so "a55" is still found by the whole.
static func _words_in(player_name: String) -> Array[String]:
	var words: Array[String] = [_normalize(player_name)]
	var piece: String = ""
	for i: int in range(player_name.length()):
		var c: String = player_name[i]
		var before: String = player_name[i - 1] if i > 0 else c
		var capital_after_small: bool = c != c.to_lower() and before != before.to_upper()
		if capital_after_small or c.is_valid_int() != before.is_valid_int():
			words.append(_normalize(piece))
			piece = ""
		piece += c
	words.append(_normalize(piece))
	return words
