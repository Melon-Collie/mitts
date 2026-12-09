extends "res://tests/harness/body_jerk_harness.gd"

# What the jersey's tail does wrong, and when: every scenario the jerk harness
# skates, per tuck, with the tail skinned on the CPU each frame. Per scenario,
# the worst frame and how many frames showed it:
#   turned  faces whose outside is nearer the thighs and the trunk's line than
#           their inside. A rough read: the crease over the belt in a deep
#           fold and a tucked tail inside the pants both count.
#   flips   faces more than square off the facing their bones carry, which is
#           the normal they are lit by: lit from behind
#   light   the widest such angle, and the frames past LIGHT_SPIKE_DEG
#   clip    how far a loose point of the drape is inside the thighs or pants
#   jerk    the drape's largest second difference, frame to frame, in the
#           hips' frame, and the frames past JERK_SPIKE_MM
#   lift    the steepest the hem's lower half points above level, the frames
#           it is above level at all, and the same angle for its upper half
#
# Asserts nothing. Environment:
#   HEM_CLOTH_ONLY       scenarios whose name contains it
#   HEM_CLOTH_TUCKS      GearModelRegistry.TUCK_* values, comma-separated
#   HEM_CLOTH_REFERENCE  the GDScript solver where the port is built
#   HEM_CLOTH_NOTES      the first frames past a threshold, with their state
#   HEM_CLOTH_TRACE      a tick: every face turned or flipped there, and the
#                        whole drape and the thighs in the pelvis' frame
#   HEM_CLOTH_WATCH      columns, comma-separated: each one's anchor, bend and
#                        hem (height, depth in the pelvis' frame) every 6 ticks
#   HEM_CLOTH_FPS        frames a second against the harness's 120 Hz tick.
#                        The harness does not interpolate the bones between
#                        ticks, so jerk under it is mostly the two rates' beat.
#   bash .claude/hooks/run-gut.sh -gdir=res://tests/instruments/actors -gselect=test_hem_cloth

const LIGHT_SPIKE_DEG: float = 60.0
const JERK_SPIKE_MM: float = 4.0

var _tris := PackedInt32Array()
var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _bones := PackedInt32Array()
var _weights := PackedFloat32Array()
var _skin: Skin = null
var _xforms: Array[Transform3D] = []
var _fps: float = 0.0
var _trace: bool = false
var _turned: int = 0
var _probe := SkaterHemColliders.new()
var _trunk_a := Vector3.ZERO
var _trunk_b := Vector3.ZERO
var _flipped := PackedInt32Array()


func test_hem_cloth() -> void:
	var only: String = OS.get_environment("HEM_CLOTH_ONLY")
	var tucks: Array[int] = [GearModelRegistry.TUCK_NONE, GearModelRegistry.TUCK_RIGHT,
			GearModelRegistry.TUCK_LEFT, GearModelRegistry.TUCK_FULL]
	if OS.get_environment("HEM_CLOTH_TUCKS") != "":
		tucks.clear()
		for t: String in OS.get_environment("HEM_CLOTH_TUCKS").split(","):
			tucks.append(int(t))
	_fps = float(OS.get_environment("HEM_CLOTH_FPS"))
	_trace = OS.get_environment("HEM_CLOTH_TRACE") != ""
	for tuck: int in tucks:
		gut.p("══ tuck %d" % tuck)
		for s: Dictionary in scenarios():
			if only == "" or String(s["name"]).contains(only):
				_measure_hem(s, tuck)
	assert_true(true)


func _select_tail(tuck: int) -> void:
	var mesh: ArrayMesh = SkaterConnectedMesh.shared_mesh(tuck)
	var a: Array = mesh.surface_get_arrays(0)
	_verts = a[Mesh.ARRAY_VERTEX]
	_normals = a[Mesh.ARRAY_NORMAL]
	_bones = a[Mesh.ARRAY_BONES]
	_weights = a[Mesh.ARRAY_WEIGHTS]
	_skin = SkaterConnectedMesh.shared_skin()
	var first: int = SkaterBodySkeleton.column_bone(0, 0)
	var last: int = first + 2 * SkaterConnectedMesh.TAIL_COLUMNS
	_tris.clear()
	for t: int in range(0, _verts.size(), 3):
		var on_tail: bool = false
		for v: int in range(t, t + 3):
			for i: int in 4:
				var bone: int = _skin.get_bind_bone(_bones[v * 4 + i])
				if _weights[v * 4 + i] > 0.0 and bone >= first and bone < last:
					on_tail = true
		# The cap under the hem faces down, which no measure here reads.
		var bind: Vector3 = (_verts[t + 2] - _verts[t]).cross(_verts[t + 1] - _verts[t]).normalized()
		if on_tail and absf(bind.y) < 0.9:
			_tris.append(t)


