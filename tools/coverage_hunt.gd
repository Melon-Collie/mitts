extends SceneTree

# An all-bot match, headless, counting what the defence leaves open. Bootstrap for
# tools/coverage_hunt_runner.gd (a -s script compiles before the autoloads
# register, so the typed runner is loaded once the tree is up).
#
#   --team-size=<3|5>     (default 5)
#   --seconds=<n>         live-play seconds to watch (default 180)
#   --difficulty=<0..2>   (default 2)
#   --trace               a line for every man left open, not only the summary
const RUNNER: String = "res://tools/coverage_hunt_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var team_size: int = 5
	var seconds: float = 180.0
	var difficulty: int = 2
	var trace: bool = false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--team-size="):
			team_size = int(a.trim_prefix("--team-size="))
		elif a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
		elif a.begins_with("--difficulty="):
			difficulty = int(a.trim_prefix("--difficulty="))
		elif a == "--trace":
			trace = true
	var script := load(RUNNER) as GDScript
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var runner: Node = script.new() as Node
	root.add_child(runner)
	runner.call("begin", team_size, seconds, difficulty, trace)
