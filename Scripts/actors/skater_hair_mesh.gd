class_name SkaterHairMesh
extends RefCounted

# Hair and facial hair: thin shells laid over the head's own facets
# (SkaterHeadForm, and the neck below it), in the helmet's frame so they ride the
# HELMET bone like the face gear. Built once a style and shared: a scalp fits
# every head (the form's envelope), a beard is one per head shape and per mouth
# open or shut. Both wear the one hair colour, as the brows do (SkaterFaceMesh).
#
# A shell is sampled on a grid of (azimuth, height) and stood off the surface
# under it by a lift. The grid has a column on every facet column edge and a row
# on every ring the head and neck crease at, so no quad spans a ridge and sinks
# behind it — the skin would show through as a row of teeth. The lift tapers
# toward the edges so a hairline meets the skin instead of ending in a step.
#
# Scalp hair is a whole head of hair, crown to hairline, as it would be with
# the helmet off: the locker and a replay camera can look up under the rim.
# HairHelmetFit holds it inside the helmet shell and the face gear, and hangs
# and kicks it below the rim.
# Facial hair is one sheet per style with the mouth cut out of it, so a
# translucent style never doubles up; it sits under the face gear, so its lift
# is bounded the same way the face's features are.
#
# With the helmet off (`bare_headed`) nothing holds the scalp down: it stands at
# each style's own height, clear of the shell's fit.

# Azimuth: θ = 0 is +Z (the back), increasing toward +X, as _build_ball and
# _build_helmet sample it. Facial keys are measured from dead front instead.
# Largest azimuth (rad) and height (m) step between grid lines.
const _MAX_TH_STEP: float = TAU / 18.0
const _FACIAL_ROW_M: float = 0.012
const _SCALP_ROW_M: float = 0.02

# Lift an edge tapers down to; the facial sheet tapers over this share of its
# reach, the scalp over this far from its hairline.
const _EDGE_LIFT_M: float = 0.0015
# A bottom edge standing further off the surface than this is closed to it.
const _CLOSE_GAP_M: float = 0.003
const _EDGE_TAPER: float = 0.3
const _HAIRLINE_TAPER_M: float = 0.01
# Over the crown every style's lift blends to its crown lift between these
# heights, so the columns meet at the pole.
const _CROWN_BLEND_Y := Vector2(0.04, 0.12)

# Below the head ball the shell rides the neck, so its lift turns from
# radial (off the head's centre) to horizontal (off the neck) over this band.
const _NECK_BLEND_TOP_Y: float = -0.09
const _NECK_BLEND_BOTTOM_Y: float = -0.125

