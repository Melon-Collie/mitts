class_name ArenaCrowd
extends RefCounted

# The spectators: where they sit, what they wear, and how hard they react.
#
# Split in two along the cache line `ArenaStands` keeps. `fill_layout` produces
# the color-independent half — transforms, animation rolls, section AABBs — which
# is deterministic under a fixed seed and so is built once per geometry and
# reused for the process lifetime. `paint` writes the per-instance colors, which
# depend on the team colors and so re-run whenever those move. A rebuild with
# unchanged colors reattaches without touching a single instance.

# Deterministic seed so the editor preview matches the runtime build. Shared by
# the layout roll and the paint roll: two passes over the same stream, so a
# spectator's colours belong to the same person their stature does.
const _SEED: int = 31337

# Away-fan share inside the designated visiting block. A feel constant: real
# visiting sections read as a wall of away colors with locals mixed through,
# and 0.7 sells that without looking like a printed flag.
const _AWAY_SECTION_FILL: float = 0.7

# Shared by both crowd MultiMeshes and — static — across arena instances:
# the cached body/head meshes embed this material, so it must be the same
# object for every bowl the process ever builds, or its writes from a
# fresh arena would land on a dead material.
static var _crowd_material: ShaderMaterial = null

# Civilian shirts/coats for the neutral fan slice.
const _NEUTRAL_BODY_PALETTE: Array[Color] = [
	Color(0.25, 0.25, 0.28),  # charcoal
	Color(0.55, 0.45, 0.35),  # khaki
	Color(0.78, 0.74, 0.70),  # cream
	Color(0.40, 0.36, 0.32),  # taupe
	Color(0.92, 0.88, 0.85),  # off-white
	Color(0.35, 0.40, 0.45),  # slate
	Color(0.62, 0.30, 0.20),  # rust
]

# One spectator as painted: their colors, and whether they came with the
# visitors.
class Fan:
	var body: Color
	var head: Color
	var visiting: bool = false


var _spec: ArenaBowlSpec
var _path: ArenaBowlPath
var _rake: ArenaBowlRake
# Rebuilt with the spectators (a rebuild frees all children), so guard reads
# with is_instance_valid during the free→re-add window.
var _flashbulbs: CrowdFlashbulbs = null
var _instances: Array[MultiMeshInstance3D] = []
var _clock_rate: float = 1.0


func _init(spec: ArenaBowlSpec, path: ArenaBowlPath, rake: ArenaBowlRake) -> void:
	_spec = spec
	_path = path
	_rake = rake
	_write_wall()


# Where the rink's wall stands, for crowd.gdshader: the front row reaches for
# the glass and no further.
func _write_wall() -> void:
	var mat: ShaderMaterial = shared_material()
	mat.set_shader_parameter("wall_half", Vector2(
			_spec.rink_width * 0.5 + ArenaBowlSpec.GLASS_OUTER,
			_spec.rink_length * 0.5 + ArenaBowlSpec.GLASS_OUTER))
	mat.set_shader_parameter("wall_corner_radius",
			_spec.corner_radius + ArenaBowlSpec.GLASS_OUTER)
	mat.set_shader_parameter("wall_board_top_y", ArenaBowlSpec.BOARD_TOP_Y)
	mat.set_shader_parameter("wall_board_out",
			ArenaBowlSpec.BOARD_OUTER - ArenaBowlSpec.GLASS_OUTER)


# Drop the process-lifetime crowd material. It holds a GPU RID that survives
# scene changes for perf, and a static var is freed at script-unload — AFTER the
# RenderingServer finalizes — so at exit it would destruct with a null server and
# its RID would be reported as leaked. Only call at app quit.
static func release_shared_material() -> void:
	_crowd_material = null


# Shared material — crowd.gdshader reads the per-instance MultiMesh color for
# albedo (its alpha flags a bare head), shades it by height on the figure, and
# animates sway, hop and the arms from INSTANCE_CUSTOM + the
# feeling uniforms. One material across every crowd MultiMesh and across rebuilds, so
# a feeling persists and a single uniform write drives the whole bowl.
# Cull disabled like the terrace material: the figures are open where they sit
# on the seat, and a camera below an upper-deck row sees up into them.
static func shared_material() -> ShaderMaterial:
	if _crowd_material == null:
		_crowd_material = ArenaFigureMesh.new_material()
		_crowd_material.set_shader_parameter("house_light", ArenaBowlSpec.HOUSE_LIGHT)
		_crowd_material.set_shader_parameter("house_saturation", ArenaBowlSpec.HOUSE_SATURATION)
	return _crowd_material


