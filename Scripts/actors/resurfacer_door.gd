class_name ResurfacerDoor
extends Node3D

# The double door in the end boards the ice crew drives through: two leaves of
# board and glass, each hung at its outer edge, swinging out of the rink into
# the bay behind. HockeyRink leaves the opening out of its boards and glass and
# stands this in it. Shut, a leaf is the wall it interrupts (the boards' own
# three bands and one pane of the rink's glass) with the frame and hardware of
# the gates painted on the boards.
#
# Mesh only. The rink's analytic boundary runs straight across the doorway, so
# to the puck and the skaters this is wall whether it stands open or shut.

const _FRAME_M: float = 0.035
const _FRAME_PROUD_M: float = 0.0012
# A cut end of the wall or of a leaf is closed by a block this long, set this
# far inside the faces of the band it closes.
const _END_CAP_M: float = 0.02
const _END_CAP_INSET_M: float = 0.001
const _OPEN_RAD: float = PI * 0.5

const _COLOR_FRAME := Color(0.32, 0.34, 0.38)
const _COLOR_HARDWARE := Color(0.20, 0.21, 0.24)

var _hinges: Array[Node3D] = []
# +1 for the leaf whose hinge is at the door's low-x edge, -1 for the other.
var _hinge_sides := PackedFloat32Array()


# `center` is the doorway's middle on the boards' centreline at ice level, and
# `outward` the unit direction out of the rink there. A leaf is the meshes of
# its kickplate, white board, cap rail and pane, in that order, running along
# +X from its hinge: `leaf_rink_behind` has the rink on its -Z and hangs at the
# doorway's -X edge, `leaf_rink_ahead` on its +Z, at the other. `band_mats` are
# those four bands' materials. `band_depths` and `band_tops` are the first
# three's thickness through the wall and top edge.
func build(center: Vector3, outward: Vector3, width: float,
		leaf_rink_behind: Array[ArrayMesh], leaf_rink_ahead: Array[ArrayMesh],
		band_mats: Array[Material], band_depths: PackedFloat32Array,
		band_tops: PackedFloat32Array) -> void:
	position = center
	# Local +Z is out of the rink, so local +X runs along the boards.
	basis = Basis.looking_at(-outward, Vector3.UP)
	# Unshaded, as the painted gates are: the ceiling rig grazes these faces.
	var frame := StandardMaterial3D.new()
	frame.albedo_color = _COLOR_FRAME
	frame.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var hardware := StandardMaterial3D.new()
	hardware.albedo_color = _COLOR_HARDWARE
	hardware.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED

	var leaf_w: float = width * 0.5
	for side: float in [1.0, -1.0]:
		var edge_x: float = -side * leaf_w
		# The wall's cut end, which shows when the leaf has swung away.
		_end_cap(self, edge_x - side * _END_CAP_M * 0.5, band_mats, band_depths, band_tops)
		var hinge := Node3D.new()
		hinge.position = Vector3(edge_x, 0.0, 0.0)
		# The far leaf is built as the near one is and turned half round.
		hinge.rotation.y = 0.0 if side > 0.0 else PI
		add_child(hinge)
		_hinges.append(hinge)
		_hinge_sides.append(side)
		var bands: Array[ArrayMesh] = leaf_rink_behind if side > 0.0 else leaf_rink_ahead
		for i: int in bands.size():
			var inst := MeshInstance3D.new()
			inst.mesh = bands[i]
			inst.material_override = band_mats[i]
			hinge.add_child(inst)
		for x: float in [_END_CAP_M * 0.5, leaf_w - _END_CAP_M * 0.5]:
			_end_cap(hinge, x, band_mats, band_depths, band_tops)
		_build_hardware(hinge, leaf_w, band_depths[1], band_tops[0], band_tops[1],
				frame, hardware)
	set_open(0.0)


# 0 is shut, 1 swung square out of the rink.
func set_open(share: float) -> void:
	var swing: float = _OPEN_RAD * smoothstep(0.0, 1.0, share)
	for i: int in _hinges.size():
		var side: float = _hinge_sides[i]
		# Local +Z is out of the rink: the near leaf turns its +X toward it
		# with a negative yaw, the far leaf (already half round) with a positive.
		_hinges[i].rotation.y = (0.0 if side > 0.0 else PI) - side * swing


# The frame round the white board and the hardware on it, on both faces.
func _build_hardware(hinge: Node3D, leaf_w: float, thickness: float,
		kick_top: float, board_top: float, frame: Material, hardware: Material) -> void:
	var mid: float = leaf_w * 0.5
	var face: float = thickness + _FRAME_PROUD_M * 2.0
	var panel_h: float = board_top - kick_top
	var panel_y: float = (board_top + kick_top) * 0.5
	for x: float in [_FRAME_M * 0.5, leaf_w - _FRAME_M * 0.5]:
		_box(hinge, Vector3(_FRAME_M, panel_h, face), Vector3(x, panel_y, 0.0), frame)
	for y: float in [kick_top + _FRAME_M * 0.5, board_top - _FRAME_M * 0.5]:
		_box(hinge, Vector3(leaf_w, _FRAME_M, face), Vector3(mid, y, 0.0), frame)
	var proud: float = face + _FRAME_PROUD_M * 2.0
	for y_share: float in [0.22, 0.74]:
		_box(hinge, Vector3(0.18, 0.05, proud),
				Vector3(0.09, board_top - panel_h * y_share, 0.0), hardware)
	# The drop bolt's handle by the meeting edge.
	_box(hinge, Vector3(0.045, panel_h * 0.5, proud),
			Vector3(leaf_w - 0.16, panel_y, 0.0), hardware)


# Closes the kickplate, the board and the cap rail at a cut end, centred on `x`.
func _end_cap(parent: Node3D, x: float, band_mats: Array[Material],
		band_depths: PackedFloat32Array, band_tops: PackedFloat32Array) -> void:
	var bottom: float = 0.0
	for i: int in band_tops.size():
		_box(parent, Vector3(_END_CAP_M, band_tops[i] - bottom,
						band_depths[i] - _END_CAP_INSET_M * 2.0),
				Vector3(x, (band_tops[i] + bottom) * 0.5, 0.0), band_mats[i])
		bottom = band_tops[i]


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = box
	inst.position = at
	inst.material_override = mat
	parent.add_child(inst)
