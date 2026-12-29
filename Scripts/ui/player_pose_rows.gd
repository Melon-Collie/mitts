class_name PlayerPoseRows
extends RefCounted

# The player screen's pose picks (FigurePoses): the one struck in the opening
# lineup and the one struck among the three stars, each listing what the player
# may pick (CosmeticUnlocks). Reaching a row shows its pose on the case figure.

enum Moment { LINEUP, STAR }

const _LABEL_KEYS: Array[StringName] = [&"PLAYER_POSE_LINEUP_LABEL", &"PLAYER_POSE_STAR_LABEL"]

var _btns: Array[OptionButton] = []
var _ids: Array[Array] = [[], []]
var _on_show: Callable = Callable()
var _picked: Array[int] = [FigurePoses.DEFAULT_LINEUP, FigurePoses.DEFAULT_STAR]


# `on_pick` takes a Moment and a pose, `on_show` a pose.
func _init(page: VBoxContainer, on_pick: Callable, on_show: Callable) -> void:
	_on_show = on_show
	for moment: int in Moment.size():
		var show_it: Callable = _show.bind(moment)
		var btn: OptionButton = PlayerRowKit.option_button(
				PlayerRowKit.row(page, TrophyCopy.t(_LABEL_KEYS[moment]), false, show_it),
				func(i: int) -> void:
					on_pick.call(moment, _ids[moment][i])
					_show(moment))
		btn.focus_entered.connect(show_it)
		btn.mouse_entered.connect(show_it)
		_btns.append(btn)


func reload(earned: Array[String]) -> void:
	var open: Array[int] = CosmeticUnlocks.available(CosmeticUnlocks.POSE, earned)
	for moment: int in Moment.size():
		_btns[moment].clear()
		_ids[moment].clear()
		for pose: int in open:
			if moment == Moment.LINEUP and not FigurePoses.LINEUP.has(pose):
				continue
			_btns[moment].add_item(TrophyCopy.t(FigurePoses.NAME_KEYS[pose]), pose)
			_ids[moment].append(pose)


func select(lineup: int, star: int) -> void:
	_picked = [lineup, star]
	for moment: int in Moment.size():
		_btns[moment].select(maxi(_ids[moment].find(_picked[moment]), 0))


func _show(moment: int) -> void:
	_on_show.call(_picked[moment])
