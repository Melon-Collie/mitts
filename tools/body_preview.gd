extends SceneTree

# Renders the skater's body (SkaterConnectedMesh) pose by pose from four sides,
# one sheet per pose, to .preview/body/.
#
#   .claude/hooks/render-body.sh                 # every pose in the set
#   .claude/hooks/render-body.sh --only=stride,rest   # poses whose name contains one
#   .claude/hooks/render-body.sh --pants         # the pants alone
#   .claude/hooks/render-body.sh --audit         # + count faces folded inside out
#   BODY_AUDIT_ZONE=33 ... --audit               # + list one zone's folded faces
#   .claude/hooks/render-body.sh --head          # framed on the helmet
#   .claude/hooks/render-body.sh --waist         # framed on the belt: the tuck
#   .claude/hooks/render-body.sh --tuck          # the belt from round a half tuck's corner
#   .claude/hooks/render-body.sh --shoulders     # the yoke square on: front, side, back
#   .claude/hooks/render-body.sh --skate         # framed on the near skate
#   .claude/hooks/render-body.sh --hands         # framed on the top hand: a glove or a bare fist
#   .claude/hooks/render-body.sh --tile=900      # each view that many px square
#   BODY_PREVIEW_KIT=1,1 ...                     # in slot 1's away kit
#   BODY_PREVIEW_TONGUE=1 ...                    # the skate tongues worn that way
#
# Bootstrapped like pose_capture.gd, for the same reason: the runner names
# classes that need the autoloads up before they compile.
const RUNNER: String = "res://tools/body_preview_runner.gd"
const TILE: int = 448

var _started: bool = false


func _init() -> void:
	var tile: int = TILE
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--tile="):
			tile = maxi(a.trim_prefix("--tile=").to_int(), 64)
	DisplayServer.window_set_size(Vector2i(tile, tile))
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _started:
		return
	_started = true
	var runner: Node = (load(RUNNER) as GDScript).new() as Node
	root.add_child(runner)
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var only: String = ""
	for a: String in args:
		if a.begins_with("--only="):
			only = a.trim_prefix("--only=")
	runner.call("begin_preview", only, args.has("--pants"),
			args.has("--audit"), args.has("--head"), args.has("--waist"),
			args.has("--skate"), args.has("--shoulders"), args.has("--hands"),
			args.has("--tuck"))
