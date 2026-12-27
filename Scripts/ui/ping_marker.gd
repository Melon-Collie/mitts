class_name PingMarker
extends Node3D

# What a smart ping points at, drawn flat on the ice for the pinger's team: a
# ring that rides a skater or the puck, and a line to it from whoever has to do
# something about it. Built from code, self-animating, self-freeing. The words
# are the pinger's PingCallout; this is the "who".

const _RING_SEGMENTS: int = 48
# Clear of a skater's slot ring and nameplate.
const _TARGET_INNER_R: float = 0.97
const _TARGET_OUTER_R: float = 1.07
const _FADE_S: float = 0.6
const _DROP_S: float = 0.22
const _DROP_FROM_SCALE: float = 2.4
const _PULSE_HZ: float = 1.6
const _PULSE_SCALE_MAX: float = 1.10
const _LINK_HALF_W: float = 0.035
const _LINK_ALPHA: float = 0.75
# The line starts and ends clear of both bodies, and is not drawn at all
# between two things this close.
const _LINK_SOURCE_GAP_M: float = 0.9
const _LINK_MIN_M: float = 0.8
# A held marker is a ping not sent yet: fainter than one that was, and still.
const _HELD_ALPHA: float = 0.8

var _follow: Node3D = null
var _source: Node3D = null
var _hold_s: float = 0.0
var _age: float = 0.0
var _held: bool = false

var _ring_root: Node3D = null
var _link: Node3D = null
var _accent_mat: StandardMaterial3D = null
var _rim_mat: StandardMaterial3D = null
var _link_mat: StandardMaterial3D = null
var _link_rim_mat: StandardMaterial3D = null


# A ring that rides `follow` (a skater or the puck) until it fades or `follow`
# leaves the tree. The line comes from `source`, null for none.
static func on_node(follow: Node3D, source: Node3D, hold_s: float) -> PingMarker:
	var marker := PingMarker.new()
	marker._follow = follow
	marker._build(source, hold_s)
	return marker


# A marker with no life of its own. Its owner aims it every frame it is shown
# (aim_at_node) and frees it.
static func held() -> PingMarker:
	var marker := PingMarker.new()
	marker._held = true
	marker._build(null, INF)
	return marker


func aim_at_node(node: Node3D) -> void:
	_follow = node
	_animate()


func _build(source: Node3D, hold_s: float) -> void:
	# Placed at render rate from interpolated poses.
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_source = source if source != _follow else null
	_hold_s = hold_s
	_accent_mat = IceDecal.material(PingCallout.ACCENT)
	_rim_mat = IceDecal.material(MenuStyle.HUD_ICE)

	_ring_root = Node3D.new()
	add_child(_ring_root)
	_ring_root.add_child(IceDecal.node(
			_annulus_mesh(_TARGET_INNER_R - IceDecal.RIM_M, _TARGET_OUTER_R + IceDecal.RIM_M), _rim_mat, IceDecal.RIM_Y))
	_ring_root.add_child(IceDecal.node(_annulus_mesh(_TARGET_INNER_R, _TARGET_OUTER_R), _accent_mat, IceDecal.ICE_Y))
	if _source != null:
		_link_mat = IceDecal.material(PingCallout.ACCENT)
		_link_rim_mat = IceDecal.material(MenuStyle.HUD_ICE)
		_link = Node3D.new()
		_link.add_child(IceDecal.node(
				_strip_mesh(_LINK_HALF_W + IceDecal.RIM_M * 0.5), _link_rim_mat, IceDecal.RIM_Y))
		_link.add_child(IceDecal.node(_strip_mesh(_LINK_HALF_W), _link_mat, IceDecal.ICE_Y))
		add_child(_link)


func _ready() -> void:
	_animate()


func _process(delta: float) -> void:
	if _held:
		return
	_age += delta
	if _age >= _hold_s + _FADE_S or NetworkManager.is_replay_mode() \
			or not is_instance_valid(_follow):
		queue_free()
		return
	_animate()


func _animate() -> void:
	if is_instance_valid(_follow):
		var at: Vector3 = IceDecal.ground_of(_follow)
		global_position = Vector3(at.x, 0.0, at.z)
	if _held:
		_accent_mat.albedo_color.a = _HELD_ALPHA
		_rim_mat.albedo_color.a = MenuStyle.HUD_OPACITY * _HELD_ALPHA
		return
	var fade: float = 1.0 - clampf((_age - _hold_s) / _FADE_S, 0.0, 1.0)
	var drop_t: float = clampf(_age / _DROP_S, 0.0, 1.0)
	var eased: float = 1.0 - (1.0 - drop_t) * (1.0 - drop_t)
	var pulse: float = lerpf(1.0, _PULSE_SCALE_MAX,
			0.5 + 0.5 * sin((_age - _DROP_S) * TAU * _PULSE_HZ))
	var s: float = lerpf(_DROP_FROM_SCALE, 1.0, eased) if drop_t < 1.0 else pulse
	_ring_root.scale = Vector3(s, 1.0, s)
	_accent_mat.albedo_color.a = eased * fade
	_rim_mat.albedo_color.a = MenuStyle.HUD_OPACITY * eased * fade
	if _link != null:
		_place_link(eased * fade)


# From just off whoever is told to the ring's edge, stretched along local -Z.
func _place_link(alpha: float) -> void:
	if not is_instance_valid(_source):
		_link.visible = false
		return
	var from: Vector3 = IceDecal.ground_of(_source)
	var to: Vector3 = global_position
	var span := Vector3(to.x - from.x, 0.0, to.z - from.z)
	var length: float = span.length() - _LINK_SOURCE_GAP_M - _TARGET_OUTER_R
	_link.visible = length >= _LINK_MIN_M
	if not _link.visible:
		return
	var dir: Vector3 = span.normalized()
	var start: Vector3 = Vector3(from.x, 0.0, from.z) + dir * _LINK_SOURCE_GAP_M
	_link.global_transform = Transform3D(
			Basis.looking_at(dir, Vector3.UP).scaled_local(Vector3(1.0, 1.0, length)), start)
	_link_mat.albedo_color.a = _LINK_ALPHA * alpha
	_link_rim_mat.albedo_color.a = _LINK_ALPHA * MenuStyle.HUD_OPACITY * alpha


# Flat annulus in the local XZ plane.
static func _annulus_mesh(inner_r: float, outer_r: float) -> ArrayMesh:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	for i: int in _RING_SEGMENTS:
		var a0: float = TAU * float(i) / float(_RING_SEGMENTS)
		var a1: float = TAU * float(i + 1) / float(_RING_SEGMENTS)
		var base: int = verts.size()
		verts.append(Vector3(cos(a0) * inner_r, 0.0, sin(a0) * inner_r))
		verts.append(Vector3(cos(a0) * outer_r, 0.0, sin(a0) * outer_r))
		verts.append(Vector3(cos(a1) * outer_r, 0.0, sin(a1) * outer_r))
		verts.append(Vector3(cos(a1) * inner_r, 0.0, sin(a1) * inner_r))
		indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	return IceDecal.mesh(verts, indices)


# A unit-long strip from the origin along -Z, `half_w` to each side.
static func _strip_mesh(half_w: float) -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(-half_w, 0.0, 0.0), Vector3(half_w, 0.0, 0.0),
		Vector3(half_w, 0.0, -1.0), Vector3(-half_w, 0.0, -1.0),
	])
	return IceDecal.mesh(verts, PackedInt32Array([0, 1, 2, 0, 2, 3]))
