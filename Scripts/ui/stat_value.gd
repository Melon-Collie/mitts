class_name StatValue
## Numbers out of the backend's JSON. Supabase returns a numeric as a string or
## a float depending on the column, and a missing one as null: these take
## whatever arrives, reading anything else as zero.


static func whole(value: Variant) -> int:
	return int(real(value))


static func real(value: Variant) -> float:
	match typeof(value):
		TYPE_INT, TYPE_FLOAT:
			return float(value)
		TYPE_STRING:
			return str(value).to_float()
	return 0.0


# A percentage, or a dash where there is nothing to take one of.
static func percent(value: Variant, known: bool = true) -> String:
	return "%.1f%%" % real(value) if known and value != null else "—"


static func minutes(seconds: Variant) -> String:
	var s: int = whole(seconds)
	@warning_ignore("integer_division")
	return "%d:%02d" % [s / 60, s % 60]