# How a side's fans take `reaction` at `level` (0..1), as crowd.gdshader's
# feeling reads it.
static func feeling(reaction: CrowdReactionRules.Reaction, level: float) -> Vector4:
	match reaction:
		CrowdReactionRules.Reaction.CHEER, CrowdReactionRules.Reaction.ROAR:
			return Vector4(level, 0.0, 0.0, 0.0)
		CrowdReactionRules.Reaction.GROAN:
			return Vector4(-level, 0.0, 0.0, 0.0)
		CrowdReactionRules.Reaction.APPLAUSE:
			return Vector4(0.0, level, 0.0, 0.0)
		CrowdReactionRules.Reaction.BOO:
			return Vector4(0.0, 0.0, level, 0.0)
		CrowdReactionRules.Reaction.OOH:
			return Vector4(0.0, 0.0, 0.0, level)
	return Vector4.ZERO


# What `team_id`'s fans feel. Written by the owner's reactions — this is the
# sink, not the clock. The flashbulbs are the building's, so they pop for its
# own team.
func set_feeling(team_id: int, felt: Vector4) -> void:
	var home: bool = CrowdReactionRules.is_home(team_id)
	shared_material().set_shader_parameter("home_feeling" if home else "visitor_feeling", felt)
	if home and _flashbulbs != null and is_instance_valid(_flashbulbs):
		_flashbulbs.set_excitement(maxf(felt.x, 0.0))


# The time the sway, the hop and the pounding are at (s); the owner's clock.
func set_clock(t: float) -> void:
	shared_material().set_shader_parameter("clock", t)


# The rate the flashbulbs pop and fade at against the frame's time.
func set_clock_rate(rate: float) -> void:
	_clock_rate = rate
	if _flashbulbs != null and is_instance_valid(_flashbulbs):
		_flashbulbs.set_clock_rate(rate)


# The fans behind the glass at `at` (world space) jump up, `amount` 0..1, and
# those right at it lean back from it, `startle` 0..1.
func set_bang(at: Vector3, amount: float, startle: float) -> void:
	var mat: ShaderMaterial = shared_material()
	mat.set_shader_parameter("bang_pos", at)
	mat.set_shader_parameter("bang", amount)
	mat.set_shader_parameter("bang_startle", startle)


# Something on the ice the bowl turns to watch (world space), and how far it
# has turned, 0..1. The sink again: the owner eases the weight.
func set_look(at: Vector3, weight: float) -> void:
	var mat: ShaderMaterial = shared_material()
	mat.set_shader_parameter("look_at", at)
	mat.set_shader_parameter("look_weight", weight)


# ── Layout ───────────────────────────────────────────────────────────────────