func _skinned(v: int) -> Vector3:
	var out := Vector3.ZERO
	for i: int in 4:
		var w: float = _weights[v * 4 + i]
		if w > 0.0:
			out += _xforms[_bones[v * 4 + i]] * _verts[v] * w
	return out


func _lit(v: int) -> Vector3:
	var out := Vector3.ZERO
	for i: int in 4:
		var w: float = _weights[v * 4 + i]
		if w > 0.0:
			out += _xforms[_bones[v * 4 + i]].basis * _normals[v] * w
	return out


# [faces flipped, widest lit-vs-drawn angle in degrees, where].
func _faces(body: Skeleton3D) -> Array:
	_xforms.clear()
	for i: int in _skin.get_bind_count():
		_xforms.append(body.get_bone_global_pose(_skin.get_bind_bone(i)) * _skin.get_bind_pose(i))
	_flipped.clear()
	_turned = 0
	_probe.update(body)
	_trunk_a = _probe.pelvis.origin
	_trunk_b = body.get_bone_global_pose(SkaterMeshBuilder.UpperBone.TORSO).origin
	var flips: int = 0
	var widest: float = 0.0
	var at := Vector3.ZERO
	for t: int in _tris:
		var p0: Vector3 = _skinned(t)
		var p1: Vector3 = _skinned(t + 1)
		var p2: Vector3 = _skinned(t + 2)
		var n: Vector3 = (p2 - p0).cross(p1 - p0)
		if n.length_squared() < 1e-14:
			continue
		var lit: Vector3 = (_lit(t) + _lit(t + 1) + _lit(t + 2)).normalized()
		var angle: float = rad_to_deg(n.normalized().angle_to(lit))
		var c: Vector3 = (p0 + p1 + p2) / 3.0
		var out: Vector3 = n.normalized() * 0.02
		if _body_distance(c + out) < _body_distance(c - out):
			_turned += 1
			if _trace:
				_flipped.append(-t)
		if angle > 90.0:
			flips += 1
			if _trace:
				_flipped.append(t)
		if angle > widest:
			widest = angle
			at = (p0 + p1 + p2) / 3.0
	return [flips, widest, at]


