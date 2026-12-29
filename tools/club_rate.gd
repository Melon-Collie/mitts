extends SceneTree

# One all-bot match between two clubs, headless, printing what each side made.
# Bootstrap for tools/club_rate_runner.gd (a -s script compiles before the
# autoloads register, so the typed runner is loaded once the tree is up).
# .claude/hooks/rate-clubs.sh plays every club against every other with it.
#
#   --home=<slot> --away=<slot>   the clubs, as TeamColorRegistry slots
#   --team-size=<3|5>             (default 5)
#   --seconds=<n>                 live-play seconds (default 360)
#   --difficulty=<0..2>           the bots' and the goalies' (default 1)
#   --rules=<0..2>                GameRules.RuleSet (default 1)
const RUNNER: String = "res://tools/club_rate_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var opts: Dictionary = {"home": 0, "away": 1, "team-size": 5, "seconds": 360,
			"difficulty": 1, "rules": 1}
	for a: String in OS.get_cmdline_user_args():
		var key: String = a.trim_prefix("--").get_slice("=", 0)
		if opts.has(key):
			opts[key] = int(a.get_slice("=", 1))
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", opts)
