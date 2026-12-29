class_name HudPenalties
extends Node

# Penalties as every peer sees them: a strip under the scorebug with the
# manpower and the minor nearest its end (or the call still to come), and a
# banner for the moments a player has to read — the referee's arm going up
# and the minor it becomes, each naming the man and the foul, his own time in
# the box, and a penalty shot being taken.

# Under the icing race's band, so a race and a delayed call can show at once.
const _BANNER_TOP: float = 336.0
# From the seat in the box the play is across the middle of the screen, where
# the banner otherwise sits; the band above it is clear of the far boards.
const _BOX_BANNER_TOP: float = 96.0
const _BANNER_HEIGHT: float = 94.0
# A delayed call can stand for as long as the fouled team keeps the puck, and
# the banner sits over the play: it announces a call or a minor, then leaves
# it to the strip.
const _ANNOUNCE_HOLD_S: float = 3.0
const _ANNOUNCE_FADE_S: float = 0.6

var _strip_wrap: Control = null
var _strip_label: Label = null
var _banner_root: Control = null
var _title_label: Label = null
var _detail_label: Label = null

var _ledger: PenaltyLedger = null
var _team_size: int = GameRules.DEFAULT_TEAM_SIZE
var _local_peer_id: int = -1
var _local_team_id: int = -1
var _shooter_name: String = ""
# The clock second on screen, so the text is rebuilt once a second, not a frame.
var _shown_second: int = -1
var _peer_name: Callable = Callable()
# Peer id -> the PenaltyLedger.State his entry was last announced in, so a call
# gets one banner and the minor it becomes gets another.
var _announced: Dictionary[int, int] = {}
var _banner_fade: Tween = null


func build(scale_root: Control) -> void:
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = MenuStyle.BROADCAST_BG
	strip_style.set_corner_radius_all(4)
	strip_style.set_content_margin(SIDE_LEFT, 10)
	strip_style.set_content_margin(SIDE_RIGHT, 10)
	strip_style.set_content_margin(SIDE_TOP, 3)
	strip_style.set_content_margin(SIDE_BOTTOM, 3)
	var strip := PanelContainer.new()
	strip.add_theme_stylebox_override("panel", strip_style)
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_strip_label = HudChrome.lbl("", 15, MenuStyle.GOLD)
	strip.add_child(_strip_label)
	_strip_wrap = MenuStyle.wrap_drop_shadow(strip, Vector2(4, 4))
	_strip_wrap.visible = false
	scale_root.add_child(_strip_wrap)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_TOP_WIDE)
	root.offset_top = _BANNER_TOP
	root.offset_bottom = _BANNER_TOP + _BANNER_HEIGHT
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_root = root
	scale_root.add_child(root)

	var centering := CenterContainer.new()
	centering.set_anchors_preset(Control.PRESET_FULL_RECT)
	centering.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(centering)

	var style := StyleBoxFlat.new()
	style.bg_color = MenuStyle.BROADCAST_BG
	style.set_corner_radius_all(4)
	style.anti_aliasing = false
	style.set_content_margin(SIDE_LEFT, 24)
	style.set_content_margin(SIDE_RIGHT, 24)
	style.set_content_margin(SIDE_TOP, 8)
	style.set_content_margin(SIDE_BOTTOM, 8)
	style.set_border_width_all(2)
	style.border_color = MenuStyle.GOLD
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", style)
	centering.add_child(MenuStyle.wrap_drop_shadow(panel, Vector2(4, 4)))

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)
	_title_label = HudChrome.lbl("", 26, MenuStyle.GOLD)
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_title_label)
	_detail_label = HudChrome.lbl("", 15, MenuStyle.BROADCAST_CREAM)
	_detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_detail_label)
	root.visible = false


# GameManager.penalties_changed. `strip_top_left` is where the strip sits, just
# under the scorebug. `local_team_id` is -1 for a spectator; `shooter_name` is
# who is taking the penalty shot on, if one is; `peer_name` is peer id -> name.
func show_ledger(ledger: PenaltyLedger, team_size: int, local_peer_id: int,
		local_team_id: int, strip_top_left: Vector2, shooter_name: String = "",
		peer_name: Callable = Callable()) -> void:
	_peer_name = peer_name
	_ledger = ledger
	_team_size = team_size
	_local_peer_id = local_peer_id
	_local_team_id = local_team_id
	_shooter_name = shooter_name
	_strip_wrap.position = strip_top_left
	_shown_second = -1
	_refresh()


# The banner's title, "" while it is down.
func banner_title() -> String:
	return _title_label.text if _banner_root.visible else ""


# The strip's text, "" while it is down.
func strip_text() -> String:
	return _strip_label.text if _strip_wrap.visible else ""


func _process(_delta: float) -> void:
	if _ledger == null or _ledger.is_empty():
		return
	if _clock_second() != _shown_second:
		_refresh()


# The second the soonest-ending clock on screen reads; -1 with none running.
func _clock_second() -> int:
	var soonest: float = _soonest_remaining()
	return int(ceil(soonest)) if soonest >= 0.0 else -1


