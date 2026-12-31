class_name SkaterJerseyHem
extends RefCounted

# The jersey's tail, as the torso carries it (SkaterConnectedMesh). The torso
# rings below PIVOT_Y_M hang partly off the hips rather than the chest: the hips'
# share rides TAIL (SkaterBodySkeleton.TAIL_BONE: the torso's own placement, hung
# from the WAIST, so it takes the hips' fold and twist and not the chest's). By
# BELT_Y_M the FRONT is the hips' entirely — the thighs and the pants push it —
# while the back keeps CARRY_BACK of it and mostly rides up with the chest, as a
# bent-over sweater does over the seat; folded far over, the front's share rides
# a bone the fold turns toward the chest instead (front_share, front_follow).
# From the belt ring down the tail hangs
# free, and SkaterHemFlaps drapes it: each vertex rides its column's bone.
#
# A tuck (GearModelRegistry.TUCK_*) takes the tail in over the pants' lip
# wherever it is tucked — a corner, or all the way round — and the flaps hold it
# there. It changes where the cloth lies and nothing about what carries it: the
# pants' top goes with the jersey instead (SkaterConnectedPants), so the print
# above the belt bends as a loose jersey's does. Beside a tucked corner the tail
# stays outside the pants, lifted toward the belt: the diagonal hem from the
# corner round to the loose front and back.

# Torso-local heights: where the jersey starts to leave the chest, where a
# tuck's blouse starts, the ring that blouses widest, the waistband line, and
# the hem itself (the torso's last station). The torso has a ring at each of the
# last four.
#
# PIVOT_Y_M is the chest's last ring, under the armholes: the sleeves hang from
# the chest (SleeveHang), so every ring the armhole touches rides it alone, and
# the hips take the cloth over from there down to the belt. The trunk folds
# about the hip joints, pulling the chest away from the hips, and the cloth
# between stretches by that over the span it is handed over: over a short one
# the whole fold lands in a band, and the stripe across it thickens, or the
# front turns inside out (test_jersey_handover.gd).
const PIVOT_Y_M: float = 0.025
const BUNCH_Y_M: float = -0.07
const PAD_Y_M: float = -0.125
const BELT_Y_M: float = -0.15
const HEM_Y_M: float = -0.350

# Share of the tail the hips carry at the back; it rises to all of it at the
# front.
const CARRY_BACK: float = 0.3
# The loose front rides the hips while the trunk is up: the thighs and the
# pants push it. Folded far over them, it would sweep down with the chest past
# the cloth the hips hold, about a pivot well behind it (the hip joints), and
# turn inside out in the crease; a jersey hangs from the leaning chest there
# instead, over the thighs. So the hips' hold on it turns toward the chest from
# FROM's forward pitch of the chest off the hips, past a skating lean's, up to
# MAX of the way by TO's (the centre's faceoff address pitches it about 54°).
const FRONT_FOLD_FROM_RAD: float = deg_to_rad(25.0)
const FRONT_FOLD_TO_RAD: float = deg_to_rad(55.0)
const FRONT_FOLLOW_MAX: float = 0.75

# A jersey tucked in all round has slack over the waistband: it blouses out
# over the pants' top, the ring at PAD_Y_M dropped this far to the blouse's
# lowest edge, below the lip the cloth then goes in over. A corner is pulled
# taut into the waistband and has none.
const BLOUSE_DROOP_M: float = PAD_Y_M - BELT_Y_M
# Where a tucked column crosses the pants' lip going in (height, and profile
# radius before the lathe's x/z scale): just over and inside it
# (SkaterConnectedPants, test_jersey_tuck.gd). The tail below is gathered just
# inside the lip, this share of its length and at this radius: the hem beside a
# tucked corner then runs up to the lip itself, and not through the pants'
# side to a tail hanging deep inside them.
const LIP_OVER_Y_M: float = -0.134
const LIP_OVER_RADIUS_M: float = 0.206
const TUCKED_RADIUS_M: float = 0.200
const TUCKED_LENGTH_SHARE: float = 0.1
# Where the tucked cloth centres: on the pants' own rear sway there, which is
# less than the hanging jersey's.
const TUCKED_REAR_SWAY_M: float = 0.010

# A corner tuck, by azimuth on the lathe (0 at the +Z back, toward +X, the
# wearer's right): a back corner pushed in behind that hip, tucked in within
# INNER of it, and the hem either side lifted toward it, out to REAR across the
# back and FRONT round the side, loose past them: a hem swept up across the
# seat from past the spine, and up round the hip from the front of the thigh.
# Short reaches stand the hem up either side of the corner as a notch.
const CORNER_AZIMUTH_RAD: float = deg_to_rad(55.0)
const CORNER_INNER_RAD: float = deg_to_rad(18.0)
const CORNER_FRONT_RAD: float = deg_to_rad(75.0)
const CORNER_REAR_RAD: float = deg_to_rad(95.0)


# How much of a torso vertex at rest height `y` hangs below the chest.
static func hang(y: float) -> float:
	return _smooth((PIVOT_Y_M - y) / (PIVOT_Y_M - BELT_Y_M))


