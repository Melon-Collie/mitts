extends GutTest

# NetBladeCollision + NetGeometry — the stick's net, and the shared definition of
# where the net is.
#
# The geometry-parity block is the most important thing in this file. There used
# to be TWO nets (docs/net-play-plan.md §1): the loose puck collided with the real
# cage while the blade and the carried puck were clamped out of a flat box 10 cm
# wider and, at height, up to 33 cm deeper. These tests exist to stop that
# divergence reappearing.

const GL: float = GameRules.GOAL_LINE_Z
const HW: float = GameRules.NET_HALF_WIDTH
const ICE: float = 0.03
const GIVE: float = 0.12
const THICK: float = 0.012
const EPS: float = 0.001

var _r := NetBladeCollision.Result.new()


func _resolve(prev: Vector3, heel: Vector3, toe: Vector3) -> NetBladeCollision.Result:
	NetBladeCollision.resolve(prev, heel, toe, THICK, GIVE, _r)
	return _r


# A blade lying along +x (across the mouth) with its heel at `heel`.
func _flat_toe(heel: Vector3, length: float = 0.30) -> Vector3:
	return heel + Vector3(length, 0.0, 0.0)


# ── Geometry parity: one net, not two ─────────────────────────────────────────

func test_side_twine_sits_at_the_post_line_not_the_trapezoid_flare() -> void:
	# The old blade box used NET_HALF_WIDTH + NET_PUCK_BUFFER = 1.015, within half
	# a centimetre of the 1.02 flare the puck model was explicitly fixed to stop
	# using. The cage does not flare.
	assert_almost_eq(NetGeometry.cavity_half_width(), HW, EPS,
			"side twine is the post line")
	assert_lt(NetGeometry.cavity_half_width(), GameRules.NET_BACK_HALF_WIDTH,
			"and is strictly inside the trapezoid back width")


func test_back_twine_tapers_with_height() -> void:
	# The old blade box was flat at NET_DEPTH + buffer at every height.
	var at_ice: float = NetGeometry.back_depth_at_height(0.0)
	var at_bar: float = NetGeometry.back_depth_at_height(GameRules.NET_HEIGHT)
	assert_almost_eq(at_ice, GameRules.NET_DEPTH, EPS, "full depth at the ice")
	assert_almost_eq(at_bar, GameRules.NET_TOP_DEPTH, EPS, "shallow at the top shelf")
	assert_lt(at_bar, at_ice, "the twine leans back as it drops")
	# The height where the old flat box was worst wrong.
	assert_lt(NetGeometry.back_depth_at_height(0.6), 0.85,
			"at 0.6 m the real twine is far shallower than a flat 1.12 wall")


func test_blade_and_puck_stop_on_the_same_surfaces() -> void:
	# With both clearances at zero the two colliders must agree about where the
	# twine IS. This is the test that catches a second net being reintroduced.
	for y: float in [0.0, 0.2, 0.6, 1.0, 1.2]:
		var depth: float = NetGeometry.back_depth_at_height(y)
		var inside := Vector3(0.0, y, GL + depth + 0.05)
		# Puck view: interior clamp limit at this height.
		var puck_limit: float = GL + NetGeometry.back_depth_at_height(inside.y)
		# Blade view: same surface, offset only by the mesh give it is allowed.
		NetBladeCollision.resolve(
				Vector3(0.0, y, GL + 0.2), inside, inside, 0.0, 0.0, _r)
		var blade_stop: float = inside.z + _r.offset.z
		assert_almost_eq(blade_stop, puck_limit, EPS,
				"blade and puck share the back twine at y=%.2f" % y)


func test_interior_classification_is_shared() -> void:
	# Both colliders route their two-sided face choice through this one call.
	assert_true(NetGeometry.interior_or_mouth(Vector3(0.0, ICE, GL + 0.3)),
			"inside the cavity")
	assert_true(NetGeometry.interior_or_mouth(Vector3(0.0, ICE, GL - 0.1)),
			"in front of the mouth, within the posts")
	assert_false(NetGeometry.interior_or_mouth(Vector3(1.4, ICE, GL - 0.1)),
			"in front of the goal line but wide of the posts")
	assert_false(NetGeometry.interior_or_mouth(Vector3(0.0, ICE, GL + 2.0)),
			"behind the cage")
	assert_false(NetGeometry.interior_or_mouth(Vector3(0.0, 1.4, GL + 0.3)),
			"above the crossbar")


