class_name CrestBanner
extends ClubBanner

# A club's band as a broadcast shows a side: its crest running off the right edge.

const _OFF_EDGE: float = 0.3

var crest: ClubCrest = null

var _crest_px: float = 0.0


func _init(crest_px: float, stripe_px: float) -> void:
	_crest_px = crest_px
	super(stripe_px)


func _build_mark() -> void:
	crest = ClubCrest.new(_crest_px)
	crest.anchor_left = 1.0
	crest.anchor_right = 1.0
	crest.anchor_top = 0.5
	crest.anchor_bottom = 0.5
	crest.offset_left = -_crest_px * (1.0 - _OFF_EDGE)
	crest.offset_right = _crest_px * _OFF_EDGE
	crest.offset_top = -_crest_px * 0.5
	crest.offset_bottom = _crest_px * 0.5
	add_child(crest)


func set_club(club: int) -> void:
	super(club)
	crest.set_club(club)