# Scalp styles, keyed by azimuth from dead back (degrees, mirrored to dead
# front): (θ, the hairline's height, the lift). The keys run the nape, round
# the ear (over it, in a cut that shows it) to the sideburn, up its front edge to
# the temple and across the forehead, which the helmet's brow covers. Each
# style's crown lift follows it.
const _SHORT: Array[Vector3] = [
	Vector3(0.0, -0.128, 0.004),
	Vector3(60.0, -0.104, 0.004),
	Vector3(74.0, -0.078, 0.004),
	Vector3(77.0, 0.014, 0.003),
	Vector3(100.0, 0.014, 0.003),
	Vector3(103.0, -0.028, 0.003),
	Vector3(125.0, -0.022, 0.003),
	Vector3(128.0, 0.022, 0.003),
	Vector3(140.0, 0.050, 0.004),
	Vector3(155.0, 0.068, 0.004),
	Vector3(168.0, 0.076, 0.004),
	Vector3(180.0, 0.078, 0.004),
]
const _SHORT_CROWN_M: float = 0.005
const _MEDIUM: Array[Vector3] = [
	Vector3(0.0, -0.145, 0.008),
	Vector3(60.0, -0.130, 0.008),
	Vector3(90.0, -0.080, 0.007),
	Vector3(108.0, -0.062, 0.005),
	Vector3(125.0, -0.040, 0.004),
	Vector3(128.0, 0.018, 0.004),
	Vector3(140.0, 0.046, 0.006),
	Vector3(155.0, 0.064, 0.007),
	Vector3(168.0, 0.072, 0.008),
	Vector3(180.0, 0.074, 0.008),
]
const _MEDIUM_CROWN_M: float = 0.009
# Short's sides and sideburns, and a full tail behind the neck hanging past the
# helmet to the collar: the drop happens behind the ear.
const _MULLET: Array[Vector3] = [
	Vector3(0.0, -0.188, 0.014),
	Vector3(35.0, -0.182, 0.014),
	Vector3(52.0, -0.166, 0.012),
	Vector3(62.0, -0.090, 0.006),
	Vector3(74.0, -0.078, 0.004),
	Vector3(77.0, 0.014, 0.003),
	Vector3(100.0, 0.014, 0.003),
	Vector3(103.0, -0.028, 0.003),
	Vector3(125.0, -0.022, 0.003),
	Vector3(128.0, 0.022, 0.003),
	Vector3(140.0, 0.050, 0.004),
	Vector3(155.0, 0.068, 0.004),
	Vector3(168.0, 0.076, 0.004),
	Vector3(180.0, 0.078, 0.004),
]
const _MULLET_CROWN_M: float = 0.005
# Clipped high and tight, with a short sideburn; drawn translucent like stubble.
const _BUZZ: Array[Vector3] = [
	Vector3(0.0, -0.112, 0.0025),
	Vector3(60.0, -0.094, 0.0025),
	Vector3(73.0, -0.070, 0.0022),
	Vector3(76.0, 0.016, 0.0022),
	Vector3(101.0, 0.016, 0.0022),
	Vector3(104.0, -0.026, 0.0022),
	Vector3(118.0, -0.022, 0.0022),
	Vector3(121.0, 0.026, 0.0022),
	Vector3(140.0, 0.054, 0.0022),
	Vector3(155.0, 0.070, 0.0022),
	Vector3(168.0, 0.078, 0.0022),
	Vector3(180.0, 0.080, 0.0022),
]
const _BUZZ_CROWN_M: float = 0.0022
# Thick over the ears and the nape, hanging to a blunt edge over the collar.
const _SHAGGY: Array[Vector3] = [
	Vector3(0.0, -0.158, 0.011),
	Vector3(60.0, -0.150, 0.011),
	Vector3(72.0, -0.144, 0.011),
	Vector3(84.0, -0.118, 0.010),
	Vector3(96.0, -0.110, 0.010),
	Vector3(108.0, -0.084, 0.008),
	Vector3(118.0, -0.074, 0.006),
	Vector3(128.0, -0.048, 0.005),
	Vector3(131.0, 0.012, 0.006),
	Vector3(142.0, 0.040, 0.009),
	Vector3(155.0, 0.058, 0.010),
	Vector3(168.0, 0.066, 0.011),
	Vector3(180.0, 0.068, 0.011),
]
const _SHAGGY_CROWN_M: float = 0.012
# Full over the ears and at the back, falling nearly straight from the helmet
# to just under the ears and flipping out at the ends into wings. Drawn on
# coarser rows than the others, so the curtain and the flip read as a few broad
# planes.
const _FLOW: Array[Vector3] = [
	Vector3(0.0, -0.135, 0.018),
	Vector3(40.0, -0.130, 0.020),
	Vector3(70.0, -0.112, 0.022),
	Vector3(95.0, -0.082, 0.020),
	Vector3(112.0, -0.068, 0.012),
	Vector3(128.0, -0.050, 0.005),
	Vector3(131.0, 0.012, 0.006),
	Vector3(142.0, 0.040, 0.009),
	Vector3(155.0, 0.058, 0.010),
	Vector3(168.0, 0.066, 0.011),
	Vector3(180.0, 0.068, 0.011),
]
const _FLOW_CROWN_M: float = 0.012
const _FLOW_ROW_M: float = 0.03
# Medium's outline, stood up in curls (_CURL_*).
const _CURLY_LIFT_M: float = 0.009
const _CURLY_CROWN_M: float = 0.010
# A curl's size round the head and down it (rad, m), and how much of the lift it
# takes away between curls.
const _CURL := Vector2(0.42, 0.022)
const _CURL_DEPTH: float = 0.7
# What a crown stands at with the helmet off (m), per HAIR_* style.
const _LOOSE_CROWN_M: Dictionary[int, float] = {
	HairStyleRegistry.HAIR_SHORT: 0.016, HairStyleRegistry.HAIR_MEDIUM: 0.021,
	HairStyleRegistry.HAIR_MULLET: 0.017, HairStyleRegistry.HAIR_BUZZ: 0.0022,
	HairStyleRegistry.HAIR_SHAGGY: 0.024, HairStyleRegistry.HAIR_FLOW: 0.022,
	HairStyleRegistry.HAIR_PONYTAIL: 0.007, HairStyleRegistry.HAIR_CURLY: 0.032,
	HairStyleRegistry.HAIR_LOCS: 0.016, HairStyleRegistry.HAIR_BRAIDS: 0.006,
}
# How fast a style's hair may close in toward the neck as it falls below the
# head's widest point (m in per m down): what falls faster hangs instead of
# wrapping under the skull. Zero hugs the head all the way down.
const _HUG: float = 0.0
const _SHAGGY_HANG: float = 0.4
const _MULLET_HANG: float = 0.3
const _FLOW_HANG: float = 0.15
# A style's kick at its ends (HairHelmetFit.drape): (height, how far out),
# descending, eased between keys and held past the last.
const _NO_FLARE: Array[Vector2] = []
const _MULLET_FLARE: Array[Vector2] = [Vector2(-0.15, 0.0), Vector2(-0.186, 0.018)]
const _SHAGGY_FLARE: Array[Vector2] = [Vector2(-0.10, 0.0), Vector2(-0.17, 0.012)]
const _FLOW_FLARE: Array[Vector2] = [Vector2(-0.04, 0.0), Vector2(-0.082, 0.025),
		Vector2(-0.135, 0.045)]

