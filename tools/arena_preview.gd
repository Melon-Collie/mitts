extends SceneTree

# Offscreen renderer for the arena bowl — the one thing a headless test cannot
# check about procedural geometry is whether it LOOKS right. Builds an
# ArenaStands (plus a rink floor plane for the eye to sit on), points a camera at
# a named shot, and writes a PNG.
#
#   xvfb-run -a godot --path . --rendering-driver opengl3 \
#       --rendering-method gl_compatibility --resolution 1280x720 \
#       -s res://tools/arena_preview.gd
#
# A run prints one "Failed to load script ... Compilation failed" before it
# works: Godot compiles the `-s` script once before the autoloads that own the
# class names it depends on have registered, then again after. The second pass
# is the one that runs.
#
# The Compatibility renderer is what makes this work without a GPU: Vulkan on
# llvmpipe is far slower and forward+ needs it. Shot list and output directory
# come from the environment so the caller drives it without editing this file:
# ARENA_PREVIEW_OUT (default user://arena_preview), ARENA_PREVIEW_SHOTS (comma
# separated names from _SHOTS, default all), ARENA_PREVIEW_EXCITEMENT (how
# far up the whole crowd is, 0..1, default 0), ARENA_PREVIEW_REACTION
# ("APPLAUSE,OOH": a CrowdReactionRules.Reaction for the home team's fans and one
# for the visitors', at full), ARENA_PREVIEW_LOOK ("x,y,z": a point on
# the ice the crowd turns fully to watch, as through a fight),
# ARENA_PREVIEW_BANG ("x,y,z,amount,startle": a body driven into the boards
# there), ARENA_PREVIEW_RINK (anything: the real boards, glass and goals in
# place of the floor plane, which takes minutes to paint its ice) and, with the
# rink, ARENA_PREVIEW_PUCK_HIT ("x,y,z,impact,t": a puck driven into the glass
# there at `impact` m/s, its pane's ring held `t` of the way through) and
# ARENA_PREVIEW_CREW ("t": the ice crew `t` seconds into its lap of a scoreless
# break, the nets off as they are for it).
# ARENA_PREVIEW_WALL_AUDIT (anything) draws nothing to keep and measures
# instead: see _audit_wall.

# Each shot is a camera placement in world metres. `bench` and `box` are the
# reason this exists — they frame rinkside staff against the crowd behind them,
# which is where a mis-scaled figure is obvious and nowhere else is.
# Comfortably past the bowl's own radius, so no bound can leave the frustum.
const _NO_CULL_MARGIN: float = 200.0

