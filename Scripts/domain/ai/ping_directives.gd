class_name AIPingDirectives
extends RefCounted

# Live smart-ping directives for one team's bots — the host-side "obey the
# ping" bookkeeping, owned by TeamBrain and never networked. Consumed two ways:
#
#   - Slot / threat overrides (apply_overrides), applied by TeamBrain after each
#     slot election and ahead of the threat partition, so a directive rides the
#     role architecture instead of bypassing it.
#   - Per-bot queries (chase_peer / shoot_ping_for / dump_ping_for /
#     pass_target_for), frozen into TeamBrainView and read every dispatch through
#     RoleContext, so obedience is frame-tight while the directive lives.
#
# One live directive per pinger — a fresh ping replaces that player's previous
# order. Time is an internal clock advanced by TeamBrain.tick's delta (never
# wall clock), so the class stays deterministic.

class Directive:
	extends RefCounted
	var type: int = PingRules.Type.IM_OPEN
	var pinger_peer: int = -1
	var target_peer: int = -1
	# Who it is addressed to (PingRules.choose_addressee), a human as readily as a
	# bot; -1 when it speaks to nobody in particular.
	var obeyer_peer: int = -1
	# SWITCH: the men the pinger and the teammate had when it was called, -1 for
	# none.
	var pinger_man: int = -1
	var mate_man: int = -1
	var issued_at: float = 0.0
	var expires_at: float = 0.0


# pinger_peer -> Directive (plain Dictionary; values read via typed for-loops)
var _by_pinger: Dictionary = {}
var _clock: float = 0.0


# Advance the internal clock and drop expired directives. TeamBrain.tick calls
# it before its rate-limit gate, so expiry runs in host time, not brain ticks.
func advance(delta: float) -> void:
	_clock += delta
	if _by_pinger.is_empty():
		return
	for pinger: int in _by_pinger.keys():
		if _by_pinger[pinger].expires_at <= _clock:
			_by_pinger.erase(pinger)


func add(type: int, pinger_peer: int, target_peer: int, obeyer_peer: int,
		duration_s: float, pinger_man: int = -1, mate_man: int = -1) -> void:
	var d := Directive.new()
	d.type = type
	d.pinger_peer = pinger_peer
	d.target_peer = target_peer
	d.obeyer_peer = obeyer_peer
	d.pinger_man = pinger_man
	d.mate_man = mate_man
	d.issued_at = _clock
	d.expires_at = _clock + duration_s
	_by_pinger[pinger_peer] = d


func clear() -> void:
	_by_pinger.clear()


# Ends the orders a change of carrier settles, so none outlives what it asked
# for; true when any ended. It reads the CHANGE, not who holds the puck now:
# the brain's carrier is a debounced belief that can trail the ping, and an
# order must survive the belief catching up to the play it was given in.
#   prev_carrier / now_carrier — the carrier before and after, -1 when loose
func on_carrier_changed(prev_carrier: int, now_carrier: int, our_team: int,
		team_id_by_peer: Dictionary) -> bool:
	if _by_pinger.is_empty():
		return false
	var now_ours: bool = now_carrier != -1 \
			and team_id_by_peer.get(now_carrier, -1) == our_team
	var now_theirs: bool = now_carrier != -1 and not now_ours
	var any_ended: bool = false
	for pinger: int in _by_pinger.keys():
		var d: Directive = _by_pinger[pinger]
		if _settled_by(d, prev_carrier, now_carrier, now_ours, now_theirs):
			_by_pinger.erase(pinger)
			any_ended = true
	return any_ended


func _settled_by(d: Directive, prev_carrier: int, now_carrier: int,
		now_ours: bool, now_theirs: bool) -> bool:
	match d.type:
		PingRules.Type.PASS_TO_ME, PingRules.Type.IM_OPEN:
			return now_carrier == d.pinger_peer
		PingRules.Type.SHOOT, PingRules.Type.DUMP_IN, PingRules.Type.GET_OUT:
			return prev_carrier == d.target_peer
		PingRules.Type.GET_PUCK:
			return now_carrier != -1
		PingRules.Type.GET_OPEN:
			# A loose puck keeps it: that is our pass on its way to him.
			return now_theirs or now_carrier == d.obeyer_peer
		PingRules.Type.DEFEND, PingRules.Type.COVER_HIM, PingRules.Type.CLAIM_HIM, \
		PingRules.Type.SWITCH, PingRules.Type.HELP:
			return now_ours
		PingRules.Type.PRESSURE_CARRIER:
			return prev_carrier == d.target_peer or now_ours
		PingRules.Type.GET_BACK:
			return d.obeyer_peer != -1 and now_carrier == d.obeyer_peer
	return false


func is_empty() -> bool:
	return _by_pinger.is_empty()