# Build the color-independent half of the crowd into `layout`: per-section
# MultiMesh pairs with meshes, transforms, anim data, and AABBs. Each section
# is a pair because bodies tint with the team-mix color while heads tint from
# the skin/hat palette. A section is split again by detail: the first
# `crowd_detail_rows` of the lower bowl get the full figure, everyone further
# out the far one. Colors and custom data stay default until the first `paint`
# pass, which knows whose fan each one is.
func fill_layout(layout: Dictionary) -> void:
	var transforms: Array[Transform3D] = []
	var anim_data: Array[Color] = []
	var away_block: PackedByteArray = PackedByteArray()
	var far: PackedByteArray = PackedByteArray()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _SEED
	for i: int in _rake.lower_row_count():
		var placed: int = transforms.size()
		_append_row(transforms, anim_data, away_block, rng,
				_rake.lower_row_offset(i) + _rake.seat_inset(),
				_rake.lower_row_y(i), i, false)
		_flag_detail(far, transforms.size() - placed, i >= _spec.crowd_detail_rows)
	# Upper deck rows. bench_row -1: the bench cutout is an ice-level concern
	# only — the deck hangs far above the benches.
	for j: int in _rake.upper_row_count():
		var placed: int = transforms.size()
		_append_row(transforms, anim_data, away_block, rng,
				_rake.upper_row_offset(j) + _rake.seat_inset(),
				_rake.upper_row_y(j), -1, true)
		_flag_detail(far, transforms.size() - placed, true)

	var meshes: Array[ArrayMesh] = [
		ArenaFigureMesh.seated_body_mesh(shared_material()),
		ArenaFigureMesh.head_mesh(shared_material()),
		ArenaFigureMesh.far_body_mesh(shared_material()),
		ArenaFigureMesh.far_head_mesh(shared_material()),
	]
	var body_mms: Array[MultiMesh] = []
	var head_mms: Array[MultiMesh] = []
	var away_flags: Array[PackedByteArray] = []
	var rolls: Array[PackedColorArray] = []
	for slice: PackedInt32Array in ArenaBowlPath.sector_bins(transforms):
		for tier: int in 2:
			var idxs := PackedInt32Array()
			for src: int in slice:
				if far[src] == tier:
					idxs.append(src)
			if idxs.is_empty():
				continue
			var body_mm: MultiMesh = _make_multimesh(meshes[tier * 2], idxs.size())
			var head_mm: MultiMesh = _make_multimesh(meshes[tier * 2 + 1], idxs.size())
			var slice_away: PackedByteArray = PackedByteArray()
			slice_away.resize(idxs.size())
			var slice_rolls := PackedColorArray()
			slice_rolls.resize(idxs.size())
			var seed_aabb: AABB = AABB(transforms[idxs[0]].origin, Vector3.ZERO)
			for n_i: int in idxs.size():
				var src: int = idxs[n_i]
				body_mm.set_instance_transform(n_i, transforms[src])
				head_mm.set_instance_transform(n_i, transforms[src])
				slice_away[n_i] = away_block[src]
				slice_rolls[n_i] = anim_data[src]
				seed_aabb = seed_aabb.expand(transforms[src].origin)
			# Godot's auto-AABB for MultiMesh is unreliable when transforms are
			# pushed via set_instance_transform individually (vs. a single
			# `buffer` set), and especially when the source mesh AABB is offset
			# from origin. Without an explicit AABB the renderer mis-culls whole
			# stretches of crowd from certain angles.
			var section_aabb: AABB = grow_section_aabb(seed_aabb)
			body_mm.custom_aabb = section_aabb
			head_mm.custom_aabb = section_aabb
			body_mms.append(body_mm)
			head_mms.append(head_mm)
			away_flags.append(slice_away)
			rolls.append(slice_rolls)
	layout["body_mms"] = body_mms
	layout["head_mms"] = head_mms
	layout["away_flags"] = away_flags
	layout["rolls"] = rolls


func _flag_detail(far: PackedByteArray, count: int, is_far: bool) -> void:
	for n: int in count:
		far.append(1 if is_far else 0)


func _make_multimesh(mesh: ArrayMesh, count: int) -> MultiMesh:
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = count
	return mm


# Grow a section's origin-fit AABB to hold the tallest spectator a stature roll
# can produce, in any pose, turned any way, plus what crowd.gdshader adds on top:
# up to _HOP of celebration hop and a sway of up to _SWAY per unit of height. An
# under-sized AABB gets the whole section frustum-culled.
const _HOP: float = 0.18
const _SWAY: float = 0.14


func grow_section_aabb(seed_aabb: AABB) -> AABB:
	var pose: AABB = ArenaFigureMesh.crowd_pose_bounds()
	var scale: float = ArenaFigureMesh.CROWD_SCALE_MAX
	var reach: float = Vector2(maxf(-pose.position.x, pose.end.x),
			maxf(-pose.position.z, pose.end.z)).length()
	var horizontal: float = (reach + _SWAY * pose.end.y) * scale
	var pos: Vector3 = seed_aabb.position \
			- Vector3(horizontal, -minf(pose.position.y, 0.0) * scale, horizontal)
	var end: Vector3 = seed_aabb.end \
			+ Vector3(horizontal, (pose.end.y + _HOP) * scale, horizontal)
	return AABB(pos, end - pos)


