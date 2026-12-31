extends GutTest

# DropInRules: the seat somebody joining a match under way takes.

const CENTER: int = 0
const RIGHT: int = 2


func test_nobody_to_take_a_seat_from() -> void:
	assert_eq(DropInRules.pick([], 1, CENTER), DropInRules.NONE)


func test_the_other_side_when_his_has_no_seat() -> void:
	var seats: Array[Vector2i] = [Vector2i(0, 1)]
	assert_eq(DropInRules.pick(seats, 1, CENTER), Vector2i(0, 1))


func test_his_position_if_it_is_there() -> void:
	var seats: Array[Vector2i] = [Vector2i(0, RIGHT), Vector2i(1, 0), Vector2i(1, 1),
			Vector2i(1, 2)]
	assert_eq(DropInRules.pick(seats, 1, RIGHT), Vector2i(1, RIGHT))
	seats.pop_back()
	assert_eq(DropInRules.pick(seats, 1, RIGHT), Vector2i(1, 0))


func test_a_party_goes_where_all_of_it_fits() -> void:
	assert_eq(DropInRules.side_for_party(3, [2, 3], [0, 0], 0, 3), 1, "fewer humans at home or not")
	assert_eq(DropInRules.side_for_party(2, [2, 3], [0, 0], 0, 3), 0)
	assert_eq(DropInRules.side_for_party(4, [2, 3], [0, 0], 0, 3), -1)


func test_a_friend_goes_where_the_others_are() -> void:
	assert_eq(DropInRules.side_for_party(3, [1, 3], [2, 0], 2, 0), 0)
	assert_eq(DropInRules.side_for_party(3, [0, 3], [2, 0], 2, 0), -1)
