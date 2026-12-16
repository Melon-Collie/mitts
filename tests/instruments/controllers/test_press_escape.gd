extends GutTest

# How a man gets out of a press: two real controllers in contact at a standstill
# (PressHarness), the defender behind the forward, the forward skating off
# across the push or away along it. Prints how long the bodies stay touching,
# how far apart they end, and how far the forward got against the same start
# with nobody on him. Asserts nothing.

const RUN_S: float = 2.0
const DT: float = PressHarness.DT
# Bodies further apart than this (edge to edge, m) have parted: past the
# resolver's slack and any press's reach.
const PARTED_M: float = 0.05


func _spec(man: String, defender: String) -> PressHarness.Spec:
	var s := PressHarness.Spec.new()
	s.man_does(man)
	s.attacker = defender
	return s


func _gap(r: PressHarness.Result, i: int, radii: float) -> float:
	var d: Vector3 = r.man_at[i] - r.attacker_at[i]
	return Vector2(d.x, d.z).length() - radii


func _travel(r: PressHarness.Result, i: int) -> float:
	var d: Vector3 = r.man_at[i] - r.man_at[0]
	return Vector2(d.x, d.z).length()


func test_print_the_escape_table() -> void:
	var rows: Array[String] = [
		"| forward | defender | parted for good at (s) | touching (s of 2) | gap 0.5 s (m) | gap 1 s (m) | gap 2 s (m) | forward went 1 s (m) | of a free start |",
		"|---|---|---|---|---|---|---|---|---|",
	]
	# The forward's escape, then what the defender does about it.
	var escapes: Array[String] = ["along turns", "away turns", "along",
			"commit along turns", "commit away turns"]
	var defenders: Array = [
		["stands, not engaged", "still"],
		["set (Ctrl + Space)", "commit brake still"],
		["pushes straight on (Ctrl)", "skate commit"],
		["chases him (Ctrl)", "skate commit chase"],
		["chases him, not engaged", "skate chase"],
	]
	var second: int = int(1.0 / DT) - 1
	var half: int = int(0.5 / DT) - 1
	for escape: String in escapes:
		var free: float = 0.0
		for d: Array in defenders:
			var h := PressHarness.new(self)
			var r: PressHarness.Result = h.run(_spec(escape, d[1]), RUN_S)
			var radii: float = h.man.skater.collision_radius() \
					+ h.attacker.skater.collision_radius()
			var last: int = r.man_at.size() - 1
			var touching: int = 0
			var parted_at: int = 0
			for i: int in r.man_at.size():
				if _gap(r, i, radii) <= PARTED_M:
					touching += 1
					parted_at = i + 1
			var went: float = _travel(r, second)
			if d[1] == "still":
				free = went
			rows.append("| %s | %s | %s | %.2f | %.2f | %.2f | %.2f | %.2f | %.0f%% |" % [
					escape, d[0],
					"never" if parted_at > last else "%.2f" % (parted_at * DT),
					touching * DT, _gap(r, half, radii), _gap(r, second, radii),
					_gap(r, last, radii), went, 100.0 * went / maxf(free, 0.001)])
	gut.p("\n" + "\n".join(rows))
	assert_true(true)