const _SHOTS: Dictionary = {
	"coaches": {
		"from": Vector3(9.0, 2.0, 4.4),
		"look_at": Vector3(14.1, 2.0, 4.4),
		"fov": 50.0,
	},
	"timekeepers": {
		"from": Vector3(-9.0, 2.0, 0.0),
		"look_at": Vector3(-14.1, 2.0, 0.0),
		"fov": 50.0,
	},
	"attendant": {
		"from": Vector3(-9.5, 2.0, -4.2),
		"look_at": Vector3(-14.1, 2.0, -4.2),
		"fov": 50.0,
	},
	"bench": {
		"from": Vector3(8.0, 2.6, 9.5),
		"look_at": Vector3(14.1, 1.9, 4.4),
		"fov": 55.0,
	},
	"well": {
		"from": Vector3(7.0, 5.0, 4.4),
		"look_at": Vector3(14.5, 0.9, 4.4),
		"fov": 55.0,
	},
	"well_edge": {
		"from": Vector3(11.0, 2.6, 13.0),
		"look_at": Vector3(14.0, 1.0, 5.5),
		"fov": 55.0,
	},
	"well_end": {
		"from": Vector3(12.2, 1.6, 11.5),
		"look_at": Vector3(14.3, 0.95, 6.6),
		"fov": 50.0,
	},
	"sideline": {
		"from": Vector3(11.5, 2.0, -22.0),
		"look_at": Vector3(12.5, 2.2, 20.0),
		"fov": 45.0,
	},
	"corner": {
		"from": Vector3(0.0, 3.0, 0.0),
		"look_at": Vector3(12.0, 3.5, 26.0),
		"fov": 45.0,
	},
	# The crowd itself, close: a few rows from just over the boards, and the
	# same rows from the height and pitch of the match camera.
	"fans": {
		"from": Vector3(8.5, 2.6, -6.0),
		"look_at": Vector3(16.5, 3.4, -9.0),
		"fov": 40.0,
	},
	"fans_above": {
		"from": Vector3(4.0, 12.0, -8.0),
		"look_at": Vector3(16.0, 3.0, -10.0),
		"fov": 40.0,
	},
	# Straight down over the boards, as the match camera sees a fight there.
	"fans_overhead": {
		"from": Vector3(13.0, 16.0, -6.0),
		"look_at": Vector3(13.0, 0.0, -6.01),
		"fov": 45.0,
	},
	# The front row through the glass, from the ice and from over the boards
	# looking along them: where a raised hand meets the pane (ARENA_PREVIEW_RINK).
	"glass": {
		"from": Vector3(9.6, 1.9, -11.0),
		"look_at": Vector3(13.4, 1.5, -11.0),
		"fov": 50.0,
	},
	"glass_along": {
		"from": Vector3(13.05, 2.9, -14.5),
		"look_at": Vector3(13.25, 1.3, -10.0),
		"fov": 45.0,
	},
	# The same stretch from the match camera's side of the ice.
	"glass_match": {
		"from": Vector3(2.0, 7.5, -11.0),
		"look_at": Vector3(13.2, 1.2, -11.0),
		"fov": 35.0,
	},
	# The goal lamp on the end glass behind the +Z net: from the slot, close from
	# beside it, from the match camera's height and from the seats behind
	# (ARENA_PREVIEW_RINK, which also stands the goals up).
	"lamp": {
		"from": Vector3(0.0, 1.8, 23.0),
		"look_at": Vector3(0.0, 2.7, 30.48),
		"fov": 45.0,
	},
	"lamp_close": {
		"from": Vector3(1.6, 3.3, 28.6),
		"look_at": Vector3(0.0, 3.2, 30.48),
		"fov": 40.0,
	},
	"lamp_match": {
		"from": Vector3(0.0, 9.0, 12.0),
		"look_at": Vector3(0.0, 1.5, 28.0),
		"fov": 40.0,
	},
	"lamp_seats": {
		"from": Vector3(1.4, 3.6, 33.2),
		"look_at": Vector3(0.0, 3.1, 30.48),
		"fov": 45.0,
	},
	# The ice crew's door in the -Z end boards and the bay behind it: from the
	# ice, from the match camera's height, from the seats over the tunnel and
	# down the tunnel from the far end (ARENA_PREVIEW_RINK; ARENA_PREVIEW_CREW
	# opens the doors and puts the machines out).
	"crew_door": {
		"from": Vector3(-2.5, 2.2, -19.0),
		"look_at": Vector3(-2.5, 1.6, -30.48),
		"fov": 50.0,
	},
	"crew_door_match": {
		"from": Vector3(6.0, 10.0, -12.0),
		"look_at": Vector3(-2.5, 1.0, -32.0),
		"fov": 40.0,
	},
	"crew_bay": {
		"from": Vector3(5.0, 10.5, -40.0),
		"look_at": Vector3(-2.5, 0.5, -32.5),
		"fov": 55.0,
	},
	"crew_sheet": {
		"from": Vector3(0.0, 52.0, -30.0),
		"look_at": Vector3(0.0, 0.0, -2.0),
		"fov": 50.0,
	},
	# Framed on the lead machine wherever ARENA_PREVIEW_CREW has put it: `from`
	# and `look_at` are in its own frame, nose toward -Z.
	"crew_machine": {
		"on_machine": true,
		"from": Vector3(4.2, 2.6, -5.0),
		"look_at": Vector3(0.0, 1.0, -0.9),
		"fov": 40.0,
	},
	"crew_machine_rear": {
		"on_machine": true,
		"from": Vector3(3.6, 2.4, 5.2),
		"look_at": Vector3(0.0, 0.9, -0.4),
		"fov": 40.0,
	},
	"crew_machine_side": {
		"on_machine": true,
		"from": Vector3(7.0, 1.4, -0.9),
		"look_at": Vector3(0.0, 1.1, -0.9),
		"fov": 35.0,
	},
	"wide": {
		"from": Vector3(26.0, 14.0, 34.0),
		"look_at": Vector3(0.0, 2.0, 0.0),
		"fov": 50.0,
	},
}