# Force-slots the bodies under an order, after the slot election. Mutates the
# brain's live dictionaries in place: `slots` (peer → role) and `pins` (peer → the
# man an order gives him). `on_puck` is our body on their puck and `relief` the
# one who takes that over when an order sends him elsewhere, -1 for none; returns
# who is on it afterwards. The current carrier is never overridden: he is playing
# the puck.
func apply_overrides(slots: Dictionary, pins: Dictionary, carrier_peer_id: int,
		on_puck: int = -1, relief: int = -1) -> int:
	if _by_pinger.is_empty():
		return on_puck
	for d: Directive in _by_pinger.values():
		if d.type == PingRules.Type.SWITCH:
			on_puck = _give_man(slots, pins, d.pinger_peer, d.mate_man, carrier_peer_id,
					on_puck, relief)
			on_puck = _give_man(slots, pins, d.obeyer_peer, d.pinger_man, carrier_peer_id,
					on_puck, relief)
			continue
		var obeyer: int = d.obeyer_peer
		if obeyer == -1 or obeyer == carrier_peer_id:
			continue
		match d.type:
			PingRules.Type.COVER_HIM, PingRules.Type.CLAIM_HIM:
				on_puck = _give_man(slots, pins, obeyer, d.target_peer, carrier_peer_id,
						on_puck, relief)
			PingRules.Type.DEFEND:
				slots[obeyer] = AIRoleSlots.Slot.MARK
			PingRules.Type.PRESSURE_CARRIER:
				slots[obeyer] = AIRoleSlots.Slot.PRESSURE
			PingRules.Type.GET_OPEN:
				slots[obeyer] = AIRoleSlots.Slot.FINISHER
			PingRules.Type.HELP:
				slots[obeyer] = AIRoleSlots.Slot.SUPPORT if slots.get(carrier_peer_id,
						AIRoleSlots.Slot.NONE) == AIRoleSlots.Slot.CARRIER \
						else AIRoleSlots.Slot.PRESSURE
	return on_puck


# Hands `man` to `pid`. A man on the puck is had by the body on the puck, so the
# two trade roles; a body who leaves the puck for a man trades with `relief`.
static func _give_man(slots: Dictionary, pins: Dictionary, pid: int, man: int,
		carrier_peer_id: int, on_puck: int, relief: int) -> int:
	if pid == -1 or man == -1 or not slots.has(pid):
		return on_puck
	if man == carrier_peer_id:
		if on_puck == -1:
			slots[pid] = AIRoleSlots.Slot.PRESSURE
		else:
			_trade(slots, pid, on_puck)
		return pid
	if pid == on_puck and relief != -1:
		_trade(slots, pid, relief)
		on_puck = relief
	slots[pid] = AIRoleSlots.Slot.MARK
	pins[pid] = man
	return on_puck


static func _trade(slots: Dictionary, a: int, b: int) -> void:
	var was: int = slots.get(a, AIRoleSlots.Slot.NONE)
	slots[a] = slots.get(b, AIRoleSlots.Slot.NONE)
	slots[b] = was


# Whether a live GET_BACK reaches `peer_id`: his own, or one to the whole team
# from somebody else.
func is_called_back(peer_id: int) -> bool:
	if _by_pinger.is_empty():
		return false
	for d: Directive in _by_pinger.values():
		if d.type == PingRules.Type.GET_BACK and (d.obeyer_peer == peer_id
				or (d.target_peer == -1 and d.pinger_peer != peer_id)):
			return true
	return false


# Whether a live order moves `peer_id` himself.
func is_under_order(peer_id: int) -> bool:
	for d: Directive in _by_pinger.values():
		if d.obeyer_peer == peer_id \
				or (d.type == PingRules.Type.SWITCH and d.pinger_peer == peer_id):
			return true
	return false


# Whether the whole team has been called back: nobody forechecks meanwhile.
func team_called_back() -> bool:
	if _by_pinger.is_empty():
		return false
	for d: Directive in _by_pinger.values():
		if d.type == PingRules.Type.GET_BACK and d.target_peer == -1:
			return true
	return false


# The bot ordered to retrieve a loose puck (GET_PUCK), -1 when none. Overrides
# the natural chase election AND the race-lost decline — an order is an order.
func chase_peer() -> int:
	if _by_pinger.is_empty():
		return -1
	for d: Directive in _by_pinger.values():
		if d.type == PingRules.Type.GET_PUCK and d.obeyer_peer != -1:
			return d.obeyer_peer
	return -1


# True while a SHOOT ping is live on this bot (it was carrying when pinged).
func shoot_ping_for(peer_id: int) -> bool:
	if _by_pinger.is_empty():
		return false
	for d: Directive in _by_pinger.values():
		if d.type == PingRules.Type.SHOOT and d.target_peer == peer_id:
			return true
	return false


# True while a DUMP_IN / GET_OUT ping is live on this bot.
func dump_ping_for(peer_id: int) -> bool:
	if _by_pinger.is_empty():
		return false
	for d: Directive in _by_pinger.values():
		if (d.type == PingRules.Type.DUMP_IN or d.type == PingRules.Type.GET_OUT) \
				and d.target_peer == peer_id:
			return true
	return false


# The teammate a live PASS_TO_ME / IM_OPEN ping asks the carrying bot to
# feed, -1 when none. `carrier_peer_id` is the bot asking; its own ping never
# matches. The most recent call wins.
func pass_target_for(carrier_peer_id: int) -> int:
	if _by_pinger.is_empty():
		return -1
	var newest: Directive = null
	for d: Directive in _by_pinger.values():
		if (d.type == PingRules.Type.PASS_TO_ME or d.type == PingRules.Type.IM_OPEN) \
				and d.pinger_peer != carrier_peer_id \
				and (newest == null or d.issued_at > newest.issued_at):
			newest = d
	return newest.pinger_peer if newest != null else -1
