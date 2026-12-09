extends SceneTree

# Staged faceoffs in an all-bot match (tools/faceoff_stage_runner.gd): an end-zone
# draw whistled again and again, and what each bot does in the seconds after the
# drop. A -s script compiles before the autoloads register, so the typed runner is
# loaded once the tree is up.
#
#   --team-size=<3|5>   (default 5)
#   --trials=<n>        draws per dot (default 2)
#   --win=<draw>        who takes it (default defend-center):
#                       attack-center | defend-center: that side's center takes
#                         it clean off the drop, every bot live;
#                       attack | defend: drawn back to that side's defenseman
#                         nearest his goal line, its bots standing as placed;
#                       attack-wall | defend-wall: to its man on the boards;
#                       natural: both centers' bots take the draw
#   --trace             print every sample, not just the per-trial summary
const RUNNER: String = "res://tools/faceoff_stage_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var team_size: int = 5
	var trials: int = 2
	var trace: bool = false
	var win: String = "defend-center"
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--team-size="):
			team_size = int(a.trim_prefix("--team-size="))
		elif a.begins_with("--trials="):
			trials = int(a.trim_prefix("--trials="))
		elif a == "--trace":
			trace = true
		elif a.begins_with("--win="):
			win = a.trim_prefix("--win=")
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin_staged", team_size, trials, trace, win)
