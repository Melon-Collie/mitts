extends GutTest

# DropInRules: the seat somebody joining a match under way takes.

const CENTER: int = 0
const RIGHT: int = 2


func test_nobody_to_take_a_seat_from() -> void:
	assert_eq(DropInRules.pick([], 1, 0, CENTER), DropInRules.NONE)


func test_he_goes_to_the_side_with_fewer_humans() -> void:
	var seats: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 2)]
	assert_eq(DropInRules.pick(seats, 2, 1, CENTER), Vector2i(1, 0))
	assert_eq(DropInRules.pick(seats, 1, 2, CENTER), Vector2i(0, 0))


func test_the_other_side_when_his_has_no_seat() -> void:
	var seats: Array[Vector2i] = [Vector2i(0, 1)]
	assert_eq(DropInRules.pick(seats, 2, 0, CENTER), Vector2i(0, 1))


func test_his_position_if_it_is_there() -> void:
	var seats: Array[Vector2i] = [Vector2i(1, 0), Vector2i(1, 1), Vector2i(1, 2)]
	assert_eq(DropInRules.pick(seats, 1, 0, RIGHT), Vector2i(1, RIGHT))
	seats.pop_back()
	assert_eq(DropInRules.pick(seats, 1, 0, RIGHT), Vector2i(1, 0))