# Facial outlines, keyed by azimuth from dead front (degrees, mirrored):
# (φ, top height, bottom height, lift). The last key's φ is where the sheet
# ends. Every style leaves the mouth bare (SkaterFaceMesh.mouth_rect).
const _MUSTACHE: Array[Vector4] = [
	Vector4(0.0, -0.036, -0.0545, 0.006),
	Vector4(8.0, -0.037, -0.0545, 0.006),
	Vector4(13.0, -0.041, -0.057, 0.005),
]
# Mustache, the strips beside the mouth, and the chin under it.
const _GOATEE: Array[Vector4] = [
	Vector4(0.0, -0.036, -0.114, 0.011),
	Vector4(8.0, -0.037, -0.112, 0.010),
	Vector4(13.0, -0.040, -0.108, 0.009),
	Vector4(19.0, -0.042, -0.098, 0.007),
]
# Mustache, chin, jaw and cheeks up to the sideburn.
const _BEARD: Array[Vector4] = [
	Vector4(0.0, -0.036, -0.122, 0.012),
	Vector4(10.0, -0.037, -0.120, 0.011),
	Vector4(14.0, -0.038, -0.118, 0.010),
	Vector4(24.0, -0.030, -0.114, 0.009),
	Vector4(40.0, -0.018, -0.104, 0.008),
	Vector4(52.0, -0.008, -0.090, 0.006),
	Vector4(56.0, -0.004, -0.084, 0.005),
]
# A mustache running past the corners of the mouth, and a strip from each end
# down to the jaw, clear of the chin, or they frame it and it reads as an open
# mouth.
const _HORSESHOE: Array[Vector4] = [
	Vector4(0.0, -0.036, -0.0545, 0.007),
	Vector4(14.0, -0.038, -0.0545, 0.007),
	Vector4(14.3, -0.038, -0.090, 0.008),
	Vector4(21.0, -0.040, -0.088, 0.006),
]
# The beard's footprint carried down off the chin to just above the collar,
# square across the front and hanging from the whole jaw at the sides.
const _LONG_BEARD: Array[Vector4] = [
	Vector4(0.0, -0.035, -0.174, 0.013),
	Vector4(14.0, -0.036, -0.172, 0.013),
	Vector4(24.0, -0.032, -0.168, 0.012),
	Vector4(34.0, -0.024, -0.160, 0.011),
	Vector4(44.0, -0.013, -0.146, 0.010),
	Vector4(52.0, -0.006, -0.130, 0.008),
	Vector4(57.0, -0.002, -0.118, 0.006),
]
# Just the tuft under the lip.
const _SOUL_PATCH: Array[Vector4] = [
	Vector4(0.0, -0.068, -0.092, 0.006),
	Vector4(3.0, -0.068, -0.090, 0.006),
	Vector4(6.0, -0.069, -0.080, 0.004),
]
# Along the edge of the jaw from sideburn to sideburn, the cheeks and lip bare.
const _CHIN_STRAP: Array[Vector4] = [
	Vector4(0.0, -0.096, -0.118, 0.007),
	Vector4(16.0, -0.094, -0.116, 0.006),
	Vector4(32.0, -0.080, -0.108, 0.005),
	Vector4(46.0, -0.050, -0.094, 0.005),
	Vector4(54.0, -0.010, -0.082, 0.005),
	Vector4(60.0, -0.004, -0.074, 0.004),
]
# Side whiskers grown down to the jaw and forward over the cheeks, no chin: a
# key whose top meets its bottom is bare.
const _CHOPS: Array[Vector4] = [
	Vector4(0.0, -0.076, -0.076, 0.004),
	Vector4(24.0, -0.076, -0.076, 0.004),
	Vector4(30.0, -0.054, -0.092, 0.009),
	Vector4(42.0, -0.030, -0.100, 0.011),
	Vector4(54.0, -0.006, -0.092, 0.010),
	Vector4(62.0, 0.002, -0.080, 0.006),
]
# A mustache waxed up at the ends.
const _HANDLEBAR: Array[Vector4] = [
	Vector4(0.0, -0.037, -0.0505, 0.007),
	Vector4(9.0, -0.039, -0.0515, 0.008),
	Vector4(14.0, -0.041, -0.0525, 0.008),
	Vector4(19.0, -0.036, -0.0500, 0.007),
	Vector4(23.0, -0.026, -0.0360, 0.006),
	Vector4(25.0, -0.020, -0.0250, 0.004),
]
# How fast the long beard may close in toward the throat as it falls (m in per
# m down): it hangs from the chin and jaw rather than following them under.
const _LONG_BEARD_HANG: float = 0.25
# A full sheet is thinner over the lip than at the chin.
const _UPPER_LIFT_SHARE: float = 0.55
# How far round the mouth's edge a sheet tapers down to the skin.
const _MOUTH_TAPER_M: float = 0.006
# Stubble is the beard's footprint at a near-flush lift, drawn translucent. Every
# sheet stands at least this far off the skin.
const _STUBBLE_LIFT_M: float = 0.0022
const STUBBLE_ALPHA: float = 0.42

const _HAIR_ROUGHNESS: float = 0.8