# One ring of spectators at `spectator_off` outward of the boards, feet at
# `y`. bench_row is the lower-bowl row index for the bench cutout, or -1 for
# rows the cutout can never apply to (the upper deck). is_upper selects the
# deck for the visiting-fan block (upper only). Appends a matching 0/1 flag
# to away_block per placed spectator.
func _append_row(transforms: Array[Transform3D], anim_data: Array[Color],
		away_block: PackedByteArray, rng: RandomNumberGenerator,
		spectator_off: float, y: float, bench_row: int, is_upper: bool) -> void:
	var away_section: int = _path.away_section_id()
	var resampled: PackedVector2Array = ArenaBowlPath.resample_uniform(
			_path.sample_offset_path(spectator_off), _spec.spectator_spacing)
	for i: int in resampled.size():
		var p: Vector2 = resampled[i]
		if bench_row >= 0 and (ArenaRinksideLayout.in_bench_zone(bench_row, p)
				or ArenaRinksideLayout.in_resurfacer_bay(bench_row, p,
						ArenaRinksideLayout.RESURFACER_BAY_SEAT_MARGIN)):
			continue
		# Vacancy roll first (before any jitter rolls) so the occupied seats'
		# jitter stream is stable relative to the seat sequence.
		if rng.randf() > _spec.attendance:
			continue
		var arc_s: float = _path.base_path_s(p)
		if _path.in_aisle(arc_s):
			continue
		var pos: Vector3 = Vector3(p.x,
				y + rng.randf_range(-_spec.spectator_y_jitter, _spec.spectator_y_jitter),
				p.y)
		# Square to the row, like the seat under them — the jitter is what breaks
		# up the rank, not a per-fan bearing to centre ice.
		var yaw: float = ArenaBowlPath.row_facing_yaw(resampled, i) \
				+ deg_to_rad(rng.randf_range(-_spec.spectator_yaw_jitter_deg,
						_spec.spectator_yaw_jitter_deg))
		var stature: float = rng.randf_range(ArenaFigureMesh.SEATED_STATURE_MIN,
				ArenaFigureMesh.SEATED_STATURE_MAX)
		var spectator_basis: Basis = Basis(Vector3.UP, yaw).scaled(
				Vector3.ONE * ArenaFigureMesh.seated_scale(stature))
		transforms.append(Transform3D(spectator_basis, pos))
		away_block.append(1 if is_upper and _spec.num_aisles > 0
				and _path.section_id(arc_s) == away_section else 0)
		# Animation roll (crowd.gdshader INSTANCE_CUSTOM): phase de-sync,
		# sway amplitude, hop amplitude. Same data on body and head so the
		# two draw calls move as one person.
		anim_data.append(Color(
				rng.randf(),
				rng.randf_range(0.6, 1.4),
				rng.randf_range(0.2, 1.0),
				0.0))


# ── Paint ────────────────────────────────────────────────────────────────────

# Roll body/head colors for every spectator. Own rng stream (same _SEED),
# consumed across the sections in their fixed build order, so the fan-mix
# assignment is deterministic and identical across repaints of the same
# layout. Seats flagged into the visiting-fan block roll the away-heavy mix.
# The side a fan takes goes into their custom data beside the animation roll.
func paint(layout: Dictionary) -> void:
	var body_mms: Array[MultiMesh] = layout.body_mms
	var head_mms: Array[MultiMesh] = layout.head_mms
	var away_flags: Array[PackedByteArray] = layout.away_flags
	var rolls: Array[PackedColorArray] = layout.rolls
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = _SEED
	var fan := Fan.new()
	for k: int in body_mms.size():
		var body_mm: MultiMesh = body_mms[k]
		var head_mm: MultiMesh = head_mms[k]
		var slice_away: PackedByteArray = away_flags[k]
		for i: int in body_mm.instance_count:
			roll_fan(rng, fan, slice_away[i] != 0)
			var custom: Color = rolls[k][i]
			custom.a = 1.0 if fan.visiting else 0.0
			body_mm.set_instance_custom_data(i, custom)
			head_mm.set_instance_custom_data(i, custom)
			body_mm.set_instance_color(i, fan.body)
			head_mm.set_instance_color(i, fan.head)


