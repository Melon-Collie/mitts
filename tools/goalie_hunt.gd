extends SceneTree

# All-bot matches, headless, printing every shot the goalie faced and how he met
# it. Bootstrap for tools/goalie_hunt_runner.gd (a -s script compiles
# before the autoloads register, so the typed runner is loaded once the tree is
# up).
#
#   --team-size=<3|5>     (default 3)
#   --seconds=<n>         live-play seconds to watch (default 240)
#   --difficulty=<0..2>   the bots (default 2)
#   --goalie=<0..2>       the goalies (default 1, the lobby's own)
const RUNNER: String = "res://tools/goalie_hunt_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var team_size: int = 3
	var seconds: float = 240.0
	var difficulty: int = 2
	var goalie: int = 1
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--team-size="):
			team_size = int(a.trim_prefix("--team-size="))
		elif a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
		elif a.begins_with("--difficulty="):
			difficulty = int(a.trim_prefix("--difficulty="))
		elif a.begins_with("--goalie="):
			goalie = int(a.trim_prefix("--goalie="))
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", team_size, seconds, difficulty, goalie)
