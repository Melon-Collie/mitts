class_name ReplayPenaltyTrack
extends RefCounted

# The penalty ledger as a recording holds it, and as the viewer reads it back
# at any clock. A match writes the ledger into its .mreplay as a "penalties"
# event each time it changes and each time play resumes, stamped with the game
# clock; a minor's clock runs with the game clock, so the ledger at any instant
# is the last snapshot before it, run down by the game time since.
#
# A recording made before the ledger was written has no such events and shows
# no penalties.

const KIND: String = "penalties"


static func event(ledger: PenaltyLedger, period: int, time_remaining: float) -> Dictionary:
	return {
		"kind": KIND,
		"wire": ledger.to_wire(),
		"period": period,
		"time_remaining": time_remaining,
	}


# The "penalties" events of a recording's event list ({host_ts, data} each),
# in order.
static func snapshots(events: Array[Dictionary]) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for entry: Dictionary in events:
		if (entry.data as Dictionary).get("kind", "") == KIND:
			found.append(entry)
	return found


# Fills `ledger` as it stood at `clock`, where the recorded game clock read
# `time_remaining` in `period`. Play only resumes on a snapshot, so one from an
# earlier period has had no game time run since.
static func fill(ledger: PenaltyLedger, snaps: Array[Dictionary], clock: float,
		period: int, time_remaining: float) -> void:
	var snap: Dictionary = {}
	for entry: Dictionary in snaps:
		if entry.host_ts > clock:
			break
		snap = entry.data
	ledger.from_wire(snap.get("wire", []) as Array)
	if snap.is_empty() or int(snap.get("period", -1)) != period:
		return
	ledger.tick_mirror(maxf(float(snap.get("time_remaining", 0.0)) - time_remaining, 0.0))


# The stretches of the recording a minor was being served through, as
# { from, to, team }: `team` is the side with more skaters, -1 at even
# strength. A stretch still open at the last snapshot runs to `end_ts`.
static func spans(snaps: Array[Dictionary], team_size: int, end_ts: float) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var ledger := PenaltyLedger.new()
	for i: int in snaps.size():
		ledger.from_wire((snaps[i].data as Dictionary).get("wire", []) as Array)
		var home: int = ledger.strength(0, team_size)
		var away: int = ledger.strength(1, team_size)
		if home == team_size and away == team_size:
			continue
		var to_ts: float = snaps[i + 1].host_ts if i + 1 < snaps.size() else end_ts
		var team: int = -1 if home == away else (0 if home > away else 1)
		if not found.is_empty() and found[-1].team == team and found[-1].to == snaps[i].host_ts:
			found[-1].to = to_ts
		else:
			found.append({"from": snaps[i].host_ts, "to": to_ts, "team": team})
	return found