# ── The segment test — the case a point sample cannot see ─────────────────────

func test_blade_sweeping_across_the_post_is_caught() -> void:
	# THE wraparound case. Heel inside the mouth, toe outside the post: both
	# ENDPOINTS are clear of the 3 cm pipe, and the blade straddles it. A point
	# sample (which is what the net used to get) misses this entirely.
	var heel := Vector3(HW - 0.12, ICE, GL)
	var toe := Vector3(HW + 0.12, ICE, GL)
	var res: NetBladeCollision.Result = _resolve(heel, heel, toe)
	assert_true(res.hit(), "the straddling blade hits the post")
	assert_ne(res.pipe_normal, Vector3.ZERO, "and it is iron, not twine")


func test_blade_clear_of_the_post_is_untouched() -> void:
	var heel := Vector3(0.0, ICE, GL - 0.4)
	assert_false(_resolve(heel, heel, _flat_toe(heel)).hit(),
			"a blade out in the slot collides with nothing")


func test_blade_in_the_open_mouth_is_untouched() -> void:
	# The mouth is open. This is the whole reason legality needs no separate rule.
	var heel := Vector3(0.0, ICE, GL + 0.05)
	var prev := Vector3(0.0, ICE, GL - 0.1)
	assert_false(_resolve(prev, heel, heel + Vector3(0.2, 0.0, 0.0)).hit(),
			"a blade riding in through the mouth is free")


func test_blade_above_the_crossbar_is_untouched() -> void:
	var heel := Vector3(0.0, GameRules.NET_HEIGHT + 0.3, GL + 0.3)
	assert_false(_resolve(heel, heel, _flat_toe(heel)).hit(),
			"a raised stick over the net is not the blade collider's business")


# ── Twine is compliant and does not strip ─────────────────────────────────────

func test_blade_sinks_into_side_twine_from_outside_and_stops() -> void:
	# Reaching in from beside the cage: the stick buries itself in the mesh and
	# goes no further. It is not teleported to a face and it is NOT iron.
	var prev := Vector3(HW + 0.4, ICE, GL + 0.5)
	var heel := Vector3(HW - 0.5, ICE, GL + 0.5)
	var res: NetBladeCollision.Result = _resolve(prev, heel, heel)
	assert_true(res.hit(), "the side mesh stops the reach")
	assert_eq(res.pipe_normal, Vector3.ZERO, "twine is not iron — no strip signal")
	var stopped_x: float = heel.x + res.offset.x
	assert_almost_eq(stopped_x, HW - GIVE, EPS,
			"stopped exactly one mesh-give inside the twine")


func test_blade_sinks_into_back_twine_from_outside_and_stops() -> void:
	var prev := Vector3(0.0, ICE, GL + 1.6)
	var heel := Vector3(0.0, ICE, GL + 0.6)
	var res: NetBladeCollision.Result = _resolve(prev, heel, heel)
	assert_true(res.hit(), "the back mesh stops a reach from behind")
	assert_eq(res.pipe_normal, Vector3.ZERO, "still twine")
	var moved: Vector3 = heel + res.offset
	assert_gt(NetGeometry.back_plane_distance(moved), -GIVE - EPS,
			"never pulled through the back twine into the cavity")


func test_blade_inside_the_cavity_is_held_inside() -> void:
	# A legal occupant driving outward is stopped by the same twine, from the
	# other side. No mouth column, no lateral coin flip — just the mesh.
	# The overshoot is a tick of blade travel, not the half metre this used to
	# sample: containment reaches as far as the cage's own footprint and no
	# further, since past that the blade never crossed the mesh at all.
	var prev := Vector3(0.0, ICE, GL + 0.3)
	var heel := Vector3(HW + 0.2, ICE, GL + 0.3)
	var res: NetBladeCollision.Result = _resolve(prev, heel, heel)
	assert_true(res.hit(), "pressing the side mesh from inside")
	var stopped_x: float = heel.x + res.offset.x
	assert_almost_eq(stopped_x, HW + GIVE, EPS, "held at the twine plus its give")


