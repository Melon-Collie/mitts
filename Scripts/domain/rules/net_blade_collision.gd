class_name NetBladeCollision

# The stick's collision with the net. Two materials, because a real goal is two
# materials and they behave nothing alike:
#
#   PIPES (posts) — hard, thin, exactly where they are drawn. The blade stops on
#     iron, and a carried puck driven into iron is stripped off the pipe's own
#     reflection (SkaterIKCoordinator). Ringing a post should cost you the puck.
#   TWINE (sides, back) — compliant. The blade sinks in to `mesh_give` against
#     the mesh and stops there. It is NOT teleported to a face, and touching
#     twine does NOT strip the puck: a stick buried in the side mesh simply
#     cannot do anything, which is what physically happens and what reads
#     correctly.
#
# There is no legality concept here — no "did you enter through the mouth", no
# mouth column, no `allow_front`. This is a surface. A puck ends up in the net
# only by going through the mouth, because the mouth is the only opening; see
# `docs/net-play-plan.md` §3.
#
# The blade is a SEGMENT (heel → toe), not a point. It has to be: a post is 3 cm
# across and a blade ~30 cm long, so a stick sweeping across the post with both
# ends clear is the case that decides wraparound goals, and it is invisible to
# any point sample. (The boards test the same two ends —
# `Skater.clamp_blade_to_walls`.)
#
# Pure and allocation-free: fills a caller-owned Result.

class Result:
	# World-space translation to apply to the blade. The caller owns the blade
	# anchor (a heel, in practice) and moves it by this; the arm is then rebuilt
	# to reach it via TopHandIK.hand_for_clamped_blade.
	var offset: Vector3 = Vector3.ZERO
	# Outward normal of the pipe struck, or ZERO when only twine was touched.
	# Non-zero is the strip signal AND the direction the puck leaves along.
	var pipe_normal: Vector3 = Vector3.ZERO

	func hit() -> bool:
		return offset != Vector3.ZERO or pipe_normal != Vector3.ZERO