func _initialize() -> void:
	_render_shots()


# Deferred one frame past _initialize: the root window is not finished setting
# itself up when a `-s` script first runs, and nodes parented into it before
# that report themselves as outside the tree (so global_position and look_at
# both fail).
func _render_shots() -> void:
	await process_frame
	var out_dir: String = OS.get_environment("ARENA_PREVIEW_OUT")
	if out_dir.is_empty():
		out_dir = "user://arena_preview"
	DirAccess.make_dir_recursive_absolute(out_dir)

	var wanted: Array[String] = []
	var requested: String = OS.get_environment("ARENA_PREVIEW_SHOTS")
	if requested.is_empty():
		for name: String in _SHOTS:
			wanted.append(name)
	else:
		for name: String in requested.split(",", false):
			wanted.append(name.strip_edges())

	var world := Node3D.new()
	root.add_child(world)
	var lead_machine: Node3D = null
	_light(world)
	var stands := ArenaStands.new()
	world.add_child(stands)
	if OS.get_environment("ARENA_PREVIEW_RINK").is_empty():
		_ice(world, stands)
	else:
		var rink_script: GDScript = load("res://Scripts/actors/hockey_rink.gd")
		var rink: Node3D = rink_script.new()
		world.add_child(rink)
		var hit: PackedFloat64Array = OS.get_environment("ARENA_PREVIEW_PUCK_HIT").split_floats(",")
		if hit.size() == 5:
			rink.call("_on_puck_marked_boards", Vector3(hit[0], hit[1], hit[2]), hit[3], hit[3])
			var vfx: Node = rink.find_child("BoardCheckVFX", true, false)
			vfx.call("_set_puck_rattle", hit[4])
			vfx.set_process(false)
		var crew_at: String = OS.get_environment("ARENA_PREVIEW_CREW")
		if crew_at.is_empty():
			var goal_script: GDScript = load("res://Scripts/actors/hockey_goal.gd")
			for facing: int in [1, -1]:
				var goal: Node3D = goal_script.new()
				goal.set("facing", facing)
				world.add_child(goal)
		else:
			# By name and by call: a class this script names is compiled before
			# the autoloads it leans on exist (see the header).
			var crew: Node = rink.find_child("IceResurfacer", false, false)
			crew.call("pose_at", 18.0, crew_at.to_float())
			lead_machine = crew.get_child(0)
	var excitement: String = OS.get_environment("ARENA_PREVIEW_EXCITEMENT")
	if not excitement.is_empty():
		_feel(Vector4(excitement.to_float(), 0.0, 0.0, 0.0), Vector4(excitement.to_float(), 0.0, 0.0, 0.0))
	var felt: PackedStringArray = OS.get_environment("ARENA_PREVIEW_REACTION").split(",", false)
	if not felt.is_empty():
		_feel(ArenaCrowd.feeling(CrowdReactionRules.Reaction[felt[0]], 1.0),
				ArenaCrowd.feeling(CrowdReactionRules.Reaction[felt[-1]], 1.0))
	var look: PackedFloat64Array = OS.get_environment("ARENA_PREVIEW_LOOK").split_floats(",")
	if look.size() == 3:
		ArenaCrowd.shared_material().set_shader_parameter("look_at",
				Vector3(look[0], look[1], look[2]))
		ArenaCrowd.shared_material().set_shader_parameter("look_weight", 1.0)

	var bang: PackedFloat64Array = OS.get_environment("ARENA_PREVIEW_BANG").split_floats(",")
	if bang.size() == 5:
		ArenaCrowd.shared_material().set_shader_parameter("bang_pos",
				Vector3(bang[0], bang[1], bang[2]))
		ArenaCrowd.shared_material().set_shader_parameter("bang", bang[3])
		ArenaCrowd.shared_material().set_shader_parameter("bang_startle", bang[4])

	var cam := Camera3D.new()
	world.add_child(cam)
	cam.current = true
	var no_cull: bool = not OS.get_environment("ARENA_PREVIEW_NO_CULL").is_empty()
	if no_cull:
		_set_cull_margin(stands, _NO_CULL_MARGIN)
	if not OS.get_environment("ARENA_PREVIEW_AABB_AUDIT").is_empty():
		await process_frame
		_audit_bounds(stands)
	if not OS.get_environment("ARENA_PREVIEW_WALL_AUDIT").is_empty():
		await _audit_wall(stands, cam, out_dir)
		quit()
		return

	for name: String in wanted:
		if not _SHOTS.has(name):
			push_warning("unknown shot: %s" % name)
			continue
		var shot: Dictionary = _SHOTS[name]
		cam.fov = shot.fov
		var frame := Transform3D.IDENTITY
		if shot.get("on_machine", false):
			if lead_machine == null:
				push_warning("%s needs ARENA_PREVIEW_RINK and ARENA_PREVIEW_CREW" % name)
				continue
			frame = lead_machine.global_transform
		cam.global_position = frame * (shot.from as Vector3)
		cam.look_at(frame * (shot.look_at as Vector3))
		var image: Image = await _capture()
		var path: String = "%s/%s.png" % [out_dir, name]
		image.save_png(path)
		print("[arena_preview] %s -> %s" % [name, ProjectSettings.globalize_path(path)])

	quit()


