extends SceneTree

# A match against bots played one command at a time over a local socket: the
# sim stands still between commands. Bootstrap for tools/claude_play_runner.gd
# (a -s script compiles before the autoloads register, so the typed runner is
# loaded once the tree is up). Run it through tools/claude_play_mcp.py.
#
#   --port=<n>     the loopback port to listen on (default 24590)
#   --pace=<real|fast>  real (default) spends a tick's wall time on every
#                  tick; fast runs them as quickly as the CPU allows
const RUNNER: String = "res://tools/claude_play_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var port: int = 24590
	var real_time: bool = true
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--port="):
			port = int(a.trim_prefix("--port="))
		elif a == "--pace=fast":
			real_time = false
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", port, real_time)
