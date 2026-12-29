class_name CupEmblem
extends Control

# The tournament's cup: a bowl on a tiered barrel. Gold once it is won, bare
# metal until then.

# Half-widths down the cup's silhouette, as (half-width, height) shares of its
# size: the lip, the bowl, the neck, then the barrel's tiers.
const _BOWL: Array[Vector2] = [Vector2(0.30, 0.0), Vector2(0.27, 0.05), Vector2(0.25, 0.17),
	Vector2(0.17, 0.27), Vector2(0.10, 0.33), Vector2(0.10, 0.38)]
const _TIERS: Array[Rect2] = [Rect2(-0.16, 0.38, 0.32, 0.09), Rect2(-0.21, 0.48, 0.42, 0.09),
	Rect2(-0.26, 0.58, 0.52, 0.29), Rect2(-0.32, 0.88, 0.64, 0.12)]
const _BANDS: Array[float] = [0.67, 0.77]
const _SHINE_SHARE: float = 0.22
const _METAL := Color(0.38, 0.45, 0.55)

var _won: bool = false


func _init(side_px: float) -> void:
	custom_minimum_size = Vector2(side_px, side_px)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_won(won: bool) -> void:
	_won = won
	queue_redraw()


func _draw() -> void:
	var metal: Color = MenuStyle.GOLD if _won else _METAL
	var shine: Color = metal.lightened(0.35)
	var groove: Color = metal.darkened(0.35)
	draw_colored_polygon(_silhouette(1.0), metal)
	draw_colored_polygon(_silhouette(_SHINE_SHARE), shine)
	for tier: Rect2 in _TIERS:
		draw_rect(_placed(tier), metal)
		draw_rect(_placed(Rect2(tier.position.x * _SHINE_SHARE, tier.position.y,
				tier.size.x * _SHINE_SHARE, tier.size.y)), shine)
	var barrel: Rect2 = _TIERS[2]
	for band: float in _BANDS:
		draw_rect(_placed(Rect2(barrel.position.x, band, barrel.size.x, 0.012)), groove)


func _silhouette(width_share: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for point: Vector2 in _BOWL:
		points.append(_at(point * Vector2(width_share, 1.0)))
	for i: int in range(_BOWL.size() - 1, -1, -1):
		points.append(_at(_BOWL[i] * Vector2(-width_share, 1.0)))
	return points


# Shares of the size, x from the middle.
func _at(point: Vector2) -> Vector2:
	return Vector2(size.x * 0.5 + point.x * size.x, point.y * size.y)


func _placed(share: Rect2) -> Rect2:
	return Rect2(_at(share.position), share.size * size)