# Resolve the blade segment against the near end's net. `prev` is used only to
# classify where the stick is (inside the cage, beside it, behind it), and must
# be a side_anchor rather than a raw contact (SkaterIKCoordinator keeps it): a
# contact pressed into the twine sits on either side of the plane, and
# classifying from that flips the face holding the stick.
#
# `half_thickness` is the blade's own reach perpendicular to the segment;
# `mesh_give` is how deep the twine lets it sink before stopping.
#
# Returns true when anything was hit.
static func resolve(
		prev: Vector3,
		heel: Vector3,
		toe: Vector3,
		half_thickness: float,
		mesh_give: float,
		result: Result,
		from_beside: bool = false) -> bool:
	result.offset = Vector3.ZERO
	result.pipe_normal = Vector3.ZERO
	# A stick above the crossbar is over the net, not in it — the roof twine is
	# the puck's problem, and constraining a raised stick there would fight the
	# deflect/stick-lift poses for no gameplay gain.
	if heel.y > GameRules.NET_HEIGHT and toe.y > GameRules.NET_HEIGHT:
		return false
	var end_z: float = NetGeometry.near_end_z(heel.z)
	# Cheap early-out: the whole blade is well clear of this end's cage.
	var reach: float = GameRules.NET_DEPTH + half_thickness + 1.0
	if absf(heel.z - end_z) > reach and absf(toe.z - end_z) > reach:
		return false
	var interior: bool = NetGeometry.interior_or_mouth(prev)
	# Same in x, which the depth test above cannot stand in for: the cage is
	# NET_BACK_HALF_WIDTH across at its widest, so a stick OUTSIDE it and out by
	# the boards is touching nothing however close to the goal line it is. The
	# bound is the cage's own footprint plus this caller's clearance — a stick
	# within the give is sunk in compliant mesh, one beyond it never crossed
	# anything — and it is what stops a blade in the corner from being claimed by
	# a face whose plane happens to run past it. Tested on the blade's x-INTERVAL
	# rather than end by end, so a segment lying across the cage still resolves.
	# Never for a stick that is INSIDE: a pose pulled wholly past the footprint in
	# one tick is the stick going through the side net, and the interior faces
	# are what bring it back. (An inside `prev` with a blade metres away is a
	# stale one — side_anchor re-seeds across a teleport.)
	var lateral: float = GameRules.NET_BACK_HALF_WIDTH + half_thickness + mesh_give
	if not interior and (minf(heel.x, toe.x) > lateral or maxf(heel.x, toe.x) < -lateral):
		return false

	# ── Pipes first: iron wins, and a post hit is the terminal answer ─────────
	# Resolved before twine so a blade wedged at the post reports the pipe (which
	# strips) rather than a side-mesh graze (which does not).
	var a := Vector2(heel.x, heel.z)
	var b := Vector2(toe.x, toe.z)
	var near_x: float = GameRules.NET_HALF_WIDTH if heel.x >= 0.0 else -GameRules.NET_HALF_WIDTH
	var post: Vector3 = NetGeometry.post_overlap_xz(a, b, near_x, end_z, half_thickness)
	if post.x <= 0.0:
		post = NetGeometry.post_overlap_xz(a, b, -near_x, end_z, half_thickness)
	if post.x > 0.0:
		result.pipe_normal = Vector3(post.y, 0.0, post.z)
		result.offset = result.pipe_normal * post.x
		return true
	# The mouth-corner bends, so the blade sees the same three-piece frame the puck
	# does. Sampled at the blade's closest approach to the bend's centre rather
	# than swept along it: unlike the post — which a stick sweeps ACROSS at ice
	# level, the case that decides wraparounds — the bend is only reachable by a
	# raised stick already near the crown, where a point sample is honest.
	if _resolve_bend(heel, toe, end_z, half_thickness, result):
		return true

	# ── Twine: compliant, and two-sided like the mesh it models ──────────────
	# The surface the blade stops at is the twine pushed back by `mesh_give`, so
	# the stick visibly sinks into the mesh instead of skidding along an invisible
	# hard wall standing off it. An end over the bar is over the net: the other
	# end stands in for it.
	var low_heel: Vector3 = heel if heel.y <= GameRules.NET_HEIGHT else toe
	var low_toe: Vector3 = toe if toe.y <= GameRules.NET_HEIGHT else heel
	var offset: Vector3
	if interior:
		# Each end measured on its own, and the larger correction adopted, exactly
		# as the board clamp does across heel and toe — one translation has to
		# satisfy both ends. Measuring the toe after the heel's shift instead
		# reports only the toe's REMAINING overrun, which then loses to the heel's
		# and leaves the toe that far through the mesh.
		offset = _interior_offset(low_heel, mesh_give, end_z)
		var toe_offset: Vector3 = _interior_offset(low_toe, mesh_give, end_z)
		if toe_offset.length_squared() > offset.length_squared():
			offset = toe_offset
	else:
		offset = _exterior_offset(prev, low_heel, low_toe, mesh_give, end_z, from_beside)
	if offset == Vector3.ZERO:
		return false
	result.offset = offset
	return true


# The point to classify the NEXT resolve from: `contact` as a rigid (zero-give)
# twine would have stopped it, classified from the previous such point. A blade
# pressed into compliant mesh sits on either side of the plane, so its own
# contact can't say which face holds it; this can, because it is never on the
# far side of a panel from the side the stick is on, and it stays within the
# give of the blade, so it follows a stick sliding along the mesh. The stick
# changes sides only the ways a real one can: through the mouth, round a post,
# over the bar. A contact further than TELEPORT_M from the anchor is a teleport
# (faceoff staging, a reconcile snap) and re-seeds it.
const SIDE_EPS_M: float = 0.001
const TELEPORT_M: float = 1.0


static func side_anchor(anchor: Vector3, contact: Vector3) -> Vector3:
	if anchor.distance_squared_to(contact) > TELEPORT_M * TELEPORT_M \
			or contact.y > GameRules.NET_HEIGHT:
		return contact
	var end_z: float = NetGeometry.near_end_z(contact.z)
	if NetGeometry.interior_or_mouth(anchor):
		return contact + _interior_offset(contact, -SIDE_EPS_M, end_z)
	return contact + _exterior_offset(anchor, contact, contact, -SIDE_EPS_M, end_z, false)


