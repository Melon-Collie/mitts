# Team tactics — design record

Status: **built** for the neutral zone, the forecheck, our own zone and the
power play. Every club ships on the default systems; which club plays what is
one line each in `data/team_tactics.json`. Club rosters are not built.

Each club plays its own systems, so that who you are up against changes the
game and not just the jersey.

## The systems

| Phase | Default | Others |
|---|---|---|
| Neutral zone | 1-1-3 | 1-2-2, 1-3-1 |
| Forecheck | 1-2-2 | 2-1-2 |
| Our zone | Hybrid (zone low, man high) | Man to man, box and one |
| Power play | 1-3-1 | Umbrella |
| Their zone | 2-1-2 with the third forward high | none yet |

## Decisions

- **Any system goes with any other.** Each phase is a separate choice and reads
  only its own, so there are 36 teams rather than a list of coaching styles.
- **5v5 at even strength or better.** 3v3 is position-free; a team a man down
  has one kill.
- **Systems, not strength.** A club's bots are as good as anyone's. A system is
  meant to trade one thing for another, never to be the better one.
- **The 1-2-2 and 1-3-1 are set shapes, not rush defences.** They stand while
  the play is in front of them. Once it is on them, or they are caught up the
  ice, the team defends the rush as every team does, three back.
- **The box and one**: the defensemen and the wingers hold a box in the house;
  the centre is the one, on the puck in the corners and behind the net, and in
  the middle of the box when it goes high. The wingers take the points.
- **The defensive arrow follows the system**, since it reads the posts the bots
  are raced to.
- **The host's file decides**, as it does for the bots' cards. A player's own
  `user://team_tactics.json` is read in its place.

## Not built

- **A 2-3 in their zone.** Three at the line with a forward high would need the
  offense's own roles (the points' pinch and rotation, the third forward's
  cover for them) to know about a third point, where every system above changes
  a defending shape or a power play's posts. It gets a choice of its own in
  `AITeamTactics` when it exists.
- **Rosters.** `data/bot_identities.json` has thirty players, six a position;
  twelve clubs of five need sixty.

Structure and invariants: `Scripts/domain/ai/CLAUDE.md` → *A team picks a
system for each phase*. Adding one: `Scripts/domain/ai/DECISIONS.md` §8.
