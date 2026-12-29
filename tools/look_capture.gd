extends SceneTree

# Bootstrap for look_capture_runner.gd, which .claude/hooks/render-look.sh runs.
# The work sits in a second script for the reason pose_capture.gd gives: a `-s`
# script is compiled before the autoloads the actors name exist.
const RUNNER: String = "res://tools/look_capture_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var script: GDScript = load(RUNNER) as GDScript
	if script == null or not script.can_instantiate():
		quit(1)
		return
	var runner: Node = script.new() as Node
	root.add_child(runner)
	runner.call("begin", OS.get_cmdline_user_args())