# ── Iron reports itself, so the caller can strip ──────────────────────────────

func test_post_contact_reports_an_outward_normal() -> void:
	var heel := Vector3(HW - 0.01, ICE, GL)
	var res: NetBladeCollision.Result = _resolve(heel, heel, heel)
	assert_true(res.hit(), "on the pipe")
	assert_ne(res.pipe_normal, Vector3.ZERO, "iron reports itself")
	assert_almost_eq(res.pipe_normal.length(), 1.0, EPS, "normal is unit")
	assert_almost_eq(res.pipe_normal.y, 0.0, EPS, "a vertical pipe pushes horizontally")
	# The blade ends up clear of the pipe.
	var moved: Vector3 = heel + res.offset
	var gap: float = Vector2(moved.x - HW, moved.z - GL).length()
	assert_almost_eq(gap, GameRules.NET_POST_RADIUS + THICK, EPS,
			"ejected flush against the iron")


func test_both_ends_are_handled_for_either_end_of_the_rink() -> void:
	for sign_z: float in [1.0, -1.0]:
		var gl: float = GL * sign_z
		var heel := Vector3(HW - 0.01, ICE, gl)
		var res: NetBladeCollision.Result = _resolve(heel, heel, heel)
		assert_ne(res.pipe_normal, Vector3.ZERO,
				"post contact detected at the %s end" % ("+Z" if sign_z > 0.0 else "-Z"))


func test_result_is_reset_between_resolves() -> void:
	# The Result is shared scratch on the hot path; a stale pipe_normal would
	# fabricate a strip.
	var post_heel := Vector3(HW - 0.01, ICE, GL)
	_resolve(post_heel, post_heel, post_heel)
	assert_ne(_r.pipe_normal, Vector3.ZERO, "primed with a pipe hit")
	var clear := Vector3(0.0, ICE, GL - 3.0)
	var res: NetBladeCollision.Result = _resolve(clear, clear, _flat_toe(clear))
	assert_false(res.hit(), "clear of everything")
	assert_eq(res.pipe_normal, Vector3.ZERO, "and the stale strip signal is gone")

# ── The panels are finite: a plane equation is not a surface ──────────────────
# Every face test asks a plane which side of it a point is on, and a plane runs
# to the horizon. Without the panel's own span the back mesh is a wall across the
# rink: it pinned a stick in the corner against a surface metres away, and the
# stick then hung there while the player skated off it.

func test_a_blade_out_by_the_boards_touches_nothing_at_goal_line_depth() -> void:
	# The reported bug, at its own coordinates: a skater jammed on the boards in
	# the corner, blade at the depth of the back twine but nine metres wide of it.
	# (A prev INSIDE the cage nine metres from its blade is a stale one, which
	# side_anchor re-seeds — see test_a_teleport_reseeds_the_anchor.)
	var heel := Vector3(9.4, ICE, GL + 0.6)
	for prev: Vector3 in [
			Vector3(9.3, ICE, GL + 1.4),    # prev behind the back plane
			Vector3(8.0, ICE, GL + 0.5)]:   # prev beside the cage, out wide
		assert_false(_resolve(prev, heel, _flat_toe(heel)).hit(),
				"nothing to collide with out there (prev=%s)" % prev)


func test_a_blade_rounding_the_cage_is_not_pinned_by_the_back_mesh() -> void:
	# Past the side twine but still within the cage's footprint, at back-mesh
	# depth, having come from behind the cage. The back panel does not span this
	# far, so the SIDE panel is the surface — and from outside it, that means the
	# blade is left where it is rather than dragged back and up the slant.
	var heel := Vector3(HW + 0.15, ICE, GL + 0.5)
	var res: NetBladeCollision.Result = _resolve(
			Vector3(HW + 0.15, ICE, GL + 1.6), heel, heel + Vector3(0.0, 0.0, -0.30))
	assert_almost_eq(res.offset.z, 0.0, EPS, "no push along the back mesh's normal")
	assert_almost_eq(res.offset.y, 0.0, EPS, "and none up its slant")


