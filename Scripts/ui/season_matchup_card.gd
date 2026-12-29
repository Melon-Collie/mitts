class_name SeasonMatchupCard
extends VBoxContainer

# The player's next game, as big as the season's home gets: the visitors on the
# left, the home club on the right, each on its own colors. Once the season is
# over, how it ended.

const _HEIGHT_PX: float = 250.0
const _CREST_PX: float = 330.0
const _STRIPE_PX: float = 6.0
const _INSET_PX: float = 34.0


func _init(season: SeasonState) -> void:
	add_theme_constant_override(&"separation", 10)
	var next: SeasonGame = SeasonSchedule.next_game(season)
	var title: Label = LobbyRosterRow.label(34, MenuStyle.BROADCAST_CREAM,
			MenuStyle.display_font_spaced())
	title.uppercase = true
	title.text = SeasonCopy.status_line(season) if next == null \
			else SeasonCopy.next_game_title(season, next)
	add_child(title)
	var plates := HBoxContainer.new()
	plates.add_theme_constant_override(&"separation", 4)
	add_child(plates)
	if next == null:
		var champion: int = TournamentRules.champion(season.cup)
		plates.add_child(_plate(champion, TournamentCopy.t(&"SEASON_CHAMPIONS"),
				SeasonCopy.record_of(season, champion)))
		return
	plates.add_child(_plate(next.away, TournamentCopy.t(&"SEASON_AWAY"),
			SeasonCopy.record_of(season, next.away)))
	plates.add_child(_plate(next.home, TournamentCopy.t(&"SEASON_HOME"),
			SeasonCopy.record_of(season, next.home)))


func _plate(club: int, caption: String, record: String) -> ClubBanner:
	var plate := ClubBanner.new(_CREST_PX, _STRIPE_PX, 1.0)
	plate.set_club(club)
	plate.custom_minimum_size.y = _HEIGHT_PX
	plate.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var lettering: VBoxContainer = LobbyRosterRow.column()
	lettering.alignment = BoxContainer.ALIGNMENT_CENTER
	lettering.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	lettering.offset_left = _INSET_PX
	plate.add_child(lettering)
	var over: Label = LobbyRosterRow.label(18, plate.ink(), MenuStyle.name_font_spaced())
	over.text = caption
	over.uppercase = true
	lettering.add_child(over)
	var named: Label = LobbyRosterRow.label(50, plate.ink(), MenuStyle.display_font_spaced())
	named.text = TournamentCopy.club_name(club)
	named.uppercase = true
	lettering.add_child(named)
	var under: Label = LobbyRosterRow.label(24, plate.ink(), MenuStyle.NAME_FONT)
	under.text = record
	lettering.add_child(under)
	return plate
