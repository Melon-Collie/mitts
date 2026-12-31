extends GutTest

# PositionPopup: a bot's seat is on offer, and is waited for once picked.

const BOT: int = NetworkManager.BOT_ID_BASE


class Rosters extends PositionPopup:
	var bots: Array[Vector2i] = [Vector2i(0, 1)]

	func _seat_at(team_id: int, slot: int) -> LobbySeat:
		var seat := LobbySeat.new()
		seat.can_take = true
		if Vector2i(team_id, slot) in bots:
			seat.kind = LobbySeat.Kind.BOT
			seat.player_name = "Rusty"
		return seat


var _popup: Rosters = null


func before_each() -> void:
	_popup = Rosters.new()
	add_child_autofree(_popup)
	watch_signals(_popup)


func _note() -> String:
	return (_popup.get("_note") as Label).text


func test_picking_a_bots_seat_waits_for_it() -> void:
	_popup.call("_on_seat_pressed", 1, 0)
	assert_signal_emitted_with_parameters(_popup, "seat_picked", [0, 1])
	assert_true(_popup.is_waiting())
	assert_eq(_note(), tr(&"POSITION_WAITING") % "Rusty")


func test_picking_it_again_takes_it_back() -> void:
	for _press: int in 2:
		_popup.call("_on_seat_pressed", 1, 0)
	assert_signal_emit_count(_popup, "seat_picked", 2, "the host has to know")
	assert_false(_popup.is_waiting())


func test_an_empty_seat_is_not_waited_for() -> void:
	_popup.call("_on_seat_pressed", 0, 1)
	assert_signal_emitted_with_parameters(_popup, "seat_picked", [1, 0])
	assert_false(_popup.is_waiting())


func test_the_wait_is_over_once_no_bot_has_the_seat() -> void:
	_popup.call("_on_seat_pressed", 1, 0)
	_popup.bots.clear()
	_popup.refresh()
	assert_false(_popup.is_waiting())
	assert_eq(_note(), tr(&"POSITION_NOTE"))