func test_a_stick_inside_pulled_wholly_past_the_footprint_is_held_by_the_side_twine() -> void:
	# A drag toward a cursor beyond the side net can propose a whole blade outside
	# the cage's footprint in one tick. The footprint early-out is for a stick that
	# is outside; for one inside, skipping it is the stick going through the mesh.
	var heel := Vector3(GameRules.NET_BACK_HALF_WIDTH + 0.08, ICE, GL + 0.4)
	var res: NetBladeCollision.Result = _resolve(
			Vector3(HW - 0.1, ICE, GL + 0.4), heel, _flat_toe(heel))
	assert_true(res.hit(), "the interior side face still holds it")
	assert_almost_eq(heel.x + res.offset.x + 0.30, HW + GIVE, EPS,
			"toe back at the twine's give")


# ── Round the back: the stick slides, it does not hang ───────────────────────
# From outside, the cage is one solid seen from above, and a blade leaves it by
# the shortest push that clears heel and toe together.

func test_a_blade_behind_the_cage_is_not_held_by_the_side_panels_plane() -> void:
	# The side panel ends at the back of the cage. A stick that came round the
	# corner sunk in the twine, its blade now behind the cage, is past it.
	var back: float = GL + NetGeometry.back_depth_at_height(ICE)
	var prev := Vector3(-HW - EPS, ICE, back - 0.02)
	var heel := Vector3(-HW + 0.3, ICE, back + 0.05)
	assert_false(_resolve(prev, heel, heel).hit(), "nothing stands behind the cage")


func test_the_back_twine_holds_a_blade_on_the_ice() -> void:
	var prev := Vector3(0.0, ICE, GL + 1.6)
	var heel := Vector3(0.0, ICE, GL + 0.6)
	assert_almost_eq(_resolve(prev, heel, heel).offset.y, 0.0, EPS,
			"pushed back, not up the slant")


func test_a_blade_swept_across_a_back_corner_slides_round_it() -> void:
	# A stick reached in from behind, its toe ahead of its heel and past the
	# back twine, dragged across the corner a centimetre a step. The anchor is
	# kept the way SkaterIKCoordinator keeps it, from the blade's middle.
	var back: float = GL + NetGeometry.back_depth_at_height(ICE)
	var blade := Vector3(-0.20, 0.0, -0.22)
	var step_m: float = 0.01
	var held := Vector3(-HW - 0.5, ICE, back)
	var anchor: Vector3 = held + blade * 0.5
	var worst_step: float = 0.0
	var worst_lag: float = 0.0
	for i: int in range(1, 140):
		var heel := Vector3(-HW - 0.5 + step_m * i, ICE, back)
		anchor = NetBladeCollision.side_anchor(anchor, held + blade * 0.5)
		var now: Vector3 = heel + _resolve(anchor, heel, heel + blade).offset
		worst_step = maxf(worst_step, now.distance_to(held))
		worst_lag = maxf(worst_lag, heel.x - now.x)
		held = now
		for end: Vector3 in [held, held + blade]:
			assert_false(absf(end.x) < HW - GIVE - EPS and end.z > GL
					and NetGeometry.back_plane_distance(end) < -GIVE - EPS,
					"step %d: an end is through the twine at %s" % [i, end])
	assert_lt(worst_step, 0.10, "no hop: the blade moves with the drag")
	assert_lt(worst_lag, 0.15, "and it is never left hanging on the corner")
	assert_gt(held.x, -HW + 0.8, "it ends up across the back of the cage")