func _measure_hem(s: Dictionary, tuck: int) -> void:
	var steer: Callable = s["steer"]
	var puck_ahead: float = s["puck_ahead"]
	_rig(s["start_z"])
	var gear := GearStyleConfig.new()
	gear.jersey_tuck = tuck
	_skater.set_gear_style(gear)
	_select_tail(tuck)
	var partner: Dictionary = s.get("partner", {})
	if not partner.is_empty():
		_rig_partner(partner["dir"], partner["face"])
	var body: Skeleton3D = _skater.mesh_root.get_node("BodyRig") as Skeleton3D
	var flaps: SkaterHemFlaps = _skater._arms._hem
	if OS.get_environment("HEM_CLOTH_REFERENCE") != "":
		flaps.native_enabled = false
		flaps.restart()
	var probe := SkaterHemColliders.new()
	var input := InputState.new()
	var hist: Array[PackedVector3Array] = []
	var worst_lift: float = -90.0
	var worst_upper: float = -90.0
	var lift_frames: int = 0
	var lift_at: String = ""
	var worst_flips: int = 0
	var worst_turned: int = 0
	var turned_frames: int = 0
	var flip_frames: int = 0
	var worst_light: float = 0.0
	var light_frames: int = 0
	var worst_clip: float = 0.0
	var clip_at: String = ""
	var worst_jerk: float = 0.0
	var jerk_frames: int = 0
	var notes: Array[String] = []
	var frame_dt: float = DT if _fps <= 0.0 else 1.0 / _fps
	var owed: float = 0.0
	var i: int = -SETTLE_TICKS
	while i < int(s["ticks"]):
		owed += frame_dt
		while owed >= DT - 1e-9 and i < int(s["ticks"]):
			owed -= DT
			input.delta = DT
			input.host_timestamp += DT
			input.brake = false
			input.stance_held = false
			input.block_held = false
			input.shoot_held = false
			input.shoot_pressed = false
			input.slap_held = false
			input.slap_pressed = false
			input.quick_pass_pressed = false
			input.hit_held = false
			if puck_ahead >= 0.0 and _puck.get_carrier() == null:
				_puck.global_position = _skater.global_position + _up(puck_ahead)
				_puck.global_position.y = 0.0
				_puck.linear_velocity = _skater.velocity
			var aim: Vector3 = steer.call(input, i)
			input.mouse_world_pos = _skater.global_position + aim
			input.mouse_world_pos.y = 0.0
			_controller._process_input(input, DT)
			if _partner != null:
				_partner_input.delta = DT
				_partner_input.host_timestamp = input.host_timestamp
				var partner_aim: Vector3 = (partner["steer"] as Callable).call(_partner_input, i)
				_partner_input.mouse_world_pos = _partner.skater.global_position + partner_aim
				_partner_input.mouse_world_pos.y = 0.0
				_partner._process_input(_partner_input, DT)
			_skater._physics_process(DT)
			if _partner != null:
				_partner.skater._physics_process(DT)
			i += 1
		_skater._process(frame_dt)
		if i < 2:
			continue
		var faces: Array = _faces(body)
		var note: String = ""
		worst_turned = maxi(worst_turned, _turned)
		if _turned > 0:
			turned_frames += 1
		if int(faces[0]) > 0:
			flip_frames += 1
			note += "flips %d " % int(faces[0])
		worst_flips = maxi(worst_flips, int(faces[0]))
		if float(faces[1]) > LIGHT_SPIKE_DEG:
			light_frames += 1
			note += "light %.0f° at %.2v " % [float(faces[1]), faces[2]]
		worst_light = maxf(worst_light, float(faces[1]))
		probe.update(body)
		var points: PackedVector3Array = flaps.hem_points()
		var up: Vector3 = (_skater.global_transform * _skater.mesh_root.transform
				* body.transform).basis.orthonormalized().inverse() * Vector3.UP
		var frame_lift: float = -90.0
		for k: int in flaps.columns:
			if flaps.tuck_share[k] > 0.0:
				continue
			var at: int = k * SkaterHemFlaps.POINTS_PER_COLUMN
			var anchor: Vector3 = points[at + 2] * 2.0 - points[at]
			var upper: float = rad_to_deg(asin((points[at] - anchor).normalized().dot(up)))
			var lower: float = rad_to_deg(asin((points[at + 1] - points[at]).normalized().dot(up)))
			frame_lift = maxf(frame_lift, lower)
			if lower > worst_lift:
				worst_lift = lower
				lift_at = "col %d t%d (upper %.0f°)" % [k, i, upper]
			worst_upper = maxf(worst_upper, upper)
		if frame_lift > 0.0:
			lift_frames += 1
		for k: int in points.size():
			if _loose(flaps, k) and probe.depth(points[k]) > worst_clip:
				worst_clip = probe.depth(points[k])
				clip_at = "col %d pt %d t%d" % [k / 6, k % 6, i]
		var hips: Transform3D = body.get_bone_global_pose(SkaterBodySkeleton.TAIL_BONE).affine_inverse()
		var local := PackedVector3Array()
		for k: int in points.size():
			local.append(hips * points[k])
		hist.append(local)
		if hist.size() > 3:
			hist.pop_front()
		if hist.size() == 3:
			var jerk: float = 0.0
			var col: int = 0
			var at: int = 0
			for k: int in local.size():
				var j: float = (hist[2][k] - 2.0 * hist[1][k] + hist[0][k]).length() * 1000.0
				if j > jerk:
					jerk = j
					at = k
					col = floori(float(k) / SkaterHemFlaps.POINTS_PER_COLUMN)
			if jerk > JERK_SPIKE_MM:
				jerk_frames += 1
				var q: Vector3 = probe.pelvis.affine_inverse() * points[at]
				note += "jerk %.1f mm col %d pt %d %.3v > %.3v > %.3v pelvis-y %.3f " % [jerk, col,
						at % 6, hist[0][at], hist[1][at], hist[2][at], q.y]
			worst_jerk = maxf(worst_jerk, jerk)
		if _trace and i == int(OS.get_environment("HEM_CLOTH_TRACE")):
			_dump(flaps, probe.pelvis.affine_inverse(), i)
		if OS.get_environment("HEM_CLOTH_WATCH") != "" and i % 6 == 0:
			var inv: Transform3D = probe.pelvis.affine_inverse()
			var line: String = "      t%3d" % i
			for c: String in OS.get_environment("HEM_CLOTH_WATCH").split(","):
				var k: int = int(c)
				line += " | %d a %.2v b %.2v h %.2v" % [k, _yz(inv * flaps._anchor[k]),
						_yz(inv * points[k * 6]), _yz(inv * points[k * 6 + 1])]
			gut.p(line)
		if note != "" and notes.size() < 40:
			notes.append("    %s| %s" % [note, _context(i)])
	gut.p("  %-44s turned %2d (%3d fr)  flips %2d (%3d fr)  light %3.0f° (%3d fr)  clip %4.1f mm  jerk %5.1f mm (%3d fr) %s" % [
			String(s["name"]).left(44), worst_turned, turned_frames, worst_flips, flip_frames, worst_light, light_frames,
			worst_clip * 1000.0, worst_jerk, jerk_frames, clip_at])
	gut.p("  %-44s lift %4.0f° (%3d fr above level) upper %4.0f°  %s" % ["", worst_lift, lift_frames,
			worst_upper, lift_at])
	if OS.get_environment("HEM_CLOTH_NOTES") != "":
		for line: String in notes:
			gut.p(line)


