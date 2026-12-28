# Team tactics — design record

Status: **built** for the neutral zone, the forecheck, our own zone and the
power play, and for the clubs' rosters. A club's systems are its line in
`data/team_tactics.json`; its players are the five cards that name it in
`data/bot_identities.json`, and its goalie its line in the same file's `goalies`.

Each club plays its own systems with its own players, so that who you are up
against changes the game and not just the jersey.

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
- **The box and one rotates.** The defensemen and the wingers are the corners of
  a box in the house, and the one is whoever's corner the puck is outside: the
  strong defenseman in the corner and behind the net, the winger on his side
  above the hash marks and at the point. The centre fills the corner he left.
  Reversed, the other defenseman goes and the first takes the net front. Nobody
  lets the carrier go before the next man has him. Not modelled: the double-team
  on the wall some teams play, the centre in on it and a corner left open.
- **The defensive arrow follows the system**, since it reads the posts the bots
  are raced to.
- **A side can be given other systems for a match.** *Team Options* under each
  roster in the lobby: the host changes either side's, guests see them, and they
  hold for that lobby until the side changes club. In a tournament the host
  changes only the player's club, for the rest of the cup (`TournamentState.tactics`,
  saved with the bracket); an opponent plays its own. The club's file is never
  written. Off in 3v3, which has no systems.
- **The host's file decides**, as it does for the bots' cards. A player's own
  `user://team_tactics.json` is read in its place.

## The clubs

Equal strength, different style. No two clubs share all four systems, and the
bodies cannot be a strength edge: every build and gear option trades one thing
for another (`Scripts/domain/state/CLAUDE.md`), and one bot difficulty runs them
all.

| Club | Identity | Neutral zone | Forecheck | Our zone | Power play | Roster |
|---|---|---|---|---|---|---|
| Pomegranate | By the book, no weak spot | 1-1-3 | 1-2-2 | hybrid | 1-3-1 | One of everything, balanced gear all round |
| Blueberry | Small, quick, always two on you | 1-2-2 | 2-1-2 | man | 1-3-1 | The smallest five: agile skates, short sticks |
| Pineapple | Armor outside, bombs from the top | 1-3-1 | 1-2-2 | box+1 | umbrella | Tower defensemen with stiff sticks, two-way forwards |
| Lemon | The trap. Nobody enjoys playing them | 1-3-1 | 1-2-2 | hybrid | 1-3-1 | Long sticks everywhere, a rangy centre, one quick finisher |
| Dragonfruit | All flash, will trade chances | 1-1-3 | 2-1-2 | man | 1-3-1 | Dangling forwards, whippy sticks, a small defenseman who joins the rush |
| Lime | Pests on the forecheck | 1-2-2 | 2-1-2 | hybrid | umbrella | Short, stocky wingers, mid-size defensemen who pinch |
| Plum | Patient veterans | 1-1-3 | 1-2-2 | box+1 | 1-3-1 | Mid-size playmakers, closed curves, heavy defensemen who stay home |
| Watermelon | The heaviest team in the league | 1-2-2 | 2-1-2 | box+1 | umbrella | The biggest five: power skates, a giant at the net |
| Coconut | Hard to crack, then gone the other way | 1-2-2 | 1-2-2 | box+1 | 1-3-1 | Big, long-stick defensemen, two lean fast wingers |
| Cherry | Comes at you in pairs | 1-1-3 | 2-1-2 | hybrid | 1-3-1 | Two matched small wingers round a big centre |
| Peach | Smooth, moves it from the back | 1-1-3 | 1-2-2 | man | umbrella | Light, agile defensemen, open-curve shooters up front |
| Blackberry | Thorns. Man on man, all night | 1-3-1 | 2-1-2 | man | umbrella | Tall and heavy, but on agile skates to stay with a man |

**Rosters.** One player a position. In 3v3 a club sends its center, one winger
and the defenseman from the other side (`"threes"` on the card). A human takes
the seat of whoever plays it. The host recasts the bots whenever a side changes
club (`NetworkManager.cast_bots`), and a club with no players of its own, or a
player's own bots file that names no clubs, is dealt anybody at the position.
A style is a build and the club's systems; bots have no personalities.

## Not built

- **A 2-3 in their zone.** Three at the line with a forward high would need the
  offense's own roles (the points' pinch and rotation, the third forward's
  cover for them) to know about a third point, where every system above changes
  a defending shape or a power play's posts. It gets a choice of its own in
  `AITeamTactics` when it exists.

Structure and invariants: `Scripts/domain/ai/CLAUDE.md` → *A team picks a
system for each phase*. Adding one: `Scripts/domain/ai/DECISIONS.md` §8.
