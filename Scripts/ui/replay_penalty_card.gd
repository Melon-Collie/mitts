class_name ReplayPenaltyCard
extends PanelContainer

# Who is serving what where the replay stands: the strength over a line a man
# with his name, the foul, and his clock or where the call stands.

var _strength: Label = null
var _lines: Label = null
var _shown: String = ""


func _init() -> void:
	add_theme_stylebox_override(&"panel", MenuStyle.broadcast_panel(14, 8))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var column: VBoxContainer = LobbyRosterRow.column()
	add_child(column)
	_strength = LobbyRosterRow.label(20, Color.WHITE, MenuStyle.display_font_spaced())
	column.add_child(_strength)
	_lines = LobbyRosterRow.label(14, MenuStyle.BROADCAST_CREAM, MenuStyle.NAME_FONT)
	column.add_child(_lines)
	hide()


# `name_of` is peer id -> display name.
func show_ledger(ledger: PenaltyLedger, team_size: int, inks: Array[Color],
		name_of: Callable) -> void:
	visible = not ledger.is_empty()
	if not visible:
		return
	var home: int = ledger.strength(0, team_size)
	var away: int = ledger.strength(1, team_size)
	var lines: PackedStringArray = []
	for entry: PenaltyLedger.Entry in ledger.entries:
		lines.append(tr(&"REPLAY_PENALTY_LINE") % [name_of.call(entry.peer_id),
				tr(PenaltyRules.name_key(entry.foul)), _standing(entry)])
	var text: String = "%d|%d|%s" % [home, away, "\n".join(lines)]
	if text == _shown:
		return
	_shown = text
	_strength.text = tr(&"PENALTY_STRENGTH") % [maxi(home, away), mini(home, away)]
	_strength.add_theme_color_override(&"font_color", MenuStyle.GOLD if home == away
			else inks[0 if home > away else 1])
	_lines.text = "\n".join(lines)
	reset_size()


func _standing(entry: PenaltyLedger.Entry) -> String:
	match entry.state:
		PenaltyLedger.State.SERVING:
			return HudChrome.format_clock(entry.remaining)
		PenaltyLedger.State.PENDING:
			return tr(&"PENALTY_DELAYED_TITLE")
		PenaltyLedger.State.SHOT:
			return tr(&"PENALTY_SHOT_TITLE")
	return tr(&"PENALTY_BOX_TITLE")