func _soonest_remaining() -> float:
	var home: float = _ledger.soonest_remaining(0)
	var away: float = _ledger.soonest_remaining(1)
	if home < 0.0:
		return away
	if away < 0.0:
		return home
	return minf(home, away)


func _refresh() -> void:
	_shown_second = _clock_second() if _ledger != null else -1
	_refresh_strip()
	_refresh_banner()


func _refresh_strip() -> void:
	var soonest: float = _soonest_remaining() if _ledger != null else -1.0
	var delayed: bool = soonest < 0.0 and _ledger != null and _ledger.has_pending()
	_strip_wrap.visible = soonest >= 0.0 or delayed
	if delayed:
		_strip_label.text = tr(&"PENALTY_DELAYED_TITLE")
		_strip_label.add_theme_color_override("font_color", MenuStyle.GOLD)
	if soonest < 0.0:
		return
	var home: int = _ledger.strength(0, _team_size)
	var away: int = _ledger.strength(1, _team_size)
	_strip_label.text = "%s   %s" % [
			tr(&"PENALTY_STRENGTH") % [maxi(home, away), mini(home, away)],
			HudChrome.format_clock(soonest)]
	# The clock belongs to the team with the extra man; gold at even strength.
	_strip_label.add_theme_color_override("font_color", MenuStyle.GOLD if home == away
			else HudChrome.team_ink(0 if home > away else 1))


func _refresh_banner() -> void:
	var boxed: bool = _ledger != null and _ledger.shooter_peer_id() == -1 \
			and _ledger.is_boxed(_local_peer_id)
	_banner_root.offset_top = _BOX_BANNER_TOP if boxed else _BANNER_TOP
	_banner_root.offset_bottom = _banner_root.offset_top + _BANNER_HEIGHT
	var fresh: PenaltyLedger.Entry = _take_unannounced()
	if _ledger != null and _ledger.shooter_peer_id() != -1:
		_title_label.text = tr(&"PENALTY_SHOT_TITLE")
		_detail_label.text = _shooter_name
		_hold_banner(true)
	elif boxed:
		_title_label.text = tr(&"PENALTY_BOX_TITLE")
		var remaining: float = _ledger.remaining_for(_local_peer_id)
		var foul: String = tr(PenaltyRules.name_key(_ledger.foul_of(_local_peer_id)))
		_detail_label.text = tr(&"PENALTY_BOX_LINE") % [foul, HudChrome.format_clock(remaining)]
		_hold_banner(true)
	elif fresh != null:
		_title_label.text = tr(&"PENALTY_DELAYED_TITLE") \
				if fresh.state == PenaltyLedger.State.PENDING else _minor_title(fresh.remaining)
		_detail_label.text = _call_line(fresh)
		_hold_banner(true)
		_banner_fade = create_tween()
		_banner_fade.tween_interval(_ANNOUNCE_HOLD_S)
		_banner_fade.tween_property(_banner_root, "modulate:a", 0.0, _ANNOUNCE_FADE_S)
		_banner_fade.tween_callback(_banner_root.hide)
	elif _banner_fade == null or not _banner_fade.is_valid():
		_hold_banner(false)


# The newest entry not yet announced in the state it stands in, with every
# entry marked announced; null when there is nothing new. A penalty shot's
# entry has its own banner.
func _take_unannounced() -> PenaltyLedger.Entry:
	if _ledger == null or _ledger.is_empty():
		_announced.clear()
		return null
	for peer_id: int in _announced.keys():
		if not _ledger.names(peer_id):
			_announced.erase(peer_id)
	var fresh: PenaltyLedger.Entry = null
	for entry: PenaltyLedger.Entry in _ledger.entries:
		# Serving and queued are one announcement: he has been sent off.
		var stage: int = PenaltyLedger.State.PENDING \
				if entry.state == PenaltyLedger.State.PENDING else PenaltyLedger.State.SERVING
		if _announced.get(entry.peer_id, -1) == stage:
			continue
		_announced[entry.peer_id] = stage
		if entry.state != PenaltyLedger.State.SHOT:
			fresh = entry
	return fresh


# "30 SECOND MINOR", or in minutes where it is a whole number of them.
func _minor_title(minor_s: float) -> String:
	var seconds: int = roundi(minor_s)
	if seconds >= 60 and seconds % 60 == 0:
		@warning_ignore("integer_division")
		return tr(&"PENALTY_MINOR_MINUTES") % (seconds / 60)
	return tr(&"PENALTY_MINOR_SECONDS") % seconds


# "JENKINS FOR BOARDING"; the foul alone where the man has no name to give.
func _call_line(entry: PenaltyLedger.Entry) -> String:
	var foul: String = tr(PenaltyRules.name_key(entry.foul))
	var who: String = _peer_name.call(entry.peer_id) if _peer_name.is_valid() else ""
	return foul if who.is_empty() else tr(&"PENALTY_CALL_LINE") % [who, foul]


# Up at full strength, or down, with any fade under way ended.
func _hold_banner(shown: bool) -> void:
	if _banner_fade != null and _banner_fade.is_valid():
		_banner_fade.kill()
	_banner_fade = null
	_banner_root.modulate.a = 1.0
	_banner_root.visible = shown
