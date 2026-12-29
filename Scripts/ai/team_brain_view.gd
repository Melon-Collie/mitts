class_name TeamBrainView
extends TeamStrategyView

# Frozen copy of a TeamBrain's outputs, refilled (never reallocated) by
# TeamBrain.build_view on the AI worker right after the brain tick and before
# the agents decide, so no mutex is needed (see Scripts/ai/CLAUDE.md → "The
# agents do not read the live brain").
#
# Storage is public so TeamBrain.build_view can fill it directly; consumers read
# through the TeamStrategyView interface methods below.

var strong_x_val: float = 1.0
# Shared with the brain, which never writes it after the match starts.
var tactics_ref: AITeamTactics = AITeamTactics.standard
var nz_shape_stands_val: bool = false
var carrier_lane_val: int = 0
var team_size_val: int = GameRules.DEFAULT_TEAM_SIZE
var icing_enforced_val: bool = false
var man_down_val: bool = false
var man_up_val: bool = false
var covers_whistled_val: bool = false
var numbers_up_val: bool = false
var live_draw_dot_val: Vector2 = Vector2.INF
var ping_chase_peer_val: int = -1
var pressure_slot_override_val: int = AIRoleSlots.Slot.NONE
var net_keeper_val: int = -1
var slot_by_peer: Dictionary[int, int] = {}
var assigned_threat_by_peer: Dictionary[int, int] = {}
var position_by_peer: Dictionary[int, int] = {}
var one_timer_ready_by_peer: Dictionary[int, bool] = {}
var ping_move_by_peer: Dictionary[int, Vector3] = {}
var ping_shoot_by_peer: Dictionary[int, bool] = {}
var ping_dump_by_peer: Dictionary[int, bool] = {}
var ping_pass_by_peer: Dictionary[int, int] = {}
var threat_shoot_base: Dictionary[int, float] = {}
# Refilled in place via AIRushRead.copy_from.
var rush: AIRushRead = AIRushRead.new()


func freeze_from(brain: TeamBrain) -> void:
	tactics_ref = brain.tactics()
	nz_shape_stands_val = brain.nz_shape_stands()
	strong_x_val = brain._strong_x
	carrier_lane_val = brain._carrier_lane
	team_size_val = brain.team_size
	icing_enforced_val = brain.icing_enforced()
	man_down_val = brain._edge < 0
	man_up_val = brain._edge > 0
	covers_whistled_val = brain.covers_whistled()
	numbers_up_val = brain.numbers_up()
	live_draw_dot_val = brain.live_draw_dot()
	pressure_slot_override_val = brain._pressure_slot_override
	net_keeper_val = brain._hybrid.net_keeper
	slot_by_peer.assign(brain.slot_assignments)
	assigned_threat_by_peer.assign(brain.threat_assignments)
	position_by_peer.assign(brain._position_by_peer)
	one_timer_ready_by_peer.assign(brain._one_timer_ready_by_peer)
	threat_shoot_base.assign(brain.threat_shoot_base_by_opp)
	rush.copy_from(brain.rush_read)
	brain.orders.freeze_into(self, brain)


func tactics() -> AITeamTactics:
	return tactics_ref


func nz_shape_stands() -> bool:
	return nz_shape_stands_val


func get_slot(peer_id: int) -> int:
	return slot_by_peer.get(peer_id, AIRoleSlots.Slot.NONE)


func strong_x() -> float:
	return strong_x_val


func carrier_lane() -> int:
	return carrier_lane_val


func assigned_threat(peer_id: int) -> int:
	return assigned_threat_by_peer.get(peer_id, -1)


func position_of(peer_id: int) -> int:
	return position_by_peer.get(peer_id, 0)


func is_one_timer_ready(peer_id: int) -> bool:
	return one_timer_ready_by_peer.get(peer_id, false)


func ping_move_target(peer_id: int) -> Vector3:
	return ping_move_by_peer.get(peer_id, Vector3.INF)


func ping_shoot(peer_id: int) -> bool:
	return ping_shoot_by_peer.get(peer_id, false)


func ping_dump(peer_id: int) -> bool:
	return ping_dump_by_peer.get(peer_id, false)


func ping_pass_target(peer_id: int) -> int:
	return ping_pass_by_peer.get(peer_id, -1)


func ping_chase_peer() -> int:
	return ping_chase_peer_val


func pressure_slot_override() -> int:
	return pressure_slot_override_val


func has_the_net(peer_id: int) -> bool:
	return peer_id == net_keeper_val


func get_team_size() -> int:
	return team_size_val


func icing_enforced() -> bool:
	return icing_enforced_val


func man_down() -> bool:
	return man_down_val


func man_up() -> bool:
	return man_up_val


func covers_whistled() -> bool:
	return covers_whistled_val


func numbers_up() -> bool:
	return numbers_up_val


func live_draw_dot() -> Vector2:
	return live_draw_dot_val


func get_threat_shoot_base_by_opp() -> Dictionary[int, float]:
	return threat_shoot_base


func get_rush_read() -> AIRushRead:
	return rush