static var _cache: Dictionary = {}


# The scalp shell for one HairStyleRegistry HAIR_* style, a retired one's
# stand-in for it — null for bald (and for a forged index, matching the
# registry's clamp). `bare_headed`: as it stands with the helmet off.
static func shared_hair(style: int, bare_headed: bool = false) -> ArrayMesh:
	var worn: int = HairStyleRegistry.worn_hair(style)
	if worn == HairStyleRegistry.HAIR_BALD or not HairStyleRegistry.is_valid_hair(worn):
		return null
	return _shared("hair_%d_%d" % [worn, int(bare_headed)],
			func() -> ArrayMesh: return _build_hair(worn, bare_headed))


# Whether a style is cut round the ears rather than over them.
static func shows_ears(style: int) -> bool:
	return HairStyleRegistry.worn_hair(style) in [HairStyleRegistry.HAIR_SHORT,
			HairStyleRegistry.HAIR_BALD, HairStyleRegistry.HAIR_BUZZ,
			HairStyleRegistry.HAIR_MULLET, HairStyleRegistry.HAIR_PONYTAIL,
			HairStyleRegistry.HAIR_BRAIDS]


# The facial shell for one FACIAL_* style on one FaceStyleRegistry.Shape, which
# fits under any face piece — null for none. `open_mouth`: cut for a mouth whose
# lips part.
static func shared_facial_hair(style: int, shape: int = FaceStyleRegistry.Shape.OVAL,
		open_mouth: bool = false) -> ArrayMesh:
	if style == HairStyleRegistry.FACIAL_NONE or not HairStyleRegistry.is_valid_facial(style):
		return null
	return _shared("facial_%d_%d_%d" % [style, shape, int(open_mouth)],
			func() -> ArrayMesh: return _build_beard(style, SkaterHeadForm.of(shape),
					SkaterFaceMesh.mouth_rect(open_mouth)))


