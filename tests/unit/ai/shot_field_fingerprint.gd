extends RefCounted

# What the shot field was measured against: a hash of every source that decides
# whether the live goalie stops a shot, plus the code that measures him. The
# generator stamps it into AIShotFieldData; test_shot_field_is_current.gd fails
# when it no longer matches, which is the cue to regenerate
# (.claude/hooks/generate-shot-field.sh). No class_name (test infra).

const Stager := preload("res://tests/unit/ai/shot_odds_stager.gd")

const SOURCES: Array[String] = [
	"res://Scenes/Goalie.tscn",
	"res://Scripts/actors/goalie.gd",
	"res://Scripts/actors/keeper/keeper.gd",
	"res://Scripts/game/goalie_contact_detector.gd",
	"res://Scripts/domain/ai/goalie_skill_profile.gd",
	"res://Scripts/domain/rules/puck_authority_rules.gd",
	"res://Scripts/domain/rules/puck_geometry_collision.gd",
	"res://Scripts/domain/rules/shot_mechanics.gd",
	"res://Scripts/domain/rules/swept_disc_obb.gd",
	"res://tests/unit/ai/real_goalie_shot_harness.gd",
	"res://tests/unit/ai/open_set_edges.gd",
	"res://tests/unit/ai/shot_odds_stager.gd",
	"res://tests/instruments/ai/test_generate_shot_field.gd",
	"res://tests/instruments/keeper/keeper_state_cloner.gd",
]
# Every file in these directories whose name starts with its prefix: the goalie
# and the keeper who plays him.
const GOALIE_DIRS: Array[String] = [
	"res://Scripts/controllers",
	"res://Scripts/domain/rules",
	"res://Scripts/controllers",
	"res://Scripts/domain/keeper",
]
const GOALIE_PREFIXES: Array[String] = ["goalie_", "goalie_", "keeper_", "keeper_"]
# GameRules holds the goalie's league defaults among everything else; only its
# goalie lines, the net's frame and where it stands (the field's reads are in
# rink coordinates) and the puck's size count, so an unrelated rule change does
# not stale the field.
const GAME_RULES: String = "res://Scripts/domain/config/game_rules.gd"
# Feeds (metres across, m/s) whose one-timers' paces stand in for the slapshot's
# rules and the caps it is struck with, which hold much else.
const ONE_TIMER_FEEDS: Array[Vector2] = [Vector2(1.5, 12.0), Vector2(3.5, 16.0), Vector2(6.0, 20.0)]


static func compute() -> String:
	var paths: Array[String] = SOURCES.duplicate()
	for d: int in GOALIE_DIRS.size():
		for f: String in DirAccess.get_files_at(GOALIE_DIRS[d]):
			if f.begins_with(GOALIE_PREFIXES[d]) and f.ends_with(".gd"):
				paths.append(GOALIE_DIRS[d].path_join(f))
	paths.sort()
	var text: String = ""
	for p: String in paths:
		text += p + "\n" + FileAccess.get_file_as_string(p)
	for line: String in FileAccess.get_file_as_string(GAME_RULES).split("\n"):
		if line.contains("GOALIE") or line.contains("NET_") or line.begins_with("const GOAL_LINE_Z") \
				or line.contains("PUCK_COLLISION"):
			text += line + "\n"
	var caps := AISkaterCaps.new()
	for f: Vector2 in ONE_TIMER_FEEDS:
		text += "%.3f\n" % Stager.one_timer_speed(caps, Vector2(0.0, -1.0), Vector2(f.y, 0.0),
				f.x / f.y, INF)
	# A Windows checkout may carry CRLF; the hash must not depend on it.
	return text.replace("\r", "").md5_text()