func test_a_reach_driven_deep_in_from_beside_never_leaves_by_the_back() -> void:
	# Nearer the back stop than the side one, but the stick is beside the cage.
	var prev := Vector3(HW + 0.4, ICE, GL + 0.6)
	var heel := Vector3(HW - 0.5, ICE, GL + 0.6)
	var res: NetBladeCollision.Result = _resolve(prev, heel, heel)
	assert_almost_eq(res.offset.z, 0.0, EPS, "not out through the back")
	assert_almost_eq(heel.x + res.offset.x, HW - GIVE, EPS, "back out the side it came in by")


func test_a_blade_behind_the_cage_is_held_by_the_back_however_its_stick_is_held() -> void:
	# The stick's hand beside the cage settles the back corner, where the blade
	# is both beside and behind. A blade behind the cage alone is the back's.
	var back: float = GL + GameRules.NET_DEPTH
	var prev := Vector3(0.2, ICE, back + 0.2)
	var heel := Vector3(0.2, ICE, back - 0.3)
	NetBladeCollision.resolve(prev, heel, heel, THICK, GIVE, _r, true)
	assert_gt(_r.offset.z, 0.1, "pushed back out behind; got %s" % _r.offset)
	var corner := Vector3(HW + 0.05, ICE, back - 0.05)
	var in_cage := Vector3(HW - 0.4, ICE, back - 0.2)
	NetBladeCollision.resolve(corner, in_cage, in_cage, THICK, GIVE, _r, true)
	assert_almost_eq(_r.offset.z, 0.0, EPS, "at the corner it still leaves by the side")


# ── side_anchor: which side of the mesh the stick is on ──────────────────────
# A blade pressed into compliant twine sits on either side of the plane, so the
# next resolve must classify from the contact as a RIGID mesh would have stopped
# it — never from the raw contact, which flips the face holding the stick.

func test_an_anchor_inside_stays_inside_while_the_blade_is_sunk_through() -> void:
	var anchor := Vector3(HW - 0.1, ICE, GL + 0.4)
	var sunk := Vector3(HW + 0.03, ICE, GL + 0.45)
	var next: Vector3 = NetBladeCollision.side_anchor(anchor, sunk)
	assert_true(NetGeometry.interior_or_mouth(next), "still classified inside: %s" % next)
	assert_almost_eq(next.z, sunk.z, EPS, "and it follows the blade along the mesh")


func test_an_anchor_outside_stays_outside_while_the_blade_is_sunk_through() -> void:
	var anchor := Vector3(HW + 0.1, ICE, GL + 0.4)
	var sunk := Vector3(HW - 0.03, ICE, GL + 0.45)
	assert_false(NetGeometry.interior_or_mouth(NetBladeCollision.side_anchor(anchor, sunk)),
			"still classified outside")


func test_an_anchor_behind_stays_behind_while_the_blade_is_sunk_through() -> void:
	var back: float = GL + GameRules.NET_DEPTH
	var anchor := Vector3(0.2, ICE, back + 0.2)
	var sunk := Vector3(0.2, ICE, back - 0.03)
	var next: Vector3 = NetBladeCollision.side_anchor(anchor, sunk)
	assert_gte(NetGeometry.back_plane_distance(next), 0.0, "still behind the back twine")


func test_an_anchor_crosses_through_the_mouth() -> void:
	var anchor := Vector3(0.3, ICE, GL - 0.2)
	var in_cage := Vector3(0.3, ICE, GL + 0.1)
	assert_eq(NetBladeCollision.side_anchor(anchor, in_cage), in_cage,
			"nothing solid in the mouth — the anchor goes in with the stick")
	var out_front := Vector3(1.1, ICE, GL - 0.1)
	assert_eq(NetBladeCollision.side_anchor(Vector3(0.6, ICE, GL - 0.1), out_front), out_front,
			"and round the front of the post")


func test_a_teleport_reseeds_the_anchor() -> void:
	var anchor := Vector3(0.0, ICE, GL + 0.3)
	var far := Vector3(9.4, ICE, GL + 0.6)
	assert_eq(NetBladeCollision.side_anchor(anchor, far), far,
			"metres from the anchor is a teleport, not a stick through the mesh")


func _cast(from: Vector2, toward: Vector2) -> float:
	return NetGeometry.ray_to_net(from, (toward - from).normalized(), ICE, THICK)


