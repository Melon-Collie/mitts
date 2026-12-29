extends GutTest

# Puck.board_impact_speed is the puck's speed square into the boards at the
# contact it reports: what tells a puck driven into the glass from one rimmed
# along it at the same pace.

const DT: float = preload("res://Scripts/game/constants.gd").TICK_DURATION
const PACE: float = 25.0

var _puck: Puck = null
var _hits: int = 0
# Puck.contact_speed as the boards' signal was heard.
var _heard_at: float = 0.0


func before_each() -> void:
	_puck = (load("res://Scenes/Puck.tscn") as PackedScene).instantiate() as Puck
	add_child_autofree(_puck)
	_puck.set_physics_process(false)
	_puck.set_process(false)
	_puck.set_server_mode(true)
	_puck.set_goalie_provider(func() -> Array: return [])
	_hits = 0
	_puck.puck_hit_boards.connect(func() -> void:
		_hits += 1
		_heard_at = _puck.contact_speed)


# Sends the puck from beside the east boards at `angle_deg` off square to them
# and returns the impact speed of the contact it reports.
func _impact_at(angle_deg: float) -> float:
	var a: float = deg_to_rad(angle_deg)
	_puck.set_puck_position(Vector3(GameRules.INNER_HALF_WIDTH - 0.9,
			GameRules.PUCK_COLLISION_HALF_HEIGHT, 0.0))
	_puck.set_puck_velocity(Vector3(cos(a), 0.0, sin(a)) * PACE)
	for _i: int in 90:
		_puck._physics_process(DT)
		_puck.drain_contact_events()
		if _hits > 0:
			return _puck.board_impact_speed
	return -1.0


func test_a_square_hit_carries_its_whole_pace_into_the_boards() -> void:
	var impact: float = _impact_at(0.0)
	assert_gt(_hits, 0, "the control: it reached the boards")
	assert_between(impact, PACE * 0.9, PACE)


func test_a_rim_carries_only_its_share_square_to_them() -> void:
	var impact: float = _impact_at(80.0)
	assert_gt(_hits, 0, "the control: it reached the boards")
	assert_between(impact, 0.0, PACE * cos(deg_to_rad(80.0)) * 1.05)
	assert_lt(impact, BoardCheckVFX.PUCK_RATTLE_MIN_M_S, "a rim at a shot's pace shakes no pane")


func test_the_contact_reports_the_pace_the_puck_met_the_boards_at() -> void:
	# A hard square hit dies on the boards, so its pace after the bounce would
	# make its thud the quietest.
	for angle: float in [0.0, 80.0]:
		_hits = 0
		_impact_at(angle)
		assert_between(_heard_at, PACE * 0.95, PACE, "%d° off square" % angle)
		assert_lt(_puck.linear_velocity.length(), _heard_at)
