class_name ResurfacerDoor
extends Node3D

# The double door in the end boards the ice crew drives through: two leaves of
# board and glass, each hung on a post at its outer edge, swinging out of the
# rink into the bay behind. HockeyRink leaves the opening out of its boards
# and glass and stands this in it.
#
# Mesh only. The rink's analytic boundary runs straight across the doorway, so
# to the puck and the skaters this is wall whether it stands open or shut.

const POST_WIDTH_M: float = 0.1
const _FRAME_M: float = 0.04
const _FRAME_PROUD_M: float = 0.004
const _OPEN_RAD: float = PI * 0.5

const _COLOR_STEEL := Color(0.30, 0.32, 0.36)
const _COLOR_HARDWARE := Color(0.18, 0.19, 0.22)

var _hinges: Array[Node3D] = []
# +1 for the leaf whose hinge is at the door's low-x edge, -1 for the other.
var _hinge_sides := PackedFloat32Array()


# `center` is the doorway's middle on the boards' centreline at ice level, and
# `outward` the unit direction out of the rink there. Heights are the boards'
# own: the kickplate's top, the white board's top, the cap rail's top and the
# glass's top.
func build(center: Vector3, outward: Vector3, width: float, wall_thickness: float,
		kick_top: float, board_top: float, rail_top: float, glass_top: float,
		kick_mat: Material, board_mat: Material, cap_mat: Material,
		glass_color: Color) -> void:
	position = center
	# Local +Z is out of the rink, so local +X runs along the boards.
	basis = Basis.looking_at(-outward, Vector3.UP)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = _COLOR_STEEL
	steel.roughness = 0.5
	var hardware := StandardMaterial3D.new()
	hardware.albedo_color = _COLOR_HARDWARE
	hardware.roughness = 0.6
	var glass := StandardMaterial3D.new()
	glass.albedo_color = glass_color
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.roughness = 0.05

	var leaf_w: float = width * 0.5
	for side: float in [1.0, -1.0]:
		var edge_x: float = -side * leaf_w
		# The post the leaf hangs on, and the stanchion that carries its glass.
		_box(self, Vector3(POST_WIDTH_M, rail_top, wall_thickness + 0.06),
				Vector3(edge_x - side * POST_WIDTH_M * 0.5, rail_top * 0.5, 0.0), steel)
		_box(self, Vector3(POST_WIDTH_M * 0.6, glass_top - rail_top, 0.09),
				Vector3(edge_x - side * POST_WIDTH_M * 0.5,
						(glass_top + rail_top) * 0.5, 0.0), steel)
		var hinge := Node3D.new()
		hinge.position = Vector3(edge_x, 0.0, 0.0)
		# The leaf is built along the hinge's +X; the far leaf is the near one
		# turned half round.
		hinge.rotation.y = 0.0 if side > 0.0 else PI
		add_child(hinge)
		_hinges.append(hinge)
		_hinge_sides.append(side)
		_build_leaf(hinge, leaf_w, wall_thickness, kick_top, board_top, rail_top,
				glass_top, kick_mat, board_mat, cap_mat, glass, steel, hardware)
	set_open(0.0)


# 0 is shut, 1 swung square out of the rink.
func set_open(share: float) -> void:
	var swing: float = _OPEN_RAD * smoothstep(0.0, 1.0, share)
	for i: int in _hinges.size():
		var side: float = _hinge_sides[i]
		# Local +Z is out of the rink: the near leaf turns its +X toward it
		# with a negative yaw, the far leaf (already half round) with a positive.
		_hinges[i].rotation.y = (0.0 if side > 0.0 else PI) - side * swing


func _build_leaf(hinge: Node3D, leaf_w: float, thickness: float,
		kick_top: float, board_top: float, rail_top: float, glass_top: float,
		kick_mat: Material, board_mat: Material, cap_mat: Material,
		glass: Material, steel: Material, hardware: Material) -> void:
	var mid: float = leaf_w * 0.5
	_box(hinge, Vector3(leaf_w, kick_top, thickness + 0.02),
			Vector3(mid, kick_top * 0.5, 0.0), kick_mat)
	_box(hinge, Vector3(leaf_w, board_top - kick_top, thickness),
			Vector3(mid, (board_top + kick_top) * 0.5, 0.0), board_mat)
	_box(hinge, Vector3(leaf_w, rail_top - board_top, thickness + 0.02),
			Vector3(mid, (rail_top + board_top) * 0.5, 0.0), cap_mat)
	_box(hinge, Vector3(leaf_w - _FRAME_M, glass_top - rail_top, 0.05),
			Vector3(mid, (glass_top + rail_top) * 0.5, 0.0), glass)
	# The glass's frame at the meeting edge and along its top.
	_box(hinge, Vector3(_FRAME_M, glass_top - rail_top, 0.07),
			Vector3(leaf_w - _FRAME_M * 0.5, (glass_top + rail_top) * 0.5, 0.0), steel)
	_box(hinge, Vector3(leaf_w, _FRAME_M, 0.07),
			Vector3(mid, glass_top - _FRAME_M * 0.5, 0.0), steel)
	# A frame round the white board on both faces, so a shut door reads as one.
	var face: float = thickness + _FRAME_PROUD_M * 2.0
	var panel_h: float = board_top - kick_top
	var panel_y: float = (board_top + kick_top) * 0.5
	for x: float in [_FRAME_M * 0.5, leaf_w - _FRAME_M * 0.5]:
		_box(hinge, Vector3(_FRAME_M, panel_h, face), Vector3(x, panel_y, 0.0), steel)
	for y: float in [kick_top + _FRAME_M * 0.5, board_top - _FRAME_M * 0.5]:
		_box(hinge, Vector3(leaf_w, _FRAME_M, face), Vector3(mid, y, 0.0), steel)
	for y_share: float in [0.25, 0.75]:
		_box(hinge, Vector3(0.14, 0.06, face + 0.01),
				Vector3(0.07, kick_top + panel_h * y_share, 0.0), hardware)
	# The drop bolt's handle by the meeting edge.
	_box(hinge, Vector3(0.05, panel_h * 0.5, face + 0.01),
			Vector3(leaf_w - 0.16, panel_y, 0.0), hardware)


func _box(parent: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var inst := MeshInstance3D.new()
	inst.mesh = box
	inst.position = at
	inst.material_override = mat
	parent.add_child(inst)
