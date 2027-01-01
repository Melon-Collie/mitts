extends SceneTree

# One side of a host and client pair playing a real match over a loopback
# transport, each a headless process of its own (NetworkManager is one
# singleton a process: one process is one side). Wraps
# tools/net_pair_runner.gd; run both sides through .claude/hooks/stage-net.sh.
#
#   --role=host|client|friend  friend only in the scenarios of three players
#   --port=<n>       the loopback port (default 24565)
#   --scenario=<s>   skate, a staged stick touch (net_pair_runner.gd lists them),
#                    party, party-cup or party-season (party_pair_runner.gd),
#                    party-handover, party-visit or party-invite
#                      (party_moves_runner.gd),
#                    drop-in | drop-back (drop_in_runner.gd), or
#                    server, server-ask (server_trip_runner.gd; the server, or the
#                      stand-in it is asked of, is the next port), or
#                    server-open, server-remove, server-visit, server-invite
#                    (open_server_runner.gd)
#   --latency=<n>    NetworkSimManager preset, 0 (off) to 6, set on both sides
#   --trials=<n>     staged pucks a run (default 6)
#   --seconds=<n>    live play for the skate scenario (default 4)
#   --out=<dir>      where the side's trace goes (<role>.jsonl)
#
# A bootstrap only, for the reason pose_capture.gd gives: a `-s` script compiles
# before the autoloads register, so the typed runner is loaded once the tree is up.
const RUNNER: String = "res://tools/net_pair_runner.gd"
const PARTY_RUNNER: String = "res://tools/party_pair_runner.gd"
const DROP_IN_RUNNER: String = "res://tools/drop_in_runner.gd"
const OPEN_SERVER_RUNNER: String = "res://tools/open_server_runner.gd"
const PARTY_MOVES_RUNNER: String = "res://tools/party_moves_runner.gd"
const SERVER_RUNNER: String = "res://tools/server_trip_runner.gd"

var _started: bool = false


func _init() -> void:
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var role: String = "host"
	var port: int = 24565
	var opts: Dictionary = {"scenario": "skate", "latency": 0, "trials": 6,
			"seconds": 4.0, "out": ""}
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--role="):
			role = a.trim_prefix("--role=")
		elif a.begins_with("--port="):
			port = int(a.trim_prefix("--port="))
		elif a.begins_with("--seconds="):
			opts.seconds = float(a.trim_prefix("--seconds="))
		elif a.begins_with("--scenario="):
			opts.scenario = a.trim_prefix("--scenario=")
		elif a.begins_with("--latency="):
			opts.latency = int(a.trim_prefix("--latency="))
		elif a.begins_with("--trials="):
			opts.trials = int(a.trim_prefix("--trials="))
		elif a.begins_with("--out="):
			opts.out = a.trim_prefix("--out=")
	var path: String = PARTY_RUNNER if (opts.scenario as String).begins_with("party") else RUNNER
	if opts.scenario in ["server-open", "server-remove", "server-visit", "server-invite"]:
		path = OPEN_SERVER_RUNNER
	elif opts.scenario in ["party-handover", "party-visit", "party-invite"]:
		path = PARTY_MOVES_RUNNER
	elif (opts.scenario as String).begins_with("server"):
		path = SERVER_RUNNER
	elif opts.scenario in ["drop-in", "drop-back"]:
		path = DROP_IN_RUNNER
	var runner: Node = (load(path) as GDScript).new() as Node
	root.add_child(runner)
	runner.call("begin", role, port, opts)
