extends SceneTree

# One side of a host and client pair playing a real match over a loopback
# transport, each a headless process of its own (NetworkManager is one
# singleton a process: one process is one side). Wraps
# tools/net_pair_runner.gd; run both sides through .claude/hooks/stage-net.sh.
#
#   --role=host|client
#   --port=<n>       the loopback port (default 24565)
#   --seconds=<n>    live play to run before reporting (default 4)
#
# A bootstrap only, for the reason pose_capture.gd gives: a `-s` script compiles
# before the autoloads register, so the typed runner is loaded once the tree is up.
const RUNNER: String = "res://tools/net_pair_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var role: String = "host"
	var port: int = 24565
	var seconds: float = 4.0
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			role = a.trim_prefix("--role=")
		elif a.begins_with("--port="):
			port = int(a.trim_prefix("--port="))
		elif a.begins_with("--seconds="):
			seconds = float(a.trim_prefix("--seconds="))
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", role, port, seconds)