func _feel(home: Vector4, visitors: Vector4) -> void:
	ArenaCrowd.shared_material().set_shader_parameter("home_feeling", home)
	ArenaCrowd.shared_material().set_shader_parameter("visitor_feeling", visitors)


# Draw the current camera and read the frame back. Two frames because the first
# commits the transform and the second is drawn with it.
func _capture() -> Image:
	await process_frame
	await process_frame
	return root.get_texture().get_image()


# Does every hand-written custom_aabb actually contain the geometry it stands
# for? That is the whole question behind a mis-cull: the renderer tests the
# declared box against the frustum, so a box smaller than its instances drops
# them the moment the shortfall leaves the screen. Comparing renders cannot
# answer it — the crowd sways, so two identical frames already differ by
# thousands of pixels — but the instances can be read back and measured under a
# real renderer (not under --headless, where they come back empty).
#
# `slack` is the tightest gap between the true geometry and the declared box,
# over all six faces. Negative means the box is short by that much on some face.
func _audit_bounds(stands: ArenaStands) -> void:
	for child: Node in stands.get_children():
		var mmi: MultiMeshInstance3D = child as MultiMeshInstance3D
		if mmi == null or mmi.multimesh == null or mmi.multimesh.instance_count == 0:
			continue
		var mm: MultiMesh = mmi.multimesh
		var mesh_box: AABB = mm.mesh.get_aabb()
		var truth: AABB = mm.get_instance_transform(0) * mesh_box
		for i: int in range(1, mm.instance_count):
			truth = truth.merge(mm.get_instance_transform(i) * mesh_box)
		var declared: AABB = mm.custom_aabb
		var slack: float = INF
		for axis: int in 3:
			slack = minf(slack, truth.position[axis] - declared.position[axis])
			slack = minf(slack, declared.end[axis] - truth.end[axis])
		print("[aabb] %-18s %4d instances  %s  slack %+.3f m"
				% [mmi.name, mm.instance_count,
						"OK     " if declared.encloses(truth) else "TOO SMALL", slack])


