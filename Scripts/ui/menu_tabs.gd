class_name MenuTabs
extends PanelContainer

# The tab strip under a PlayerBanner. The tab that is up is filled with the
# club's colors; the screen decides which one that is.

signal picked(index: int)

var _tabs: Array[SideMenuRow] = []


func _init(titles: Array[String], tab_px: float) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	# The first tab's lettering starts where the banner's does.
	style.content_margin_left = PlayerBanner.SIDE_PX - SideMenuRow.LEFT_PX
	add_theme_stylebox_override(&"panel", style)
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override(&"separation", 0)
	add_child(bar)
	for title: String in titles:
		var tab := SideMenuRow.new(title, SideMenuRow.Rank.MAIN)
		tab.custom_minimum_size.x = tab_px
		tab.add_theme_stylebox_override(&"focus", MenuStyle.focus_ring_box())
		tab.pressed.connect(picked.emit.bind(_tabs.size()))
		_tabs.append(tab)
		bar.add_child(tab)


func button(index: int) -> SideMenuRow:
	return _tabs[index]


func select(index: int) -> void:
	for i: int in _tabs.size():
		_tabs[i].set_lit(i == index)


func set_club(club: int) -> void:
	for tab: SideMenuRow in _tabs:
		tab.set_club(club)