# Hair is open sheets seen from both sides (under long hair, behind a sideburn),
# so it renders two-sided. Stubble and a buzz cut are a shadow on the skin
# rather than a volume, so they are translucent by design — like the face gear,
# a ghost fade has to rebuild them from here rather than restore alpha 1 — and
# one-sided, or the sheet's own far side doubles it wherever it turns away.
static func make_material(color_index: int, translucent: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = HairStyleRegistry.color_for(color_index)
	mat.roughness = _HAIR_ROUGHNESS
	mat.cull_mode = BaseMaterial3D.CULL_BACK if translucent else BaseMaterial3D.CULL_DISABLED
	if translucent:
		mat.albedo_color.a = STUBBLE_ALPHA
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	BodyRim.apply(mat)
	return mat


static func is_translucent(facial_style: int) -> bool:
	return facial_style == HairStyleRegistry.FACIAL_STUBBLE


static func is_scalp_translucent(hair_style: int) -> bool:
	return hair_style == HairStyleRegistry.HAIR_BUZZ


static func _shared(key: String, builder: Callable) -> ArrayMesh:
	if not _cache.has(key):
		_cache[key] = builder.call()
	return _cache[key]


# ── Builders ────────────────────────────────────────────────────────────────

static func _build_hair(style: int, loose: bool) -> ArrayMesh:
	var st := _begin()
	var stand: float = _LOOSE_CROWN_M[style] if loose else 0.0
	match style:
		HairStyleRegistry.HAIR_SHORT:
			_add_scalp(st, _SHORT, _SHORT_CROWN_M, _HUG, _NO_FLARE, stand)
		HairStyleRegistry.HAIR_MEDIUM:
			_add_scalp(st, _MEDIUM, _MEDIUM_CROWN_M, _HUG, _NO_FLARE, stand)
		HairStyleRegistry.HAIR_MULLET:
			_add_scalp(st, _MULLET, _MULLET_CROWN_M, _MULLET_HANG, _MULLET_FLARE, stand)
		HairStyleRegistry.HAIR_BUZZ:
			_add_scalp(st, _BUZZ, _BUZZ_CROWN_M, _HUG, _NO_FLARE, stand)
		HairStyleRegistry.HAIR_SHAGGY:
			_add_scalp(st, _SHAGGY, _SHAGGY_CROWN_M, _SHAGGY_HANG, _SHAGGY_FLARE, stand)
		HairStyleRegistry.HAIR_FLOW:
			_add_scalp(st, _FLOW, _FLOW_CROWN_M, _FLOW_HANG, _FLOW_FLARE, stand, _FLOW_ROW_M)
		HairStyleRegistry.HAIR_CURLY:
			_add_scalp(st, _MEDIUM, _CURLY_CROWN_M, _HUG, _NO_FLARE, stand, _SCALP_ROW_M, true)
		HairStyleRegistry.HAIR_PONYTAIL:
			_add_scalp(st, _SHORT, _SHORT_CROWN_M, _HUG, _NO_FLARE, stand)
			SkaterHairRopes.add_tail(st)
		HairStyleRegistry.HAIR_BRAIDS:
			_add_scalp(st, _SHORT, _SHORT_CROWN_M, _HUG, _NO_FLARE, stand)
			SkaterHairRopes.add_braids(st)
		HairStyleRegistry.HAIR_LOCS:
			_add_scalp(st, _MEDIUM, _MEDIUM_CROWN_M, _HUG, _NO_FLARE, stand)
			SkaterHairRopes.add_locs(st)
	return st.commit()


static func _build_beard(style: int, form: SkaterHeadForm, mouth: Rect2) -> ArrayMesh:
	match style:
		HairStyleRegistry.FACIAL_STUBBLE:
			return _build_facial(form, mouth, _BEARD, _STUBBLE_LIFT_M)
		HairStyleRegistry.FACIAL_MUSTACHE:
			return _build_facial(form, mouth, _MUSTACHE, -1.0)
		HairStyleRegistry.FACIAL_GOATEE:
			return _build_facial(form, mouth, _GOATEE, -1.0)
		HairStyleRegistry.FACIAL_BEARD:
			return _build_facial(form, mouth, _BEARD, -1.0)
		HairStyleRegistry.FACIAL_HORSESHOE:
			return _build_facial(form, mouth, _HORSESHOE, -1.0)
		HairStyleRegistry.FACIAL_LONG_BEARD:
			return _build_facial(form, mouth, _LONG_BEARD, -1.0, _LONG_BEARD_HANG)
		HairStyleRegistry.FACIAL_SOUL_PATCH:
			return _build_facial(form, mouth, _SOUL_PATCH, -1.0)
		HairStyleRegistry.FACIAL_CHIN_STRAP:
			return _build_facial(form, mouth, _CHIN_STRAP, -1.0)
		HairStyleRegistry.FACIAL_CHOPS:
			return _build_facial(form, mouth, _CHOPS, -1.0)
	return _build_facial(form, mouth, _HANDLEBAR, -1.0)


# `loose_crown` > 0 is the crown's stand with no helmet over it: the whole scalp
# above the ears rises toward it, and nothing is fitted under the shell.
static func _add_scalp(st: SurfaceTool, keys: Array[Vector3], crown: float, hang: float,
		flare: Array[Vector2], loose_crown: float, row_m: float = _SCALP_ROW_M,
		curls: bool = false) -> void:
	var form: SkaterHeadForm = SkaterHeadForm.of(SkaterHeadForm.ENVELOPE)
	var loose: bool = loose_crown > 0.0
	if loose:
		crown = loose_crown
	var hairline := PackedVector2Array()
	for deg: int in range(-180, 181):
		var th: float = deg_to_rad(float(deg))
		hairline.append(Vector2(th, _scalp_key(keys, absf(th)).x))
	var shell: PackedVector3Array = PackedVector3Array() if loose \
			else SkaterMeshBuilder.helmet_shell_triangles()
	var span := func(theta: float) -> Vector2:
		return Vector2(SkaterMeshBuilder.HEAD_RADIUS, _scalp_key(keys, absf(_wrap_pi(theta))).x)
	var lift := func(theta: float, _t: float, y: float, at: Vector3) -> float:
		var edge: float = _ramp(_hairline_distance(hairline, theta, y), 0.0, _HAIRLINE_TAPER_M)
		var own: float = lerpf(_CURLY_LIFT_M if curls else _scalp_key(keys, absf(_wrap_pi(theta))).y,
				crown, _ramp(y, _CROWN_BLEND_Y.x, _CROWN_BLEND_Y.y))
		if curls:
			own *= 1.0 - _CURL_DEPTH * _between_curls(theta, y)
		own = lerpf(_EDGE_LIFT_M, own, edge)
		return own if loose else minf(own, HairHelmetFit.room(shell, at, _out_dir(at, y)))
	var key_th := PackedFloat32Array()
	for k: Vector3 in keys:
		key_th.append_array(_mirrored(0.0, k.x))
	var kick := func(y: float) -> float: return _flare(flare, y)
	var settle := func(strip: PackedVector3Array) -> PackedVector3Array:
		return HairHelmetFit.drape(strip, hang, kick, shell)
	var relax := func(grid: Array[PackedVector3Array], bare: Array[PackedVector3Array]) -> void:
		HairHelmetFit.clear(grid, bare, shell)
	_emit_shell(st, form, -PI, PI, row_m, span, lift, key_th, PackedFloat32Array(),
			Rect2(), settle, Callable() if loose else relax)


# 0 at the middle of a curl, 1 in the gaps between them; every other row of curls
# is set half a curl round.
static func _between_curls(theta: float, y: float) -> float:
	var row: float = y / _CURL.y
	var shift: float = 0.5 if posmod(floori(row), 2) == 1 else 0.0
	var round_it: float = absf(fposmod(theta / _CURL.x + shift, 1.0) - 0.5) * 2.0
	var down_it: float = absf(fposmod(row, 1.0) - 0.5) * 2.0
	return maxf(round_it, down_it) ** 2.0


# How far (m, over the head's surface) the point at (θ, y) is from the
# hairline, sampled as (θ, height) a degree apart; held at the taper past it.
static func _hairline_distance(hairline: PackedVector2Array, theta: float, y: float) -> float:
	var across: float = maxf(SkaterHeadForm.ball_radius(y), SkaterMeshBuilder.NECK_PROFILE[0].y)
	var reach: int = ceili(rad_to_deg(_HAIRLINE_TAPER_M / across)) + 1
	var centre: int = roundi(rad_to_deg(_wrap_pi(theta))) + 180
	var best: float = _HAIRLINE_TAPER_M
	for i: int in range(centre - reach, centre + reach + 1):
		var p: Vector2 = hairline[posmod(i, hairline.size() - 1)]
		var d := Vector2(_wrap_pi(theta - p.x) * across, y - p.y)
		best = minf(best, d.length())
	return best


# `flat_lift` >= 0 replaces the outline's own lift, untapered (stubble). `hang`
# > 0 hangs the sheet (HairHelmetFit.hang_from), inside any face gear worn
# over it.
static func _build_facial(form: SkaterHeadForm, mouth: Rect2, outline: Array[Vector4],
		flat_lift: float, hang: float = 0.0) -> ArrayMesh:
	var reach: float = deg_to_rad(outline[outline.size() - 1].x)
	var centre := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)
	var span := func(theta: float) -> Vector2:
		var k: Vector4 = _facial_key(outline, absf(_wrap_pi(theta - PI)))
		return Vector2(k.y, k.z)
	var lift := func(theta: float, t: float, _y: float, at: Vector3) -> float:
		var face := Vector2(at.x - centre.x, at.y - centre.y)
		var own: float = flat_lift
		if flat_lift < 0.0:
			var a: float = absf(_wrap_pi(theta - PI))
			var side: float = _ramp(a, reach, reach * (1.0 - _EDGE_TAPER))
			var edge: float = minf(minf(_ramp(t, 0.0, _EDGE_TAPER),
					_ramp(t, 1.0, 1.0 - _EDGE_TAPER)), side)
			edge = minf(edge, _ramp(_rect_distance(mouth, face), 0.0, _MOUTH_TAPER_M))
			own = lerpf(_EDGE_LIFT_M, _facial_key(outline, a).w
					* lerpf(_UPPER_LIFT_SHARE, 1.0, t), edge)
		return maxf(own, _STUBBLE_LIFT_M)
	# Grid lines on the mouth's edges cut its hole clean.
	var cut_th := PackedFloat32Array([form.theta_for_x(mouth.position.x, mouth.get_center().y),
			form.theta_for_x(mouth.end.x, mouth.get_center().y)])
	for k: Vector4 in outline:
		cut_th.append_array(_mirrored(PI, k.x))
	var cut_y := PackedFloat32Array([mouth.position.y, mouth.end.y])
	var settle := Callable()
	if hang > 0.0:
		var shell: PackedVector3Array = SkaterMeshBuilder.helmet_shell_triangles()
		settle = func(strip: PackedVector3Array) -> PackedVector3Array:
			# Under the chin a lift stands a row off downward, past the next one.
			for i: int in range(1, strip.size()):
				strip[i].y = minf(strip[i].y, strip[i - 1].y)
			return HairHelmetFit.hang_from(strip, hang, shell)
	var st := _begin()
	_emit_shell(st, form, PI - reach, PI + reach, _FACIAL_ROW_M, span, lift, cut_th, cut_y, mouth,
			settle)
	return st.commit()