# Does any fan reach through the glass? Looks straight down on stretches of the
# front row (both sides, an end, a corner) over a plain white sheet, and counts
# the pixels on the rink's side of the glass's outer face that are not the
# sheet, through every reaction the crowd has: the cheer rising, a body into
# the boards there as it lands and after, and the turn to a fight. Only a
# renderer can make it: the pose is the shader's.
#
# `through` is those pixels (7 mm each at 1024 px, past _WALL_AUDIT_SLACK) and
# `deepest` how far the worst of them is inside the glass.
# ARENA_PREVIEW_WALL_AUDIT_DUMP (anything) keeps a frame of each pass, and
# ARENA_PREVIEW_NO_WALL (anything) takes the wall away from the crowd, which
# is how to see the audit fail.
const _WALL_AUDIT_VIEWS: Dictionary = {
	"side +x": Vector3(12.6, 0.0, -11.0),
	"side -x": Vector3(-12.6, 0.0, 13.0),
	"end +z": Vector3(0.0, 0.0, 30.1),
	"corner": Vector3(10.4, 0.0, 27.9),
}
# Metres the view is tall.
const _WALL_AUDIT_SPAN: float = 7.2
const _WALL_AUDIT_SLACK: float = 0.012
# No arm is longer than this, so nothing further inside the glass is the crowd's.
const _WALL_AUDIT_DEPTH: float = 0.8
const _WALL_AUDIT_CAMERA_Y: float = 6.0
# The reactions the crowd has besides the cheer and the dejection the states
# below hold, each audited at full on a quiet bowl.
const _WALL_AUDIT_FEELINGS: Array[Vector4] = [
	Vector4(0.0, 1.0, 0.0, 0.0), Vector4(0.0, 0.0, 1.0, 0.0), Vector4(0.0, 0.0, 0.0, 1.0),
]
# [excitement, bang, startle, look weight] per pass.
const _WALL_AUDIT_STATES: Array[Vector4] = [
	Vector4(0.0, 0.0, 0.0, 0.0),
	Vector4(0.3, 0.0, 0.0, 0.0),
	Vector4(0.6, 0.0, 0.0, 0.0),
	Vector4(1.0, 0.0, 0.0, 0.0),
	Vector4(-0.5, 0.0, 0.0, 0.0),
	Vector4(-1.0, 0.0, 0.0, 0.0),
	Vector4(-1.0, 0.5, 0.5, 0.0),
	Vector4(0.0, 0.45, 0.45, 0.0),
	Vector4(0.0, 0.45, 0.0, 0.0),
	Vector4(0.0, 1.0, 1.0, 0.0),
	Vector4(0.0, 1.0, 0.5, 0.0),
	Vector4(0.0, 1.0, 0.0, 0.0),
	Vector4(0.9, 0.0, 0.0, 1.0),
]
const _WALL_AUDIT_FRAMES: int = 3


func _audit_wall(stands: ArenaStands, cam: Camera3D, out_dir: String) -> void:
	var dump: bool = not OS.get_environment("ARENA_PREVIEW_WALL_AUDIT_DUMP").is_empty()
	var mat: ShaderMaterial = ArenaCrowd.shared_material()
	if not OS.get_environment("ARENA_PREVIEW_NO_WALL").is_empty():
		mat.set_shader_parameter("wall_half", Vector2.ZERO)
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = _WALL_AUDIT_SPAN
	cam.near = 0.05
	cam.far = _WALL_AUDIT_CAMERA_Y + 1.0
	var sheet := MeshInstance3D.new()
	var sheet_mesh := PlaneMesh.new()
	sheet_mesh.size = Vector2(stands.rink_width, stands.rink_length) * 1.5
	sheet.mesh = sheet_mesh
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sheet.material_override = white
	sheet.position.y = 0.02
	cam.get_parent().add_child(sheet)
	var worst: int = 0
	for view: String in _WALL_AUDIT_VIEWS:
		var at: Vector3 = _WALL_AUDIT_VIEWS[view]
		cam.global_position = at + Vector3.UP * _WALL_AUDIT_CAMERA_Y
		cam.look_at(at, Vector3.FORWARD)
		var inside: PackedInt32Array = _pixels_inside_the_glass(stands, at,
				(await _capture()).get_size())
		for pass_i: int in _WALL_AUDIT_STATES.size() + _WALL_AUDIT_FEELINGS.size():
			var state := Vector4.ZERO
			var felt: Vector4
			if pass_i < _WALL_AUDIT_STATES.size():
				state = _WALL_AUDIT_STATES[pass_i]
				felt = Vector4(state.x, 0.0, 0.0, 0.0)
			else:
				felt = _WALL_AUDIT_FEELINGS[pass_i - _WALL_AUDIT_STATES.size()]
			_feel(felt, felt)
			mat.set_shader_parameter("bang_pos", at)
			mat.set_shader_parameter("bang", state.y)
			mat.set_shader_parameter("bang_startle", state.z)
			mat.set_shader_parameter("look_at", Vector3(at.x * 0.3, 0.0, at.z * 0.3 + 6.0))
			mat.set_shader_parameter("look_weight", state.w)
			var through: int = 0
			var deepest: float = 0.0
			for _frame: int in _WALL_AUDIT_FRAMES:
				var drawn: Image = await _capture()
				for k: int in range(0, inside.size(), 3):
					var px := Vector2i(inside[k], inside[k + 1])
					var c: Color = drawn.get_pixelv(px)
					if minf(c.r, minf(c.g, c.b)) < 0.9:
						through += 1
						deepest = maxf(deepest, float(inside[k + 2]) * 0.001)
			worst = maxi(worst, through)
			if dump:
				(await _capture()).save_png("%s/wall_%s_%d.png" % [out_dir,
						view.replace(" ", ""), pass_i])
			print("[wall] %-8s felt %s bang %.2f startle %.2f look %.0f  through %5d px  deepest %.3f m  %s"
					% [view, felt, state.y, state.z, state.w, through, deepest,
							"OK" if through == 0 else "THROUGH THE GLASS"])
	print("[wall] %s" % ("clear" if worst == 0 else "worst pass: %d px through" % worst))