func test_reaching_at_the_side_mesh_from_beside_the_cage_is_bounded() -> void:
	var from := Vector2(1.9, GL + 0.45)
	var t: float = _cast(from, Vector2(0.0, GL + 0.45))
	assert_lt(t, INF, "the side twine bounds the reach")
	var hit_x: float = from.x - t
	assert_almost_eq(hit_x, HW, 0.01, "stopped at the side twine, not inside it")


func test_reaching_at_the_back_mesh_from_behind_is_bounded() -> void:
	var from := Vector2(0.0, GL + 2.2)
	var t: float = _cast(from, Vector2(0.0, GL + 0.2))
	assert_lt(t, INF, "the back twine bounds the reach")
	assert_almost_eq(from.y - t, GL + NetGeometry.back_depth_at_height(ICE), 0.01,
			"stopped on the back twine at blade height")


func test_reaching_in_through_the_mouth_is_never_bounded() -> void:
	# Net-front play, wraparounds and jams all live here. If this ever bounds,
	# the limit has become the thing that stops a legal tuck.
	var from := Vector2(0.0, GL - 1.2)
	assert_true(is_inf(_cast(from, Vector2(0.0, GL + 0.5))), "straight in through the mouth")
	assert_true(is_inf(_cast(Vector2(0.5, GL - 0.8), Vector2(-0.2, GL + 0.4))),
			"angled in through the mouth")


func test_crossing_the_goal_line_at_the_post_is_bounded() -> void:
	# Just outside the clear span between the post inner faces: that is frame and
	# side netting, not opening, so the reach stops.
	var from := Vector2(HW + 0.02, GL - 0.6)
	var t: float = _cast(from, Vector2(HW + 0.02, GL + 0.6))
	assert_lt(t, INF, "a reach crossing the line at the post meets iron")
	# The panel slab alone declines this ray — at |x| > NET_HALF_WIDTH it never
	# enters the cavity — so it is the PIPE that bounds it, which is why the cast
	# tests both.
	assert_true(is_inf(NetGeometry.ray_to_solid_face(from, Vector2(0.0, 1.0), ICE)),
			"panels alone do not see it")
	assert_almost_eq(from.y + t, GL - GameRules.NET_POST_RADIUS - THICK, 0.02,
			"stopped on the near face of the pipe")


func test_open_ice_is_unbounded_by_the_net() -> void:
	assert_true(is_inf(_cast(Vector2(4.0, GL - 6.0), Vector2(6.0, GL - 6.0))),
			"nowhere near the cage")


func test_limit_holds_for_the_other_end() -> void:
	var from := Vector2(1.9, -GL - 0.45)
	assert_lt(_cast(from, Vector2(0.0, -GL - 0.45)), INF, "-Z end bounds the same way")
	assert_true(is_inf(_cast(Vector2(0.0, -GL + 1.2), Vector2(0.0, -GL - 0.5))),
			"-Z mouth is open the same way")


# ray_to_net skips the cage for a ray leaving the near end from in front of
# it; wherever it does, the full face and post tests must find nothing either.
func test_the_net_ray_skips_only_rays_that_miss() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4E455452  # "NETR"
	var skipped: int = 0
	for i: int in 20000:
		var origin := Vector2(rng.randf_range(-6.0, 6.0),
				rng.randf_range(-30.0, 30.0) if i % 2 == 0
				else signf(rng.randf() - 0.5) * rng.randf_range(24.0, 28.5))
		var dir := Vector2.from_angle(rng.randf_range(-PI, PI))
		var y: float = rng.randf_range(0.0, 1.2)
		var clearance: float = rng.randf_range(0.0, 0.1)
		var full: float = minf(NetGeometry.ray_to_solid_face(origin, dir, y),
				NetGeometry.ray_to_post(origin, dir, clearance))
		var got: float = NetGeometry.ray_to_net(origin, dir, y, clearance)
		if is_inf(got) and not is_inf(full):
			fail_test("ray %d from %s along %s skipped a hit at %.4f" % [i, origin, dir, full])
			return
		if not is_inf(got) and got != full:
			fail_test("ray %d: %.6f, the full test %.6f" % [i, got, full])
			return
		if is_inf(got) and dir.y * signf(NetGeometry.near_end_z(origin.y)) <= 0.0:
			skipped += 1
	gut.p("%d of 20000 rays skipped the cage" % skipped)
	assert_gt(skipped, 5000, "the early-out covers the rays heading away")