static func _begin() -> SurfaceTool:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)  # flat shading, like every part
	return st


# Samples the shell between azimuths th0 < th1. `span(θ)` gives the
# (top, bottom) heights at θ; `lift(θ, t, y, at)` the stand-off at height
# fraction t (0 top, 1 bottom), height y and unlifted surface point `at`.
# The rows are one set of
# heights shared by every strip, clamped into each strip's own span, so a
# crease's row lines up across them. `cut_th` and `cut_y` add grid lines, and
# quads whose surface centre falls in `hole` (head-local x, y) are left out.
# `settle(strip)`, if given, has the last word on each column's points, and
# `relax(grid, bare)` on the finished grid and the surface under it.
static func _emit_shell(st: SurfaceTool, form: SkaterHeadForm, th0: float, th1: float,
		row_m: float, span: Callable, lift: Callable, cut_th := PackedFloat32Array(),
		cut_y := PackedFloat32Array(), hole := Rect2(), settle := Callable(),
		relax := Callable()) -> void:
	var thetas: PackedFloat32Array = _azimuth_samples(form, th0, th1, cut_th)
	var cols: Array[Vector2] = []
	var spans: Array[Vector2] = []
	var y_hi: float = -INF
	var y_lo: float = INF
	for theta: float in thetas:
		var range_y: Vector2 = span.call(theta)
		cols.append(form.locate(theta))
		spans.append(range_y)
		y_hi = maxf(y_hi, range_y.x)
		y_lo = minf(y_lo, range_y.y)
	var heights: PackedFloat32Array = _row_heights(form, y_hi, y_lo, row_m, cut_y)
	var centre := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)
	var grid: Array[PackedVector3Array] = []
	var bare: Array[PackedVector3Array] = []
	for k: int in cols.size():
		var strip := PackedVector3Array()
		var under := PackedVector3Array()
		var top: float = spans[k].x
		var bottom: float = spans[k].y
		for h: float in heights:
			var y: float = clampf(h, bottom, top)
			var t: float = (top - y) / maxf(top - bottom, 1e-6)
			var at: Vector3 = shell_point(form, cols[k], y, 0.0)
			under.append(at)
			strip.append(shell_point(form, cols[k], y, lift.call(thetas[k], t, y, at)))
		grid.append(settle.call(strip) if settle.is_valid() else strip)
		bare.append(under)
	if relax.is_valid():
		relax.call(grid, bare)
	for k: int in grid.size() - 1:
		for i: int in heights.size() - 1:
			if hole.has_area():
				var mid: Vector3 = (bare[k][i] + bare[k + 1][i + 1]) * 0.5 - centre
				if hole.has_point(Vector2(mid.x, mid.y)):
					continue
			add_quad(st, grid[k][i], grid[k + 1][i], grid[k + 1][i + 1], grid[k][i + 1])
	# Where the bottom edge stands off the surface under it (a hanging cut, a
	# long beard), it is closed back to that surface, or a camera below sees up
	# into the shell; so are the side edges of a shell that does not wrap round.
	var last: int = heights.size() - 1
	for k: int in grid.size() - 1:
		_close(st, grid[k][last], grid[k + 1][last], bare[k + 1][last], bare[k][last])
	if th1 - th0 < TAU - 1e-4:
		for k: int in [0, grid.size() - 1]:
			for i: int in last:
				_close(st, grid[k][i], grid[k][i + 1], bare[k][i + 1], bare[k][i])