# Blade vs a mouth-corner bend. Samples the blade at its closest approach to the
# bend's centre, then does the same sphere-vs-centre-line test the puck does.
# Fills `result` and returns true on contact.
static func _resolve_bend(
		heel: Vector3, toe: Vector3, end_z: float, half_thickness: float,
		result: Result) -> bool:
	var lo: float = NetGeometry.post_top_y() - half_thickness
	var hi: float = GameRules.NET_HEIGHT + half_thickness
	if (heel.y < lo and toe.y < lo) or (heel.y > hi and toe.y > hi):
		return false
	# The bend the blade is nearest, then the point on the blade nearest IT.
	var side: float = 1.0 if (heel.x + toe.x) >= 0.0 else -1.0
	var centre := Vector3(
			side * GameRules.NET_CROWN_HALF_WIDTH, NetGeometry.post_top_y(), end_z)
	var span: Vector3 = toe - heel
	var len_sq: float = span.length_squared()
	var sample: Vector3 = heel
	if len_sq > 0.000001:
		sample = heel + span * clampf((centre - heel).dot(span) / len_sq, 0.0, 1.0)
	var axis: Vector3 = NetGeometry.closest_point_on_bend(sample, end_z)
	var offset: Vector3 = sample - axis
	var d: float = offset.length()
	var reach: float = GameRules.NET_POST_RADIUS + half_thickness
	if d >= reach or d < 0.000001:
		return false
	result.pipe_normal = offset / d
	result.offset = result.pipe_normal * (reach - d)
	return true


# Correction that holds a single blade point of a stick INSIDE the cage within
# the compliant twine: the back and the sides each stop it `mesh_give` past
# their plane.
static func _interior_offset(point: Vector3, mesh_give: float, end_z: float) -> Vector3:
	var az: float = absf(point.z)
	if az <= GameRules.GOAL_LINE_Z:
		return Vector3.ZERO  # in the open mouth — nothing to collide with
	var out := Vector3.ZERO
	var back_limit: float = GameRules.GOAL_LINE_Z \
			+ NetGeometry.back_depth_at_height(point.y) + mesh_give
	if az > back_limit:
		out.z = signf(end_z) * back_limit - point.z
	var side_limit: float = NetGeometry.cavity_half_width() + mesh_give
	if absf(point.x) > side_limit:
		out.x = signf(point.x) * side_limit - point.x
	return out


# Whether a stick held at `hand` by a skater at `body` comes at the cage from
# beside it: seen from above, outside a side twine and short of the back. A
# hand reaching in for a blade in the cage comes over the twine's line while
# the body, which the cage stops, stays where the stick came from; so over
# the cage it is the body that says.
static func reaches_from_beside(hand: Vector3, body: Vector3, mesh_give: float) -> bool:
	var side_stop: float = NetGeometry.cavity_half_width() - mesh_give
	var back_stop: float = _back_stop(0.0, mesh_give)
	var depth: float = absf(hand.z) - GameRules.GOAL_LINE_Z
	var x: float = absf(hand.x)
	if x < side_stop and depth > 0.0 and depth < back_stop:
		depth = absf(body.z) - GameRules.GOAL_LINE_Z
		x = absf(body.x)
	return x >= side_stop and depth < back_stop


# Depth past the goal line at which the back twine stops a stick pressing on it
# from behind at height `y`: the slanted plane, `mesh_give` in along its normal.
static func _back_stop(y: float, mesh_give: float) -> float:
	return GameRules.NET_DEPTH + NetGeometry.BACK_SLOPE * y \
			- mesh_give * NetGeometry.back_plane_norm()


# Room the anchor's region tests allow for roundoff: side_anchor leaves the
# anchor exactly on a stop.
const _REGION_SLACK_M: float = SIDE_EPS_M * 0.5