# The pixels of a `size` image looking down on `at` that are on the rink's side
# of the glass, within an arm's length of it, as [x, y, millimetres inside]
# triples. The camera looks down with -Z up the image, so +X runs right and +Z
# down it.
func _pixels_inside_the_glass(stands: ArenaStands, at: Vector3,
		size: Vector2i) -> PackedInt32Array:
	var half := Vector2(stands.rink_width * 0.5 + ArenaBowlSpec.GLASS_OUTER,
			stands.rink_length * 0.5 + ArenaBowlSpec.GLASS_OUTER)
	var radius: float = stands.corner_radius + ArenaBowlSpec.GLASS_OUTER
	var metres_per_px: float = _WALL_AUDIT_SPAN / float(size.y)
	var out := PackedInt32Array()
	for y: int in size.y:
		for x: int in size.x:
			var w := Vector2(at.x + (x + 0.5 - size.x * 0.5) * metres_per_px,
					at.z + (y + 0.5 - size.y * 0.5) * metres_per_px)
			var q: Vector2 = w.abs() - (half - Vector2(radius, radius))
			var depth: float = radius - (q.max(Vector2.ZERO).length() + minf(maxf(q.x, q.y), 0.0))
			if depth > _WALL_AUDIT_SLACK and depth < _WALL_AUDIT_DEPTH:
				out.append_array([x, y, roundi(depth * 1000.0)])
	return out


# Push every bound far enough out that nothing can be frustum-culled, for A/B
# against a normal render: identical PNGs mean no visible geometry was being
# dropped in that view, which is the only proof that a hand-written custom_aabb
# is big enough. Real geometry is untouched, so any pixel difference IS a cull.
func _set_cull_margin(stands: ArenaStands, margin: float) -> void:
	for child: Node in stands.get_children():
		var geometry: GeometryInstance3D = child as GeometryInstance3D
		if geometry != null:
			geometry.extra_cull_margin = margin


# Sun plus a lifted ambient, standing in for the arena rig: the staff take a lit
# material, so an unlit render says nothing about how they read.
func _light(world: Node3D) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55.0, -35.0, 0.0)
	sun.light_energy = 1.1
	world.add_child(sun)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.05, 0.06, 0.08)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.78, 0.85)
	environment.ambient_light_energy = 0.55
	env.environment = environment
	world.add_child(env)


# A plain white sheet at y=0 the size of the rink — not the real ice, just a
# floor so figures have something to stand against instead of a void.
func _ice(world: Node3D, stands: ArenaStands) -> void:
	var plane := MeshInstance3D.new()
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(stands.rink_width, stands.rink_length)
	plane.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.88, 0.91, 0.95)
	plane.material_override = mat
	world.add_child(plane)
