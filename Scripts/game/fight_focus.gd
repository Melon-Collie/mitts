class_name FightFocus
extends RefCounted

# The middle of the fight nearest `near` among `skaters` (each fighter and the
# nearest fighter of the other team, from the replicated roles), on the ice;
# Vector3.INF with no one fighting.
static func nearest(skaters: Array[Skater], near: Vector3) -> Vector3:
	var best := Vector3.INF
	var best_d2: float = INF
	for a: Skater in skaters:
		if a.fight_role != FightRules.Role.FIGHTING:
			continue
		var partner: Skater = null
		var partner_d2: float = INF
		for b: Skater in skaters:
			if b == a or b.fight_role != FightRules.Role.FIGHTING or b.get_team_id() == a.get_team_id():
				continue
			var d2: float = a.global_position.distance_squared_to(b.global_position)
			if d2 < partner_d2:
				partner_d2 = d2
				partner = b
		if partner == null:
			continue
		var mid: Vector3 = (a.global_position + partner.global_position) * 0.5
		mid.y = 0.0
		var d: float = mid.distance_squared_to(Vector3(near.x, 0.0, near.z))
		if d < best_d2:
			best_d2 = d
			best = mid
	return best