# How much of the hips' hold on the jersey at `azimuth` the front's bone takes:
# all of it straight ahead, none round the sides.
static func front_share(azimuth: float) -> float:
	return _smooth(-cos(azimuth))


# How far the front's bone turns from the hips toward the chest, by how far the
# chest is pitched forward off the hips (`pitch`, radians).
static func front_follow(pitch: float) -> float:
	return FRONT_FOLLOW_MAX * _smooth((pitch - FRONT_FOLD_FROM_RAD)
			/ (FRONT_FOLD_TO_RAD - FRONT_FOLD_FROM_RAD))


# How much of what hangs at `azimuth` the hips carry when it is loose.
static func carry(azimuth: float) -> float:
	return lerpf(CARRY_BACK, 1.0, (1.0 - cos(azimuth)) * 0.5)


# How tucked the jersey is at `azimuth` (the lathe's angle, see
# CORNER_AZIMUTH_RAD) under a GearModelRegistry TUCK_* option: 1 tucked in,
# short of it how far the hem is lifted.
static func tuck_share(tuck: int, azimuth: float) -> float:
	match tuck:
		GearModelRegistry.TUCK_FULL:
			return 1.0
		GearModelRegistry.TUCK_RIGHT:
			return _corner(azimuth, CORNER_AZIMUTH_RAD)
		GearModelRegistry.TUCK_LEFT:
			return _corner(azimuth, -CORNER_AZIMUTH_RAD)
	return 0.0


# 1 where the jersey at `azimuth` is tucked in under the waistband, else 0.
static func tucked_in(tuck: int, azimuth: float) -> float:
	return 1.0 if tuck_share(tuck, azimuth) >= 1.0 else 0.0


# How far down a tucked column's blouse the ring at rest height `y` lies: none
# at BUNCH_Y_M, all of it at PAD_Y_M, rounding out as a bag does rather than
# standing out as a shelf.
static func _sag(y: float) -> float:
	var t: float = clampf((BUNCH_Y_M - y) / (BUNCH_Y_M - PAD_Y_M), 0.0, 1.0)
	return t * t


# The hem pulled taut from the corner runs straight up to it, so the lift is
# linear in angle there, and eases onto the loose hem at the far end.
static func _corner(azimuth: float, centre: float) -> float:
	var toward_front: float = angle_difference(centre, azimuth) * signf(centre)
	var outer: float = CORNER_FRONT_RAD if toward_front > 0.0 else CORNER_REAR_RAD
	var t: float = clampf((outer - absf(toward_front)) / (outer - CORNER_INNER_RAD), 0.0, 1.0)
	return t * t * (2.0 - t)


static func _smooth(t: float) -> float:
	var c: float = clampf(t, 0.0, 1.0)
	return c * c * (3.0 - 2.0 * c)


# A torso ring at rest height `y`, tucked: each point tucked in is moved about
# the ring's own centre (`z_off` behind the axis) to the radius and height the
# tuck gives it; the rest are left (a lifted tail is SkaterConnectedMesh's).
# `ring` is the lathe's — sides + 1 points from `phase`, the last repeating the
# first — at profile radius `radius` scaled by `xs` / `zs`; `blouse` is how far
# a blouse's lowest edge stands out.
static func tuck_ring(ring: PackedVector3Array, y: float, radius: float, z_off: float,
		tuck: int, phase: float, xs: float, zs: float, blouse: float) -> PackedVector3Array:
	if tuck == GearModelRegistry.TUCK_NONE or y > BUNCH_Y_M + 1e-5:
		return ring
	var sides: int = ring.size() - 1
	var out := PackedVector3Array(ring)
	for k: int in ring.size():
		var theta: float = TAU * float(k) / float(sides) + phase
		var r: float = radius
		# How far the ring is from the body's flat faces to the waistband's round.
		var round_share: float = 1.0
		var ty: float = y
		var tz: float = z_off
		if tucked_in(tuck, theta) == 0.0:
			continue
		if y > BELT_Y_M + 1e-5:
			var sag: float = _sag(y)
			round_share = sag
			var slack: float = sag if tuck == GearModelRegistry.TUCK_FULL else 0.0
			r += blouse * slack
			ty = y - BLOUSE_DROOP_M * slack
			tz = lerpf(z_off, TUCKED_REAR_SWAY_M, sag)
		elif y > BELT_Y_M - 1e-5:
			r = LIP_OVER_RADIUS_M
			ty = LIP_OVER_Y_M
			tz = TUCKED_REAR_SWAY_M
		else:
			r = TUCKED_RADIUS_M
			ty = LIP_OVER_Y_M + (y - BELT_Y_M) * TUCKED_LENGTH_SHARE
			tz = TUCKED_REAR_SWAY_M
		var at := Vector3(sin(theta) * r * xs, ty, tz + cos(theta) * r * zs)
		out[k] = Vector3(lerpf(ring[k].x, at.x, round_share), ty,
				lerpf(ring[k].z, at.z, round_share))
	return out
