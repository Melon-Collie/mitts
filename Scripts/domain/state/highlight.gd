class_name Highlight extends RefCounted
## One play worth showing again: a save, a hit or a goal, and the stretch of the
## game that shows it. HighlightRules says which plays are, and ranks them. The
## host records a save or a hit as a `highlight` replay event (to_event); a goal
## has its own event, and is made one by whoever builds a reel.

enum Type { SAVE, HIT, GOAL }

## The replay event's kind.
const EVENT_KIND: String = "highlight"
## By Type: a play's type in its event, and at the front of its GIF's name.
const TYPE_KEY: Array[String] = ["save", "hit", "goal"]

var type: Type = Type.SAVE
## Host time of the save, the contact or the goal.
var ts: float = 0.0
## The stretch that shows it, in host time (HighlightRules.frame).
var from_ts: float = 0.0
var to_ts: float = 0.0
## Whose highlight it is: the goalie's side, the hitter's, the scorer's.
var team_id: int = -1
## The hitter or the scorer; -1 for a save, whose goalie is `team_id`'s.
var by_peer: int = -1
## The shooter stopped, or the man hit.
var on_peer: int = -1
## A save's shot, priced at its release (ShotEvent.xg).
var xg: float = 0.0
## A hit's impact force (HitRules' scale), and whether it took him off his feet.
var force: float = 0.0
var down: bool = false


static func save(at: float, goalie_team: int, shooter_peer: int, p_xg: float) -> Highlight:
	var h := Highlight.new()
	h.type = Type.SAVE
	h.ts = at
	h.team_id = goalie_team
	h.on_peer = shooter_peer
	h.xg = p_xg
	HighlightRules.frame(h)
	return h


static func hit(at: float, hitter_team: int, hitter_peer: int, victim_peer: int,
		p_force: float, p_down: bool) -> Highlight:
	var h := Highlight.new()
	h.type = Type.HIT
	h.ts = at
	h.team_id = hitter_team
	h.by_peer = hitter_peer
	h.on_peer = victim_peer
	h.force = p_force
	h.down = p_down
	HighlightRules.frame(h)
	return h


static func goal(at: float, scoring_team: int, scorer_peer: int = -1) -> Highlight:
	var h := Highlight.new()
	h.type = Type.GOAL
	h.ts = at
	h.team_id = scoring_team
	h.by_peer = scorer_peer
	HighlightRules.frame(h)
	return h


## What its replay event carries beyond the kind and place every event has.
## `recorded_at` is the event's own stamp, which a hit's trails (HighlightSpotter).
func to_event(recorded_at: float) -> Dictionary:
	var event: Dictionary = {
		"type": TYPE_KEY[type],
		"team": team_id,
		"on_peer_id": on_peer,
		"seconds_ago": snappedf(recorded_at - ts, 0.001),
	}
	if type == Type.SAVE:
		event["xg"] = snappedf(xg, 0.001)
	else:
		event["by_peer_id"] = by_peer
		event["force"] = snappedf(force, 0.01)
		event["down"] = down
	return event


## The save or hit in a replay event stamped `host_ts`; null for any other event,
## a type this build does not know among them. JSON hands every number back a float.
static func from_event(event: Dictionary, host_ts: float) -> Highlight:
	if event.get("kind", "") != EVENT_KIND:
		return null
	var at: float = host_ts - float(event.get("seconds_ago", 0.0))
	var team: int = int(event.get("team", -1))
	var on: int = int(event.get("on_peer_id", -1))
	match event.get("type", ""):
		"save":
			return save(at, team, on, float(event.get("xg", 0.0)))
		"hit":
			return hit(at, team, int(event.get("by_peer_id", -1)), on,
					float(event.get("force", 0.0)), bool(event.get("down", false)))
	return null
