class_name SeasonLeaders
extends VBoxContainer
## The league's leaders in a few numbers, a short list each. Says when they come
## while nobody has played.

const _SHOWN: int = 3
const _ROW_PX: float = 36.0
const _CREST_PX: float = 28.0

func _init() -> void:
	add_theme_constant_override(&"separation", 3)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# The playoffs' leaders once they have any.
func show_season(season: SeasonState) -> void:
	for old: Node in get_children():
		remove_child(old)
		old.queue_free()
	var in_playoffs: bool = not season.playoff_stats.lines.is_empty()
	var stats: SeasonStats = season.playoff_stats if in_playoffs else season.stats
	add_child(SeasonHomePage.heading(
			&"SEASON_PLAYOFF_LEADERS" if in_playoffs else &"SEASON_LEADERS"))
	if stats.lines.is_empty():
		var none: Label = LobbyRosterRow.label(18, MenuStyle.TEXT_DIM, MenuStyle.UI_FONT)
		none.text = tr(&"SEASON_NO_STATS")
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		add_child(none)
		return
	_add_list(&"CAREER_POINTS", SeasonStatTable.Column.POINTS, stats, SeasonStatLine.Kind.SKATER)
	_add_list(&"CAREER_GOALS", SeasonStatTable.Column.GOALS, stats, SeasonStatLine.Kind.SKATER)
	_add_list(&"SEASON_SAVE_SHARE", SeasonStatTable.Column.SAVE_SHARE, stats,
			SeasonStatLine.Kind.GOALIE)


func _add_list(title_key: StringName, column: SeasonStatTable.Column, stats: SeasonStats,
		kind: SeasonStatLine.Kind) -> void:
	var title: Label = LobbyRosterRow.label(15, MenuStyle.TEXT_DIM, MenuStyle.name_font_spaced())
	title.text = tr(title_key)
	title.uppercase = true
	add_child(title)
	var order: Array[SeasonStatLine] = SeasonStatRules.ranked(stats.of_kind(kind),
			SeasonStatTable.value_of.bind(column))
	for line: SeasonStatLine in order.slice(0, _SHOWN):
		add_child(_leader(line, SeasonStatTable.text_of(line, column)))


func _leader(line: SeasonStatLine, amount: String) -> Control:
	var plate: PanelContainer = SeasonHomePage.plate(_ROW_PX)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 12)
	plate.add_child(row)
	row.add_child(ClubCrest.new(_CREST_PX, line.club))
	var ink: Color = SeasonStatTable.ink_for(line)
	var who: Label = LobbyRosterRow.label(20, ink, MenuStyle.display_font_spaced())
	who.text = line.player_name
	who.uppercase = true
	who.clip_text = true
	who.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(who)
	var number: Label = LobbyRosterRow.label(24, ink, MenuStyle.DISPLAY_FONT)
	number.text = amount
	row.add_child(number)
	return plate
