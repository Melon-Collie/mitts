extends GutTest

# The host uploads the match's shot log; a player who does not share gameplay
# stats has no shot in it.

const OPTED_OUT: int = 7
const SHARING: int = 9


func _shot(peer: int) -> ShotEvent:
	var e := ShotEvent.new()
	e.shooter_peer = peer
	return e


func test_a_withheld_shot_is_left_out_not_anonymized() -> void:
	var events: Array[ShotEvent] = [_shot(OPTED_OUT), _shot(SHARING), _shot(OPTED_OUT)]
	var rows: Array = CareerStatsReporter.shot_event_rows(events, "game",
			func(peer: int) -> int: return peer * 1000, 3,
			func(peer: int) -> bool: return peer != OPTED_OUT)
	assert_eq(rows.size(), 1)
	assert_eq((rows[0] as Dictionary)["steam_id"], SHARING * 1000)