# Correction that puts the blade segment `a` → `b` of a stick OUTSIDE the cage
# back outside its twine. Seen from above the cage is a box, the side and back
# stops `mesh_give` inside the twine, and the blade leaves it by the shortest
# horizontal push that clears the WHOLE segment: off a side, off the back, or
# along the blade's own normal off a back corner. That third one is the blade
# sliding round the corner: it starts from nothing as the corner touches the
# blade and hands over to a face as an end reaches the corner, where a blade
# held to one face at a time hangs on the corner until it jumps to the other.
#
# `prev` (a side_anchor) says which pushes a stick could have come in by: off a
# side only from beside it, off the back only from behind it. It is mid-blade,
# so it is beside or behind when it is within half the blade of being so. That
# is what stops a reach driven deep in from beside the cage leaving by the back.
#
# `from_beside` (reaches_from_beside) is a stick held from beside the cage:
# its blade lying along the side twine with the toe at the back corner is
# within half a blade of behind, and the back's push would carry the blade
# through the cage with the shaft across its corner. It settles only that
# corner: a blade behind the cage and not beside it is held by the back.
#
# Horizontal: a blade on the ice pressed into the leaning back twine stays on
# the ice. The front is the open mouth and is never pushed out through.
static func _exterior_offset(
		prev: Vector3, a: Vector3, b: Vector3, mesh_give: float, end_z: float,
		from_beside: bool) -> Vector3:
	var end_sign: float = signf(end_z)
	var depth_a: float = a.z * end_sign - GameRules.GOAL_LINE_Z
	var depth_b: float = b.z * end_sign - GameRules.GOAL_LINE_Z
	if depth_a <= 0.0 and depth_b <= 0.0:
		return Vector3.ZERO
	var side_stop: float = NetGeometry.cavity_half_width() - mesh_give
	var x_lo: float = minf(a.x, b.x)
	var x_hi: float = maxf(a.x, b.x)
	if x_lo >= side_stop or x_hi <= -side_stop:
		return Vector3.ZERO
	# Each end's distance behind the back stop at its own height, negative in
	# front of it. With x it is the frame the box is square in.
	var behind_a: float = depth_a - _back_stop(a.y, mesh_give)
	var behind_b: float = depth_b - _back_stop(b.y, mesh_give)
	var back_push: float = -minf(behind_a, behind_b)
	if back_push <= 0.0:
		return Vector3.ZERO
	var span := Vector2(b.x - a.x, behind_b - behind_a)
	var length: float = span.length()
	# The blade's normal, turned to face out of the back.
	var normal := Vector2.ZERO
	var corner_push: float = INF
	if length > 0.000001:
		normal = Vector2(-span.y, span.x) / length
		if normal.y < 0.0:
			normal = -normal
		var along: float = normal.x * a.x + normal.y * behind_a
		# The box's reach along the normal is a back corner one way and a front
		# corner the other; a blade past either touches nothing.
		corner_push = side_stop * absf(normal.x) - along
		var front: float = -side_stop * absf(normal.x) \
				- normal.y * _back_stop(minf(a.y, b.y), mesh_give)
		if corner_push <= 0.0 or along <= front:
			return Vector3.ZERO
	var reach: float = 0.5 * length + _REGION_SLACK_M
	var beside: bool = absf(prev.x) >= side_stop - reach
	var behind: bool = not (from_beside and beside) and prev.z * end_sign \
			- GameRules.GOAL_LINE_Z - _back_stop(prev.y, mesh_give) >= -reach
	var best: float = INF
	var out := Vector3.ZERO
	if beside:
		best = side_stop - x_lo if prev.x > 0.0 else x_hi + side_stop
		out = Vector3(signf(prev.x) * best, 0.0, 0.0)
	if behind and back_push < best:
		best = back_push
		out = Vector3(0.0, 0.0, end_sign * back_push)
	if beside and behind and normal.y > 0.000001 and corner_push < best:
		out = Vector3(normal.x * corner_push, 0.0, end_sign * normal.y * corner_push)
	return out