# distance_to_near_net bounds every ray to the near net from below: the reach
# limit skips its ray on it.
func test_the_near_net_distance_bounds_every_ray() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4E455444  # "NETD"
	var hits: int = 0
	for i: int in 20000:
		var origin := Vector2(rng.randf_range(-4.0, 4.0),
				signf(rng.randf() - 0.5) * rng.randf_range(20.0, 29.0))
		var dir := Vector2.from_angle(rng.randf_range(-PI, PI))
		var clearance: float = rng.randf_range(0.0, 0.1)
		var t: float = NetGeometry.ray_to_net(origin, dir, rng.randf_range(0.0, 1.2), clearance)
		if is_inf(t):
			continue
		hits += 1
		var d: float = NetGeometry.distance_to_near_net(origin, clearance)
		if t < d - 0.0001:
			fail_test("a ray from %s meets the net at %.4f inside the bound %.4f" % [origin, t, d])
			return
	assert_gt(hits, 500, "the fuzz hit the net")


# A blade lying along the side twine, toe at the back corner, its heel driven
# into the cage: mid-blade is within half a blade of behind, and the back's
# push is the shorter one.
func test_a_stick_held_beside_the_cage_is_never_pushed_out_the_back() -> void:
	var side: float = NetGeometry.cavity_half_width()
	var back: float = GL + GameRules.NET_DEPTH
	var prev := Vector3(side + EPS, ICE, back - 0.15)
	var heel := Vector3(side - 0.45, ICE, back - 0.30)
	var toe := Vector3(side - 0.45, ICE, back)
	assert_gt(absf(_resolve(prev, heel, toe).offset.z), 0.1,
			"with nothing said of the hand the shorter push is the back's")
	var hand := Vector3(side + 0.1, 1.0, back - 0.4)
	var body := Vector3(side + 0.5, 1.0, back - 0.4)
	assert_true(NetBladeCollision.reaches_from_beside(hand, body, GIVE), "a hand beside the cage")
	assert_false(NetBladeCollision.reaches_from_beside(
			Vector3(side + 0.1, 1.0, back + 0.4), body, GIVE), "and one behind it")
	NetBladeCollision.resolve(prev, heel, toe, THICK, GIVE, _r, true)
	assert_almost_eq(_r.offset.z, 0.0, 0.0001, "held from beside, it goes back out the side")
	assert_gt(_r.offset.x, 0.3, "by the whole of the side's push")


# A hand reaching in after a blade in the cage comes in over the twine's line;
# the body the cage stops is still where the stick came from.
func test_a_hand_over_the_cage_comes_from_where_its_body_is() -> void:
	var side: float = NetGeometry.cavity_half_width()
	var back: float = GL + GameRules.NET_DEPTH
	var beside := Vector3(side + 0.4, 1.0, back - 0.4)
	var behind := Vector3(side - 0.4, 1.0, back + 0.4)
	var last: bool = true
	for step: int in 40:
		var over := Vector3(side + 0.1 - 0.01 * step, 1.0, back - 0.4)
		var now: bool = NetBladeCollision.reaches_from_beside(over, beside, GIVE)
		assert_eq(now, last, "a hand %.2f m in from the side twine, its body beside" % (0.01 * step - 0.1))
		last = now
	assert_false(NetBladeCollision.reaches_from_beside(
			Vector3(side - 0.4, 1.0, back - 0.1), behind, GIVE),
			"in over the back twine from a body behind, it comes from behind")
	assert_false(NetBladeCollision.reaches_from_beside(
			Vector3(side - 0.4, 1.0, GL - 0.2), beside, GIVE),
			"and a hand out in front of the mouth is its own word")
