class_name TeamStrategyView
extends RefCounted

# Read-only team-strategy surface the AI role behaviors consume during dispatch.
# Implemented by TeamBrain (the live node, read directly when no frozen view
# exists, e.g. unit tests) and TeamBrainView (the frozen per-batch copy the
# dispatch normally reads). RoleContext.team_brain holds one of these. The
# defaults below are the "no strategy" neutral of an unwired context.

func get_slot(_peer_id: int) -> int:
	return AIRoleSlots.Slot.NONE

func strong_x() -> float:
	return 1.0

func carrier_lane() -> int:
	return 0

func assigned_threat(_peer_id: int) -> int:
	return -1

func position_of(_peer_id: int) -> int:
	return 0

func is_one_timer_ready(_peer_id: int) -> bool:
	return false

func ping_move_target(_peer_id: int) -> Vector3:
	return Vector3.INF

func ping_shoot(_peer_id: int) -> bool:
	return false

func ping_dump(_peer_id: int) -> bool:
	return false

func ping_pass_target(_peer_id: int) -> int:
	return -1

# Team-scoped (not per-peer): at most one bot is under a GET_PUCK retrieval order
# at a time, so the view freezes the ordered peer as a scalar rather than a dict.
func ping_chase_peer() -> int:
	return -1

# The 5v5 role the brain has picked to own the puck, a carrier coming at our net
# at pace first (AIRoleSlots.carrier_owner): a zone role in DZONE, BACK_STRONG or
# BACK_MID in TRANS_DEFENSE. NONE: the area that holds the puck owns it
# (AIZoneCoverage.pressure_slot), or BACK_STRONG does (AIRoleSlots.owns_back_line_carrier).
func pressure_slot_override() -> int:
	return AIRoleSlots.Slot.NONE

# Whether this skater has the net front in 5v5 D-zone coverage
# (AIZoneHybrid.net_keeper).
func has_the_net(_peer_id: int) -> bool:
	return false

func get_team_size() -> int:
	return GameRules.DEFAULT_TEAM_SIZE

# The systems the team plays.
func tactics() -> AITeamTactics:
	return AITeamTactics.standard

# Whether the team's own neutral-zone shape is on (AINeutralZoneShape.stands).
func nz_shape_stands() -> bool:
	return false

# The AIZoneCoverage.Shape the D-zone coverage is in: the wedge a man down, else
# the team's system.
func coverage_shape() -> int:
	if man_down():
		return AIZoneCoverage.Shape.WEDGE
	return AIZoneCoverage.Shape.BOX if tactics().d_zone == AITeamTactics.DZone.BOX_PLUS_ONE \
			else AIZoneCoverage.Shape.HYBRID

# Whether we have fewer skaters on the ice than they do.
func man_down() -> bool:
	return false

# Whether we have more skaters on the ice than they do.
func man_up() -> bool:
	return false

# Whether the match calls icing (the NHL rule set).
func icing_enforced() -> bool:
	return false

# Whether a keeper's cover is whistled for a faceoff (GameRules.whistles_a_cover).
func covers_whistled() -> bool:
	return false

# Whether we have the numbers on their defence: their own rush read of our
# attack (AIRushRead from their side) has them short.
func numbers_up() -> bool:
	return false

# The dot of a faceoff nobody has won yet (AIDrawRead), Vector2.INF with none.
func live_draw_dot() -> Vector2:
	return Vector2.INF

func get_threat_shoot_base_by_opp() -> Dictionary[int, float]:
	return {}

# Inert transition read (Mode.NONE, no attackers) for an unwired context.
# Shared across every instance, so it must never be mutated.
static var _inert_rush_read := AIRushRead.new()

func get_rush_read() -> AIRushRead:
	return _inert_rush_read
