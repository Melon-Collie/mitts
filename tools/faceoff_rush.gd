extends SceneTree

# The rushes given up off faceoffs in an all-bot match
# (tools/faceoff_rush_runner.gd): both centers' bots take a draw at every dot in
# turn, and each carried blue-line entry in the seconds after it is classed. A -s
# script compiles before the autoloads register, so the typed runner is loaded
# once the tree is up.
#
#   --team-size=<3|5>   (default 5)
#   --trials=<n>        draws per dot, nine dots (default 4)
#   --first-dot=<0..8>  the dot to start at, so runs side by side differ (default 0)
#   --boxed=<seats>     team 1's seats in the penalty box, e.g. 4 or 2,3 (5v5)
#   --trace             print each entry, and the seconds before a breakaway or odd-man rush
const RUNNER: String = "res://tools/faceoff_rush_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var team_size: int = 5
	var trials: int = 4
	var first_dot: int = 0
	var trace: bool = false
	var boxed: Array[int] = []
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--team-size="):
			team_size = int(a.trim_prefix("--team-size="))
		elif a.begins_with("--trials="):
			trials = int(a.trim_prefix("--trials="))
		elif a.begins_with("--first-dot="):
			first_dot = int(a.trim_prefix("--first-dot="))
		elif a.begins_with("--boxed="):
			for seat: String in a.trim_prefix("--boxed=").split(",", false):
				boxed.append(int(seat))
		elif a == "--trace":
			trace = true
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin_draws", team_size, trials, first_dot, boxed, trace)