# Distance from the figure's core: the thighs' capsules and a line up the trunk.
func _body_distance(p: Vector3) -> float:
	var d: float = _to_segment(p, _trunk_a, _trunk_b) - 0.12
	for i: int in 2:
		d = minf(d, _to_segment(p, _probe.thigh_top[i], _probe.thigh_bottom[i])
				- _probe.thigh_radius[i])
	return d


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var t: float = clampf((p - a).dot(ab) / maxf(ab.length_squared(), 1e-8), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _dump(flaps: SkaterHemFlaps, hips: Transform3D, i: int) -> void:
	var first: int = SkaterBodySkeleton.column_bone(0, 0)
	var cols: Dictionary = {}
	for signed: int in _flipped:
		var t: int = absi(signed)
		var key: String = "turned " if signed < 0 else "lit "
		for v: int in range(t, t + 3):
			var best: int = 0
			for b: int in 4:
				if _weights[v * 4 + b] > _weights[v * 4 + best]:
					best = b
			var bone: int = _skin.get_bind_bone(_bones[v * 4 + best]) - first
			key += "%d.%d " % [bone >> 1, bone & 1] if bone >= 0 else "belt "
			if bone >= 0:
				cols[bone >> 1] = true
		gut.p("      t%d tri %s" % [i, key])
	var points: PackedVector3Array = flaps.hem_points()
	for side: int in 2:
		gut.p("        thigh %.3v > %.3v r %.3f" % [hips * _probe.thigh_top[side],
				hips * _probe.thigh_bottom[side], _probe.thigh_radius[side]])
	for k: int in flaps.columns:
		gut.p("        col %2d anchor %.3v bend %.3v hem %.3v" % [k, hips * flaps._anchor[k],
				hips * points[k * 6], hips * points[k * 6 + 1]])


static func _yz(p: Vector3) -> Vector2:
	return Vector2(p.y, p.z)


func _loose(flaps: SkaterHemFlaps, i: int) -> bool:
	var k: int = floori(float(i) / SkaterHemFlaps.POINTS_PER_COLUMN)
	if flaps.tuck_share[k] > 0.0:
		return false
	return i % SkaterHemFlaps.POINTS_PER_COLUMN < 4 \
			or flaps.tuck_share[(k + 1) % flaps.columns] == 0.0