# Roll one spectator's colors and side into `fan`. Plain clothes are a local's:
# they side with the home team, in the visiting block too.
# Body roll: home_fan_ratio of home colors, away_fan_ratio of away colors,
# rest neutral civilian shirts. Real arenas skew heavily toward home, with
# the traveling support concentrated in one visiting block (in_away_block —
# away-heavy, zero home) plus a sprinkle scattered through the bowl.
# Within each team slice, secondary_color_ratio swap to the secondary tint.
# Head roll: skin/hat palette by default, with a small team_cap_ratio chance
# of a team-colored hat for committed fans.
func roll_fan(rng: RandomNumberGenerator, fan: Fan, in_away_block: bool = false) -> void:
	var roll: float = rng.randf()
	var home_cut: float = 0.0 if in_away_block else _spec.home_fan_ratio
	var away_cut: float = _AWAY_SECTION_FILL if in_away_block else _spec.away_fan_ratio
	var body: Color
	fan.visiting = false
	var team_loyalty: Color = Color(0, 0, 0, 0)  # alpha=0 sentinel = neutral
	if roll < home_cut:
		var base: Color = _spec.home_color_secondary \
				if rng.randf() < _spec.secondary_color_ratio else _spec.home_color
		body = _shade(base, rng)
		team_loyalty = _spec.home_color
	elif roll < home_cut + away_cut:
		var base: Color = _spec.away_color_secondary \
				if rng.randf() < _spec.secondary_color_ratio else _spec.away_color
		body = _shade(base, rng)
		team_loyalty = _spec.away_color
		fan.visiting = true
	else:
		body = _NEUTRAL_BODY_PALETTE[rng.randi() % _NEUTRAL_BODY_PALETTE.size()]
	var head: Color
	if team_loyalty.a > 0.0 and rng.randf() < _spec.team_cap_ratio:
		head = _shade(team_loyalty, rng)
	else:
		head = ArenaFigureMesh.roll_head(rng)
	fan.body = body
	fan.head = head


func _shade(base: Color, rng: RandomNumberGenerator) -> Color:
	var s: float = rng.randf_range(-0.18, 0.18)
	return base.lightened(s) if s > 0.0 else base.darkened(-s)


# ── Attach ───────────────────────────────────────────────────────────────────

func attach(root: Node3D, layout: Dictionary) -> void:
	var body_mms: Array[MultiMesh] = layout.body_mms
	var head_mms: Array[MultiMesh] = layout.head_mms
	for k: int in body_mms.size():
		var body_mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		body_mmi.multimesh = body_mms[k]
		body_mmi.name = "SpectatorBodies%d" % k
		# The crowd casts no shadows. Thousands of instances × the 8 shadow-
		# casting ceiling spotlights (RinkArena.tscn) is the arena's biggest
		# shadow-map cost, and crowd-on-crowd shadows up in the stands are never
		# visible from the rink-focused camera — a shimmer at best, given the
		# sway/hop animation. (The goalie disables shadow casting the same way.)
		body_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(body_mmi)
		_instances.append(body_mmi)
		var head_mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		head_mmi.multimesh = head_mms[k]
		head_mmi.name = "SpectatorHeads%d" % k
		head_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(head_mmi)
		_instances.append(head_mmi)

	_flashbulbs = CrowdFlashbulbs.new()
	_flashbulbs.name = "CrowdFlashbulbs"
	_flashbulbs.set_sources(head_mms)
	_flashbulbs.set_clock_rate(_clock_rate)
	root.add_child(_flashbulbs)


# Shows or hides the fans and their flashbulbs, leaving their seats empty. A
# hidden flashbulb rig stops spawning too.
func set_shown(shown: bool) -> void:
	for mmi: MultiMeshInstance3D in _instances:
		if is_instance_valid(mmi):
			mmi.visible = shown
	if _flashbulbs != null and is_instance_valid(_flashbulbs):
		_flashbulbs.visible = shown
		_flashbulbs.process_mode = Node.PROCESS_MODE_INHERIT if shown \
				else Node.PROCESS_MODE_DISABLED
