class_name DefensiveArrow
extends Node3D

# A small point out of the local player's ring, toward where he belongs while
# his team defends. It draws back under the ring and fades as he closes, and is
# gone once he is there, so where exactly he stands stays his own read.

# Within this of the spot he is playing it, and nothing shows.
const NEAR_M: float = 1.5
# From here out it is at its full size: a couple of seconds of skating.
const FAR_M: float = 9.0
const _ALPHA_MAX: float = 0.8
# How far the tip stands out of the ring, just showing and at its full size.
const _TIP_NEAR_M: float = 0.10
const _TIP_FAR_M: float = 0.30
const _HALF_W: float = 0.14
# Where a chord this wide meets the ring's outer edge, so the ring is its base.
const _BASE_M: float = 0.427
# How fast it turns to a new job and comes up or away, as rates a second.
const _TURN_RATE: float = 9.0
const _FADE_RATE: float = 6.0
# () -> Skater: the local player's, null while he has none to guide.
var _local_skater: Callable = Callable()
# () -> Vector3: where he belongs, INF for nowhere in particular.
var _spot: Callable = Callable()
var _color_mat: StandardMaterial3D = null
var _shown: float = 0.0
var _heading: float = 0.0


func setup(local_skater: Callable, spot: Callable) -> void:
	_local_skater = local_skater
	_spot = spot


func _init() -> void:
	# Placed at render rate from an interpolated pose.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	visible = false
	_color_mat = IceDecal.material(Color.WHITE)
	add_child(IceDecal.node(_point_mesh(), _color_mat, IceDecal.ICE_Y))


# How much of the point a player this far from his spot is shown, 0..1.
static func strength(distance_m: float) -> float:
	return smoothstep(NEAR_M, FAR_M, distance_m)


func _process(delta: float) -> void:
	# Whoever guides him is the session's, and this node is the scene's.
	if not _local_skater.is_valid() or not _spot.is_valid():
		queue_free()
		return
	var skater: Skater = _local_skater.call() as Skater
	if skater == null:
		visible = false
		_shown = 0.0
		return
	var spot: Vector3 = _spot.call()
	var at: Vector3 = skater.render_transform().origin
	var want: float = 0.0
	if spot.is_finite():
		var to_spot := Vector2(spot.x - at.x, spot.z - at.z)
		want = strength(to_spot.length())
		if want > 0.0:
			var heading: float = atan2(-to_spot.x, -to_spot.y)
			_heading = heading if _shown <= 0.01 else lerp_angle(
					_heading, heading, 1.0 - exp(-_TURN_RATE * delta))
	_shown = lerpf(_shown, want, 1.0 - exp(-_FADE_RATE * delta))
	visible = _shown > 0.01
	if visible:
		_place(at)


func _place(at: Vector3) -> void:
	var tip_m: float = lerpf(_TIP_NEAR_M, _TIP_FAR_M, _shown) \
			+ SkaterHUDCoordinator.RING_OUTER_R - _BASE_M
	var turn := Basis(Vector3.UP, _heading)
	global_transform = Transform3D(turn.scaled_local(Vector3(1.0, 1.0, tip_m)),
			Vector3(at.x, 0.0, at.z) + turn * Vector3(0.0, 0.0, -_BASE_M))
	# Solid before it is long: a faint sliver is lost on white ice.
	_color_mat.albedo_color = Color(PlayerPrefs.ring_color_self, _ALPHA_MAX * minf(_shown * 1.6, 1.0))


# Its base on the origin and its tip a metre along -Z, scaled to length.
static func _point_mesh() -> ArrayMesh:
	return IceDecal.mesh(PackedVector3Array([
		Vector3(-_HALF_W, 0.0, 0.0), Vector3(_HALF_W, 0.0, 0.0), Vector3(0.0, 0.0, -1.0),
	]), PackedInt32Array([0, 1, 2]))
