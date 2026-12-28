extends SceneTree

# An all-bot 5v5 under NHL rules with one team held a man short, headless: what
# a power play (and the kill against it) is worth in goals, shots and zone
# time. Bootstrap for tools/special_teams_runner.gd (a -s script compiles before
# the autoloads register, so the typed runner is loaded once the tree is up).
#
#   --mode=<pp|even>      team 1 always a man short, or nobody (default pp)
#   --seconds=<n>         live-play seconds to watch (default 600)
#   --difficulty=<0|1|2>  BotSkillProfile.Difficulty (default 2, Hard)
#   --clubs=<a>,<b>       the clubs teams 0 and 1 play as, by their number in
#                         data/team_colors.json (default: the lobby's own)
#   --no-shape            a man up plays the ordinary offense, not the 1-3-1
#   --premium=<x>         AIPossessionFloor.man_up_zone_loss for the run
const RUNNER: String = "res://tools/special_teams_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var mode: String = "pp"
	var seconds: float = 600.0
	var difficulty: int = 2
	var shape: bool = true
	var clubs := Vector2i(-1, -1)
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			mode = a.trim_prefix("--mode=")
		elif a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
		elif a.begins_with("--difficulty="):
			difficulty = int(a.trim_prefix("--difficulty="))
		elif a.begins_with("--premium="):
			AIPossessionFloor.man_up_zone_loss = float(a.trim_prefix("--premium="))
		elif a.begins_with("--clubs="):
			var pair: String = a.trim_prefix("--clubs=")
			clubs = Vector2i(int(pair.get_slice(",", 0)), int(pair.get_slice(",", 1)))
		elif a == "--no-shape":
			shape = false
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", mode, seconds, difficulty, shape, clubs)