# Shared row heights from y_hi down to y_lo: every row of the head's
# facets and the neck's stations in that range, every cut, and evenly spaced
# fill between them no further apart than row_m.
static func _row_heights(form: SkaterHeadForm, y_hi: float, y_lo: float, row_m: float,
		cut_y: PackedFloat32Array) -> PackedFloat32Array:
	var marks := PackedFloat32Array([y_hi, y_lo])
	marks.append_array(form.rows)
	for station: Vector2 in SkaterMeshBuilder.NECK_PROFILE:
		marks.append(station.x)
	marks.append_array(cut_y)
	var inside := PackedFloat32Array()
	for m: float in marks:
		if m <= y_hi and m >= y_lo:
			inside.append(m)
	inside.sort()
	inside.reverse()
	var out := PackedFloat32Array()
	for i: int in inside.size() - 1:
		var gap: float = inside[i] - inside[i + 1]
		if gap < 1e-5:
			continue
		var n: int = maxi(ceili(gap / row_m), 1)
		for s: int in n:
			out.append(lerpf(inside[i], inside[i + 1], float(s) / float(n)))
	out.append(y_lo)
	return out


# Azimuths from th0 to th1: the two ends, every column edge and cut between them,
# and evenly spaced fill no further apart than _MAX_TH_STEP.
static func _azimuth_samples(form: SkaterHeadForm, th0: float, th1: float,
		cut_th: PackedFloat32Array) -> PackedFloat32Array:
	var marks := PackedFloat32Array([th0, th1])
	for turn: float in [-TAU, 0.0]:
		for edge: float in form.thetas:
			if edge + turn > th0 and edge + turn < th1:
				marks.append(edge + turn)
	for cut: float in cut_th:
		if cut > th0 and cut < th1:
			marks.append(cut)
	marks.sort()
	var out := PackedFloat32Array()
	for i: int in marks.size() - 1:
		var gap: float = marks[i + 1] - marks[i]
		if gap < 1e-4:
			continue
		var n: int = maxi(ceili(gap / _MAX_TH_STEP - 1e-4), 1)
		for s: int in n:
			out.append(lerpf(marks[i], marks[i + 1], float(s) / float(n)))
	out.append(th1)
	return out


# Distance from p to the rectangle, 0 inside it.
static func _rect_distance(rect: Rect2, p: Vector2) -> float:
	var d := Vector2(maxf(maxf(rect.position.x - p.x, p.x - rect.end.x), 0.0),
			maxf(maxf(rect.position.y - p.y, p.y - rect.end.y), 0.0))
	return d.length()


# The surface under (column sample, height) — the head's facet, or the
# neck where it stands further out — stood off it by `lift`. Helmet-local.
static func shell_point(form: SkaterHeadForm, c: Vector2, y: float, lift: float) -> Vector3:
	var centre := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)
	var on_head: Vector3 = form.surface(c, y) if y > form.rows[form.rows.size() - 1] \
			else Vector3.ZERO
	var theta: float = lerpf(form.thetas[int(c.x)], form.thetas[int(c.x) + 1], c.y)
	var dir := Vector3(sin(theta), 0.0, cos(theta))
	var across := Vector3(on_head.x, 0.0, on_head.z)
	if across.length_squared() > 1e-8:
		dir = across.normalized()
	var reach: float = maxf(across.length(), _neck_reach(dir, y))
	var surface: Vector3 = centre + dir * reach + Vector3(0.0, y, 0.0)
	return surface + _out_dir(surface, y) * lift


