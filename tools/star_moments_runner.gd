extends Node

# The match's star graphics with a made-up roster and no match behind them: the
# opening lineups at 3v3 and 5v5, and the three stars, with a goalie among them,
# and `poses`: every pose, a right shot above a left one.
# The same screens in a real match are render-ui.sh's, at minutes a shot.

const OUT_DEFAULT: String = "user://stars"
const HOME: int = 1
const AWAY: int = 5
const BACKDROP := Color(0.55, 0.60, 0.68)
# Past every entrance: the last star is up inside this.
const SETTLE_S: float = 3.2

const SHOTS: Array[String] = ["lineup3", "lineup5", "stars", "stars_one", "defeat", "cup",
		"spectator", "poses"]
const STAR_POSES: Array[int] = [FigurePoses.Pose.SALUTE, FigurePoses.Pose.ARMS_WIDE,
		FigurePoses.Pose.SALUTE]
const NAMES: Array[String] = ["Player", "Ferro", "Vasko", "Dahl", "Kovac",
		"Lindqvistsson", "Cobb", "Tesar", "Foley", "Lind"]


func begin(args: PackedStringArray) -> void:
	var out: String = OUT_DEFAULT
	var wanted: PackedStringArray = PackedStringArray(SHOTS)
	for arg: String in args:
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		elif arg.begins_with("--only="):
			wanted = arg.trim_prefix("--only=").split(",", false)
	DirAccess.make_dir_recursive_absolute(out)
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	for shot: String in wanted:
		var screen: CanvasLayer = null
		match shot:
			"lineup3":
				screen = _lineup(3)
			"lineup5":
				screen = _lineup(5)
			"stars":
				screen = _stars(3)
			"poses":
				screen = _poses()
			"stars_one":
				screen = _stars(1)
			"defeat":
				screen = _stars(3, GameOverSummary.Personal.DEFEAT)
			"cup":
				screen = _stars(3)
				(screen as GameOverPopup).set_tournament(true,
						TournamentCopy.t(&"TOURNAMENT_CHAMPIONS"), HOME)
			"spectator":
				screen = _stars(3, GameOverSummary.Personal.NONE)
				(screen as GameOverPopup).set_spectator(true)
			_:
				push_warning("unknown shot: %s (have %s)" % [shot, ", ".join(SHOTS)])
				continue
		# On game time, which the entrances run on and a software renderer crawls.
		var played_s: float = 0.0
		while played_s < SETTLE_S:
			await get_tree().process_frame
			played_s += get_process_delta_time()
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, shot])
		print("[stars] %s" % shot)
		screen.queue_free()
		await get_tree().process_frame
	get_tree().quit()


func _record(index: int, team: Team, slot: int) -> PlayerRecord:
	var record := PlayerRecord.new(index + 1, slot, false, team)
	var look: PlayerLook = PlayerLook.for_bot({}, index, slot)
	record.player_name = NAMES[index % NAMES.size()]
	record.jersey_number = 7 + index * 9
	record.is_left_handed = slot % 2 == 1
	record.attributes = PlayerAttributes.new(69 + (index * 3) % 9, 180 + (index * 13) % 45, 1, 1, 1, 1)
	record.skin_tone = index % SkinToneRegistry.TONES.size()
	record.tape_code = look.tape_code
	record.pose_code = FigurePoses.pack(FigurePoses.LINEUP[index % FigurePoses.LINEUP.size()],
			FigurePoses.DEFAULT_STAR)
	record.gear_style_code = BotIdentityRegistry.fallback_gear_style_code(record.player_name)
	return record


func _team(team_id: int) -> Team:
	var team := Team.new()
	team.team_id = team_id
	return team


func _lineup(size: int) -> CanvasLayer:
	var overlay := MatchupIntroOverlay.new()
	add_child(overlay)
	var sides: Array[Array] = [[], []]
	for i: int in size * 2:
		sides[i / size].append(_record(i, _team(i / size), i % size))
	var home: Array[PlayerRecord] = []
	home.assign(sides[0])
	var away: Array[PlayerRecord] = []
	away.assign(sides[1])
	overlay.present(home, away, HOME, AWAY)
	return overlay


func _poses() -> CanvasLayer:
	var layer := CanvasLayer.new()
	add_child(layer)
	for row: int in 2:
		var stage := FigureStage.new(Vector2(1920.0, 530.0), 170.0, 10.0)
		stage.position.y = 545.0 * row
		layer.add_child(stage)
		for pose: int in FigurePoses.count():
			var look: PlayerLook = _record(pose, _team(row), pose).look()
			look.is_left_handed = row == 1
			stage.add_figure(look, false, TeamColorRegistry.get_colors(HOME if row == 0 else AWAY, row),
					pose, 240.0 * (pose + 0.5), 1.0 if row == 0 else -1.0)
	return layer


func _stars(count: int,
		personal: GameOverSummary.Personal = GameOverSummary.Personal.VICTORY) -> CanvasLayer:
	var popup := GameOverPopup.new()
	add_child(popup)
	var summary := GameOverSummary.new()
	summary.home_score = 3
	summary.away_score = 2
	summary.home_club = HOME
	summary.away_club = AWAY
	summary.result_text = "%s WINS" % TeamColorRegistry.get_preset_name(HOME).to_upper()
	summary.personal = personal
	for i: int in count:
		var side: int = 1 if i == 1 else 0
		var record: PlayerRecord = _record(i, _team(side), i)
		record.pose_code = FigurePoses.pack(FigurePoses.DEFAULT_LINEUP, STAR_POSES[i])
		summary.star_names.append(record.player_name)
		summary.star_lines.append("2G · 1A" if i != 2 else "28 SAVES")
		summary.star_titles.append("Sniper" if i == 0 else "")
		summary.star_clubs.append(HOME if side == 0 else AWAY)
		summary.star_looks.append(record.look())
		summary.star_sides.append(side)
		summary.star_goalies.append(i == 2)
	popup.present(summary)
	return popup
