class_name PressBody
extends RefCounted

# One body of a pressed pair as the tick found it: everything PressRules.press
# reads of either of the two. Filled in place, never kept across ticks.

var position: Vector3 = Vector3.ZERO
var velocity: Vector3 = Vector3.ZERO
var radius: float = 0.0
var weight: float = 1.0
var cfg: SkaterMovementRules.MovementConfig = null
var thrust: float = 0.0
var hold_decel: float = 0.0
var facing: Vector2 = Vector2(0.0, -1.0)
# As the wire carries it (WorldStateCodec.quantize_move_intent).
var intent: Vector2 = Vector2.ZERO
var braking: bool = false
var planted: bool = false
var posture: int = SkaterMovementRules.Posture.UPRIGHT
var stagger: float = 0.0


# Edge to edge (m), negative while they overlap.
func gap_to(other: PressBody) -> float:
	return Vector2(other.position.x - position.x, other.position.z - position.z).length() \
			- radius - other.radius


func is_committed() -> bool:
	return posture == SkaterMovementRules.Posture.COMMIT