# The way a lift stands a surface point at height y off: radial from the head's
# centre, turning horizontal down the neck.
static func _out_dir(surface: Vector3, y: float) -> Vector3:
	var centre := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)
	var radial: Vector3 = (surface - centre).normalized()
	var across := Vector3(surface.x - centre.x, 0.0, surface.z - centre.z).normalized()
	return radial.lerp(across, _ramp(y, _NECK_BLEND_TOP_Y, _NECK_BLEND_BOTTOM_Y)).normalized()


# How far along `dir` from the head's axis the neck's surface is at height y —
# its vertex radius, so the shell clears the faceted tube everywhere. Zero above
# the neck's top, where it is inside the head.
static func _neck_reach(dir: Vector3, y: float) -> float:
	var profile: Array[Vector2] = SkaterMeshBuilder.NECK_PROFILE
	if y > profile[0].x:
		return 0.0
	var rho: float = profile[profile.size() - 1].y
	for i: int in profile.size() - 1:
		if y >= profile[i + 1].x:
			rho = lerpf(profile[i].y, profile[i + 1].y,
					(profile[i].x - y) / (profile[i].x - profile[i + 1].x))
			break
	# The neck is centred on the helmet's axis, the head ball HEAD_FORWARD_M
	# ahead of it: solve |offset + s·dir| = rho for s.
	var offset := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)
	var b: float = offset.dot(dir)
	return -b + sqrt(maxf(b * b - offset.length_squared() + rho * rho, 0.0))


# The quad from a shell edge (a, b) back to the surface under it (c, d), where
# the edge stands off that surface by more than _CLOSE_GAP_M.
static func _close(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	if maxf(a.distance_to(d), b.distance_to(c)) > _CLOSE_GAP_M:
		add_quad(st, a, b, c, d)


# A quad wound to face away from `about` (the head's centre), both its triangles lit by
# the normal of the quad as a whole (across its diagonals): a cell bent across
# a diagonal would otherwise show as two differently lit triangles.
static func add_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		about := Vector3(0.0, 0.0, -SkaterMeshBuilder.HEAD_FORWARD_M)) -> void:
	var out: Vector3 = (a + b + c + d) * 0.25 - about
	var n: Vector3 = (c - a).cross(d - b)
	if n.length_squared() < 1e-14:
		return
	n = n.normalized()
	if n.dot(out) < 0.0:
		n = -n
	add_tri(st, a, b, c, n)
	add_tri(st, a, c, d, n)


# Godot's front faces are clockwise: the face normal is (c − a) × (b − a).
# Rows clamped into a strip's span collapse at its edges; their slivers go.
static func add_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3) -> void:
	var face: Vector3 = (c - a).cross(b - a)
	if face.length_squared() < 1e-14:
		return
	if face.dot(n) < 0.0:
		var t: Vector3 = b
		b = c
		c = t
	st.set_normal(n)
	st.set_uv(Vector2.ZERO)
	st.add_vertex(a)
	st.add_vertex(b)
	st.add_vertex(c)


# (hairline height, lift) at |azimuth| `a` from dead back.
static func _scalp_key(keys: Array[Vector3], a: float) -> Vector2:
	var deg: float = rad_to_deg(a)
	for i: int in keys.size() - 1:
		if deg <= keys[i + 1].x:
			var f: float = (deg - keys[i].x) / (keys[i + 1].x - keys[i].x)
			return Vector2(lerpf(keys[i].y, keys[i + 1].y, f), lerpf(keys[i].z, keys[i + 1].z, f))
	var last: Vector3 = keys[keys.size() - 1]
	return Vector2(last.y, last.z)


static func _facial_key(keys: Array[Vector4], a: float) -> Vector4:
	var deg: float = rad_to_deg(a)
	for i: int in keys.size() - 1:
		if deg <= keys[i + 1].x:
			return keys[i].lerp(keys[i + 1], (deg - keys[i].x) / (keys[i + 1].x - keys[i].x))
	return keys[keys.size() - 1]


# Azimuths `deg` either side of `about`: a key's column on both sides, so the
# outline's corners are grid lines rather than smeared across a quad.
static func _mirrored(about: float, deg: float) -> PackedFloat32Array:
	var r: float = deg_to_rad(deg)
	return PackedFloat32Array([about - r, about + r])


static func _flare(flare: Array[Vector2], y: float) -> float:
	if flare.is_empty() or y >= flare[0].x:
		return 0.0
	for i: int in flare.size() - 1:
		if y >= flare[i + 1].x:
			return lerpf(flare[i].y, flare[i + 1].y, _ramp(y, flare[i].x, flare[i + 1].x))
	return flare[flare.size() - 1].y


# 0 at `from`, 1 at `to`, smoothstepped between; either order.
static func _ramp(x: float, from: float, to: float) -> float:
	var t: float = clampf((x - from) / (to - from), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _wrap_pi(a: float) -> float:
	return wrapf(a, -PI, PI)
