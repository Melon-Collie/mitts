extends SceneTree

# Staged hits on a puck carrier, and the race for the puck after each
# (tools/hit_stage_runner.gd). Run it through .claude/hooks/stage-hits.sh. A -s
# script compiles before the autoloads register, so the typed runner is loaded
# once the tree is up.
#
#   --only=<text>   run just the trials whose label contains it
#   --fight         the man who was hit goes back for the puck once he can
const RUNNER: String = "res://tools/hit_stage_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var only: String = ""
	var fight: bool = false
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
		elif a == "--fight":
			fight = true
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", only, fight)
