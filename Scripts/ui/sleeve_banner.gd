class_name SleeveBanner
extends ClubBanner

# A club's band as a menu wears it: the stripes off its sleeve at the right.

var sleeve: SleeveStripes = null


func _init(stripes: SleeveStripes, stripe_px: float) -> void:
	sleeve = stripes
	super(stripe_px)


func _build_mark() -> void:
	sleeve.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	sleeve.offset_left = -sleeve.reach_px()
	add_child(sleeve)


func set_club(club: int) -> void:
	super(club)
	sleeve.set_club(club)
