# The keeper (the new goalie)

Scope: `Scripts/domain/keeper/` (pure) and `Scripts/actors/keeper/` (drawn).
The goalie, rebuilt from the ground up (`docs/goalie-rebuild-plan.md`) in the
old one's place.

| File | Owns |
|---|---|
| `keeper_anatomy.gd` | his 6'4" frame from stature ratios, and gear at the NHL limits |
| `keeper_pose.gd` | a pose as targets: pelvis and trunk angles, knees, ankles, hands, the stick's blade |
| `keeper_pose_codec.gd` | a pose on the wire: every target the skeleton solves from, quantized (positions at a millimetre, angles at π/32767, directions at a hundredth a component), and `same`, whether two poses write the same bytes |
| `keeper_wire.gd` | his whole sim state as bytes and back (`KeeperWire`): one writer-or-reader every keeper class hands its own fields to in a fixed order (each class's `wire`), at the Q16 scales, 32 bits where a field's range needs them; writing snaps, every value stored back as a reader decodes it; the blob ends in a digest of every int and bool written (`discrete_digest`), the state no gap between two poses measures; a writer copies the bytes of a pose or a run of the history that has not changed since its last blob |
| `keeper_skeleton.gd` | the bones, solved from a pose (legs and arms by two-bone IK, the stick by its lie) |
| `keeper_gear.gd` | one save box per piece of gear, on its bone, the pads settled on the ice and their toes flexed off it where a stance would sink them; the contact test's packed layout |
| `keeper_poses.gd` | the taught stances, each written as where the body goes; the low ready among them, the ready stance sat down into a deep A for a shot he may not have time to read, the blade across the five-hole so the ice between his pads is sealed |
| `keeper_coverage.gd` | how much of the mouth his body covers as the puck sees it; how much of a puck's distance he can leave between him and it and still hide both posts (`closing_share`) |
| `keeper_seams.gd` | the holes a flat puck fits through in the shape he shows a shot straight on, inside his outline |
| `keeper_footwork.gd` | his skates moving him, on GoaliePushRules' kinematics at each move's top speed: the T-push (push off the planted trail skate up to the speed that carries him the rest of the way in `CLOSE_S`, glide on the lead, `push_time`), straight to its spot up to 45° off his line, square to the shooter; across his line the shuffle (square, in strokes, the trail skate holding its place as he passes over it); in and out the C-cuts (the skates taking turns to carve a C, heel out); the edge stop onto the spot that ends each; and the ready stance they bend |
| `keeper_glide.gd` | skating to a spot that moves: driven by velocity, never stopped between spots, read against the spot's own motion; a gap stroked for at the speed that closes it in `CLOSE_S`, no faster than the C-cuts in depth, then glided on, the edges digging only when the glide would carry him past, stopped exactly on one that stops; the legs stroking only while he gains speed (the trail skate holding its place on the ice, then sliding back in along it; the T-push's form past a shuffle's speed; C-cuts in depth), gliding in the stance once matched, the lead edge dug as he slows |
| `keeper_low_ready.gd` | the low ready laid over his stance on his feet: sunk into it while asked and set, shuffling or skating with the play no faster across his line than he shuffles (backing in at any glide), a stroke's skate carried onto its wide stance so he strokes from it (the trail skate holding the ice as he passes over it), out of it as any other move starts, as quick both ways, the skates going out first and the knees after; the share of a drop's time the fall from it takes (`fall_share`, the root of the knees' fall to the ice) |
| `keeper_drop.gd` | his butterfly drop, rise and recovery: how far down he is (a fall down, a push up, from wherever he is), and the pose that far between the ready stance (or the stance he dropped from, `drop_from`) and the butterfly; the recovery bringing the leg away from where he is going up first, so he stands with the skate that pushes him there loaded |
| `keeper_slide.gd` | his butterfly slide, from the butterfly or from his feet (the power push: out of the stance he is in, the lead knee falling to the half butterfly as the drop from it does, the shorter fall from the low ready, while the push skate drives off where it stood through the last of the fall, so he lands on the pad at the push's speed): the push leg's knee up off the ice to about 45° and its skate catching the ice out wide (`KeeperPoses.butterfly_push`), driving him off it while the lead pad stays down, folding back to seal as the pads slide; the lead skate's edge stopping him on his spot, done once stopped with the push leg folded back (`is_settled`), the lean back against the stop easing out through whatever comes next; to a spot off his line, turned as he loads until his lead side faces it, a turn past `MAX_OFF_LINE_RAD` holding the load while his knees swivel the rest (`turn_s`), so a push back toward a post is one move, and `post_spot`, the spot that lands the lead pad's end on a post (`post_seal_spot` the place down that puts it there turned as asked); the reach and time that gives the brain; the push off the post from the RVH (`push_off`, `From.POST`): the off knee falling to the ice as the lead pad while the post leg's knee comes up off it, its boot's toe staying on the post, so the push drives him off the post itself, only ever away from it; and the rotation on his knees (`rotate_to`): loaded as for a slide on the side he turns away from, the planted push skate swivelling him round at the push's speed carried by the pads' far ends (`turn_rate`), the leg folding back down as he comes round, no quicker than the fold (`rotate_time`), and stopped where it has got to when asked (`stop_turning`), the leg folding down in its own time; a push still loading (`loads`) called off for such a turn from as far round as the load has brought him (`turn_instead`), or made for another spot the same side leads to while there is load enough left to turn to it (`load_for`), so he pushes for where a deke has got to and not where it was as he began to load; what is left of the speed he dropped with (`drift`, `KeeperDrift`) sliding him on through the load and the push, whatever his knees do, and the push going the way that speed does not take him: backed in on a breakaway, the pull across is answered with a push to the side and the ground given for nothing, the coaches' "Y"; and the pace he scoots on his knees at (`KNEE_SHUFFLE_M_S`) |
| `keeper_drift.gd` | what is left of the speed he dropped with once he is down: sliding him on under his knees' moves, as far along its way as he wants to go between where his edge stops him and where the pads' friction does |
| `keeper_post.gd` | his RVH on a post: dropping into it from his feet on the overlap (the post knee falling, the off skate sliding out wide on its edge; from a turn, swung square at his pivot's rate as it falls, `drop_in_s`) and rising back out, coming up into it from the butterfly after a slide and folding back; `overlap_spot` and `seal_spot`, where he is on the post standing (his pad's outside on the post, `KeeperGear.post_contact`, not the stick's shaft held out wider, as near that as his stance clears the iron, the low ready's wider one when asked, `KeeperIron.clear`) and sealed; `overlap_facing`, the turn on the post that puts a puck dead ahead of him; `rvh_pose`, the RVH as the post holds it, for the slide's push off it; `shove`, stood off his way in or out by a post his gear ran onto, eased back onto it as the post lets him |
| `keeper_iron.gd` | the posts against his body, solid to all of him: what his trunk and legs wear (pads, boots, skates, thigh guards, pants, chest, upper arms, mask) presses into the iron no further than the pads' foam gives (`GIVE_M`; a skate, whose box is its boot's width, by what leaves its blade, `SKATE_GIVE_M`) and moves him off it: `out`, the least push across the ice, tried along sixteen ways, that takes that gear off both posts without taking him back into his net, the post tested against each box over the whole stretch of its height inside it; given where he came from, the way off that leaves him nearest there among those not much further than the least, so a slide's pad stops on a post instead of glancing by it and a spot that lays a pad through a post is cleared to his side of it; `clear`, a spot moved so for a stance (ready, low ready, butterfly); `limbs_off`, a hand, forearm or the stick in a post moved off it by itself, by the pose's own targets (the catching hand; the blade and grip, so the stick and the hand on it go together), the rest of him where he was |
| `keeper_play_read.gd` | what he sees of the play before a shot: the puck read his leg read late and carried on along the motion he read it with, so a change of direction beats him by his read, and the play's motion (`motion`, the carrier's body when carried, which his depth answers) and the carrier's body itself (`carrier`), read as late and carried on; a carried puck carried on along its carrier's skating, held where he last saw it off the carrier's body and never along the blade's own motion, which reverses inside his read; how far a carrier can pull it (`CARRIER_REACH_M`, the live skater's furthest pull, and `BLADE_M_S`, how fast his blade takes it across, `test_keeper_reads_the_carriers_reach.gd`), and whose carrier it is (`theirs`), so a release does not reach the brain before his read does; a puck he sees loose read to the first opposing stick its line reaches before it stops (`read_pass`, `meet`; one on its way into the net is a shot and goes to nobody, `_goes_in`, whosever stick is on its line), once he has looked round to it (`_found`: his eyes leave the spot the pass was made from `FIND_S` after his read has it, and his head turns to the stick at `KeeperLook.TURN_RAD_S`; one in the look he has he need not look for; `seeks` until then), until he sees it caught, and whether that stick is loaded for a one-timer and when it is struck (`meet_loaded`, `strike_s`); a wind-up (the opposing carrier holding the puck on his blade for a shot) seen as late; how long he has held the puck on a stick of theirs in his eyes, unbroken by its getting out of his gaze (pursuing it at up to `PURSUIT_RAD_S` and holding it within the quiet eye's 3°, `LOOK_WINDOW_RAD`) or by a pass, or by its getting behind a body (`hidden`), which primes the save past `PRIME_S`; and the receivers a pass could reach, through lanes no defender's stick reaches |
| `keeper_positioning.gd` | the first brain, from the puck as he reads it: where he wants to be by zone (beyond the blue line, in the zone, at a sharp angle below the dots, below the goal line), each held a margin past where it took him in, set on the motor as its goal at the planner's rate with its own motion; in the zone his depth answering the puck's motion from his own skating (`depth_for`: backed in against a loose puck coming at him; a carrier of theirs met no further back than hides both posts from the puck (`closing_depth`, from the width his own gear shows in the low ready, `KeeperCoverage.closing_share`), so one stopped in tight still holds him in and one on the way in finds him out, not on the back of the paint, backed in ahead of the carrier on his C-cuts onto that depth where the carrier comes in tight; deeper against one swinging across him faster than his T-push keeps up with, a carrier of theirs at the fastest he will swing across him on the way he has to skate before he could stop (`swing_ahead`), so one coming across in front off a sharp angle backs him in as he comes rather than drawing him out to meet him on the edge of the paint; one going by him down to a sharp angle no further out than gets him to the post side with it, `_beats_to_the_post`, and against a pass across to an open receiver no further out than the push he has time for sets him on its angle, `pass_depth`); a shot he sees wound up he is set for at depth, not backing in for the shooter's approach, but his swing across still answered as any carrier's (`depth_for`'s `wound_up`), so a shooter skating across with the shot held does not draw him out; a pass he reads skated to where its stick meets it, stopped on the one-timer's angle rather than following the puck across, held where he is and turning with it while he still looks for that stick (eyes before feet: chasing the puck across would have him there without the look), and for a stick loaded for the one-timer stopping in time to be set as it is struck where that leaves him within half his chest of his spot (`_set_for_strike`), else driving on and going down with the push's speed to slide across, landing as the shot gets to him (`_beaten_across`), committed until the slide is spent (`crossing`): beaten far side, over his pads or back where he came from; a stick not loaded he goes on across for; against a carrier of theirs as against a loose puck, his angle line goes through the puck as he reads it: a puck held out to one side is the shot that can come now, and a pull across is answered once read; but on his feet he keeps a little for the pull (`_hedged`): the carrier can have the puck as far the other side of his body as fast as a blade crosses him (`KeeperPlayRead.BLADE_M_S`), the keeper makes up only what his feet cover after his read, and standing half of the rest toward the body would leave him as far off the shot that can come now as off the one the pull gives; he takes `HEDGE_SHARE` of that, since at the depth he plays he has nothing to spare and every step off the puck's line opens its post; none against a puck in front of the body or wound up to shoot; sunk into the low ready, in the zone and on the post at a sharp angle alike, once a shot (a hard wrister from a carrier of theirs, or from a pass's meeting stick once it gets there) could reach him before his legs and his drop from the ready stance could answer it, since the low ready covers more of the net than the ready stance (standing tall on the post leaves a band behind his near pad, under his body and glove, that a shot along the goal line comes in through), nothing off its gear goes on in (`test_keeper_deflections.gd`) and its drop is the shorter fall; a carrier driving at a post from wide of it raced there only once at a sharp angle or in tight, a stick's length from the post (`_race_to_post`): until then the angle line covers the shot he can still take, and going for the post sooner gives the rest of the net to a feint; on the post he drops into the RVH as the drop-in only just beats the puck, off it within a glide of it he skates on onto it, turning square to the puck (a seal goal would stop him where he is first), and further off he takes his fastest way in (the slide across), and he holds the seal while the puck still heads there; but a carrier of theirs raced so in front of the goal line he meets planted in the butterfly on that post instead (`_plant`): the near pad's end sealing the post along the ice (`KeeperSlide.post_seal_spot`), square to the carrier but turned toward the post no further than a slide back across to the far post goes, the far pad across the front of the crease where a wrap has to go round him; skated to on his feet and dropped once within his knees' reach of it (on his feet across that last step the ice beside the post is open; on his pads it is shut); planted while the carrier stays within two stick lengths of the post (`TIGHT_M`), and planted too, without a race, when he is already down and the carrier has the puck wide of the post at a sharp angle within those two stick lengths (on the puck's line from there he would lie along it with the ice inside the post open); once down near the seal his knees take him the rest of the way onto it; and a carrier of theirs in front within that of the net he plays down (`_stay_down`), leaving his feet as far outside it as the carrier skates while he drops, so the butterfly has landed as the carrier comes in tight (`down_range`), but not for a carrier going by him, across him more than at him, faster than his knees shuffle (`_goes_by`: he stays up and skates with one, since dropped for it goes round him; one coming at him he drops for), and once down kept down, further out than took him down, until a puck from where the carrier has it can be lifted over his hands (`_clears_his_hands`): until then standing covers nothing the butterfly does not, and getting up shows the low net for as long as it takes: of the net a shot from in tight can reach, the butterfly shows no more than the low ready does, the five-hole shut; dropped once he is on the spot he skates to or out past it on its line (a carrier comes in faster than he backs in), unless his spot down is further off than his knees reach and his speed slides him, which he skates to on his feet and drops on (a carrier sprinting across to the far post is gone with, not dropped for where he stands), the speed he was backing in at still sliding him back with the carrier on his pads, to where he hides both posts from in tight (`_down_spot`); down, his spot is on the puck's line led on by the angle the carrier's body sweeps round the net on the way he has to skate, square to it: that way read from the body, not the puck held out to one side of it, across the mouth and toward the goal line each no further than stopping that much of its motion as hard as a skater stops still carries it (`_committed_way`, `_committed`; a push cannot be cut short, and is not spent on a choice the carrier has not made, and a carrier can stop either without the other), and the puck led round by the angle that body sweeps, past a sharp angle no further than the wider of it and where the body gets to (`_led`), so never behind his goal line, and where that way runs into him, to half a stick short of him (`_short_of_him`), so a pull across moves his line no further than it moves the puck and a body skating across leads him on toward the post it heads for; the nearest of that line to him, back along it by what his knees reach, by as much as a push across to it gives back on a slide's steepest diagonal, or as far as the speed he drops with slides him back along it (`_carried_back`), no further back than hides both posts and never further out from the goal line than he is (a puck taken across him followed across or back, not out round an arc with the far side opening behind him), so already on the puck's line he goes down where he is, and standing within his knees' reach of it he drops where he stands and makes the rest up on his knees (a spot that moves with the puck is never quite stood on, and each step or turn toward it holds off the drop); sliding back on that speed, the posts are hidden from where the carrier could get to coming on at his own speed for as long as it slides him, not only from where he has to, so a carrier charging him finds him giving ground on his pads (an error along the puck's line leaves him on it, where one across it leaves the net); a spot within his knees' reach scooted to and followed, one beyond it pushed for, a spot within half a pad's width of the one he is still pushing for no new push, and never stood up for, on a post as in front, a drop still under way included (`KeeperMotor.drops`); a pass he reads to a stick of theirs while he is down or going down in front of his goal line, from where no shot can be lifted over his hands, played from his knees the same way, pushed across onto that stick's angle rather than stood up for; a loose puck while he is down, a rebound of his own, an opponent gets a stick on before he, a read late, could be back on his feet (`_beaten_up`, that opponent priced as the fetch prices him) waited on down on its line too, from as far out as a carrier at full pace takes him down, since rising he is caught halfway with the low net open, and with nobody that near he gets up; down in a low save counts as down for all of these (`KeeperMotor.down_in_a_save`: his `rest` is his feet until its gather ends); in the zone, a body on his sightline to the puck stepped round (`screen`, KeeperScreen, from the `bodies` his controller gives it) |
| `keeper_motor.gd` | his moves strung together: where he is, his turn and his rest (feet, down, post), each move asked for in order and started from where the last came to rest, settled out of him, one asked for from the wrong rest (a slide on his feet, a T-push down) refused and counted (`refused`); the pivot on his feet (`face`), his skates turning under him on their edges; footwork in his turned frame (a T-push straight to the spot, a shuffle to where it falls on his line, a C-cut to where it falls in depth), turning first being the brain's, as the coaching orders it: eyes, rotation, then the feet; or given where to be (`go_to`, `seal`), making each time he comes to rest the first move of the route there, a new spot or facing taken on by a pivot or footwork under way a rotation on his knees going on only while he is still asked down and it is coming round toward the goal's facing and no further (`turns_on_toward`: stopped, its leg would fold down only for the push's load to swivel him through the same turn), or the goal is within his knees' reach and the turn ends on its facing; any other, round the wrong way or for a goal on his feet, stopped where it has got to, a push from his knees not yet made called off for a turn when his spot comes back within it, and any other change waiting for him to come to rest, the last order winning (a goal clears the moves asked for, a move asked for clears the goal); footwork toward a goal turning his trunk to its facing as he goes (`lead`), his skates catching up once he is set (toward a goal on his feet; toward a spot down only on the move that sets him on it with the whole turn within the lead, `_leads`; never toward a post), and chaining into the next footwork, or a pivot, as soon as the push leg is back under him, a drop, a slide or the RVH waiting for the stop to settle; a goal on his feet that moves, or within `KeeperRoute.GLIDE_REACH_M`, or asked to be skated to (`go_to`'s `skate`), skated to by the glide and held as it moves (`go_to`'s velocity), stopped for where he is before a goal off his feet; a low save cutting any of it, a drop, a rise or the gather after the last save included, falling from as far down as he is (`fall`), but never a slide or the post; sunk into the low ready when asked and set, shuffling or skating with the play, across no faster than he shuffles and in depth at any glide (`low_ready`), a drop or a save from it the shorter fall; a goal down while he skates dropped into at once (`_drop_carrying`, `drops`), the speed that takes him to it carried onto the pads and the rest taken off by his edges as he goes down (what is across the way there, and what is more than the pads' friction stops on it, `KeeperSaveMove.hold_to`), so asked down where he is he is down there, and sliding him on for as long as that goal lies more along the slide than across it, the slide is quicker than his knees and it will bring him within their reach of it (`_rides_on`, `carries`), let go once it would carry him by it, the goal is a push across, it has slowed to a scoot, or it will die short and he has to push; down, a goal within his knees' reach scooted to with both pads down and followed as it moves, nothing committed and a save free to cut in (`Mover.KNEES`), one beyond it pushed for, one push after another, the next as soon as the last has stopped and folded its leg; his hands set low when asked (`hands_low`, KeeperHandsLow) while he kneels with nothing else to do or drops for a carrier (`drops`), and back where the stance holds them through any other move; a pad asked out (`pad_out`, KeeperPadOut) let out while its leg kneels free, at rest, scooting, or leading a slide or a rotation, and any other move from his knees (a slide the other way, a rotation off it, getting up, the post) waiting for it to come back under him; frozen where he is (`freeze`) while he holds the puck; a goal left where it is asked (the posts stop him on the way to one off his feet), and `shove`, moved bodily off a post his gear ran onto, the move under way with him less the speed it had into the post (a slide's pad landing on a post ends the slide there; his way into or out of the RVH stood off it, `KeeperPost.shove`) |
| `keeper_route.gd` | where he is asked to be (on his feet or down at a spot and facing, sealed on a post), and the fastest way there from where he is and his rest: its first move and the whole way's time, from the movers' own models in the whole ticks the motor makes each move in (`_ticks`), each move's settle included (none after a glide or a slide: nothing waits for its legs or the lean back against its stop); a spot on his feet within `GLIDE_REACH_M` glided to (a T-push's time, `KeeperFootwork.push_time`, at the C-cuts' speed for its share in depth, beside the turn), and a way's second leg within it too when the goal is on his feet; past it footwork's moves, the shuffle where it is no slower than the T-push, a turn before the feet, a spot steeper than a diagonal in depth and across or the steepest diagonal then depth, a slide only within `KeeperSlide.MAX_OFF_LINE_RAD` of his line; in the RVH, a spot or the other post across the crease pushed off the post for (`RVH_PUSH_OFF`), one on the post's side of him folded out for; down, a spot within his knees' reach (`KNEE_REACH_M`) scooted to where that is no slower than a push, a facing more than `DOWN_FACED_RAD` off taken by a rotation on his knees, or by a pivot on his feet before he drops, and a slide off his line taken turned as he loads where that leaves him no further off the facing than a slide goes, else by rotating onto it first; never by getting up, a spot he has no push for scooted toward however far it is (a goal on his feet is what stands him up); the RVH dropped into straight from where he stands when that is the post's overlap at his turn (`ON_POST_M`), as at a sharp angle, or skated onto that overlap still turned first; `time_to_seal`, a way's time into the RVH whatever goal he is given, for the brain's race to a post |
| `keeper_shot_read.gd` | what he reads of a shot: nothing until he has watched the puck's own flight for his leg read, after the time a body hides its release from him (`hidden_s`), then its flight carried on under gravity, his legs and hands both answering it, up to `UNSET_SHARE` of his read later for one released as he goes across; a tip restarts it; the flight as it left the stick (`rewind`), for a shot that beat his read; whether it can go in (`on_net`: inside the iron's and the bar's centrelines, so a puck turned in off the inner half of a post counts) |
| `keeper_save.gd` | which save he makes: the one taught for where the shot passes him (below his belly button the butterfly, the half butterfly wide of a pad, the extension past it; above it the glove or the blocker on its side, the glove trapping one at the chest), each candidate posed and the flight tested against its own gear, a low one from where the posts leave him as it lands (`KeeperSaveLanding`), the first in the taught order whose gear meets the flight and holds it, timing deciding only whether he gets there; a save holds only if what comes off the gear it meets stays out), a stick or blocker save made with the face turned so its rebound goes toward the near corner (`STICK_TURNS_RAD`, `BLOCKER_TURNS_RAD`, `to_corner`), and the hand laid over whatever pose the motor gives him at its tier speed, a hand still going back from the last save going on back by itself as the next goes out; the glove sent onto a puck to cover it (`cover`) and the stick thrust out along the ice to poke or clear one (`poke`, the blade turned as it goes for a clear), without a read, the trunk folding and turning after it no faster than a trunk turns; and where a shot leaves him time to skate onto its line before he sets for it (`square_up_spot`) |
| `keeper_save_landing.gd` | where a low save leaves him beside a post: the save's own drop (`KeeperSaveMove`) played tick by tick from the pose he is in, the posts moving him off them as his gear comes down onto one, so `KeeperSave` tests each low candidate, and aims its hand, from there |
| `keeper_look.gd` | his eyes on the puck: his face turned to follow it in any stance, the neck turning and the head nodding, no faster than a head turns (`TURN_RAD_S`) and no further than a neck does, then the trunk turning on the hips for a puck behind him (a shot gone by, one round the net), over the shoulder he is already turned to when it is dead behind; laid over the pose last, so through a save he watches the puck into the gear |
| `keeper_chest_trap.gd` | a shot caught on his chest: only at the logo (between where his arm pads lie on the protector, the middle of its height, on its face), and only when the nearer hand gets onto it before the foam's rebound carries it out of the glove's pocket |
| `keeper_cover.gd` | covering a loose puck he can reach: whether one lies at his feet (`at_feet`); whether one down on the ice (`on_ice`, never one in the air) and slowing on it will still be under his glove when the glove can land there (from his feet once his drop lands, down at once, no sooner than the glove gets there) and slow enough for it to stop it; where the hand goes so the glove lies flat on top of it, and how far he leans on over his pads, turned and sunk toward it, to get it there (`KeeperPoses.cover_lean`, no further than it takes); a puck his pads come down on (`under_pads`); where a held puck is set down and swept with no whistle for it (`play_out_way`, `set_down_at`), away from his net |
| `keeper_poke.gd` | the poke check: whether a carrier of theirs driving at him (closing at `DRIVING_M_S` on a line inside his reach) has the puck out in front of his body, in front of his goal line, where his blade can lie on it, flat on the ice, where his read says it will be when the stick gets there at his blocker speed (`plan`); the blade sent on after it from where it is, under way (`track`); where the blade's centre is sent so the blade lies on it, the stick pivoting on its heel to his hand (`aim`) |
| `keeper_clear.gd` | clearing a puck at his feet: whether an opponent gets a stick on it before his glove would land on it (`KeeperFetch.their_time`, his read the margin) and the stick gets there first, the blade sent as the poke's and turned toe forward as far as it takes to lie flat on it; the corner it goes to, away from that opponent, out its own side beside a post or against one coming head on, never toward his goal line (`clear_way`), and never through his own body (`_clear_of_him`) |
| `keeper_screen.gd` | looking round a screen: from his spot, a body on his sightline to the puck (`GoalieScreenRules.hides`) stepped round across that line by the least step that sees past it, no further than half his chest (`STEP_MAX_M`); his eyes' height standing and in the low ready, his mask as the stances hold it (`eye_height`) |
| `keeper_fetch.gd` | going for a loose puck in front of him, when nobody on his side is on it first: one a push from him (or beside the post below the goal line, never behind the cage) on winning the race to it, one further out, inside the dots, only when an opponent is about to be on it, striding; a sliding one met on its way; skated to where his glove lands on it, stopping short of his blade's reach, when no opponent at full sprint gets a stick on it before he is down on it, his read as the margin to set out |
| `keeper_trip.gd` | going out behind his net to play the puck: whether a rim or a puck lying there is one he can be set for and home again from (`would_stop` is the same trip priced for the bots), the way round the cage, where he stands and lays his blade, and whether a stopped puck is left or sent round the boards |
| `keeper_reach.gd` | reaching for a puck a carrier has wide of him before it is shot: whether the pad on the puck's side driven out along the ice (the butterfly extension) shows the puck less of the low net than the butterfly he is in, the lines the puck has along the ice and up to his pads' height counted against each shape as it would lie where he is; nothing counted while the lines to both posts cross inside his pads' ends; none where the leg reached out would lie through a post where he is; out, held while it shuts no fewer |
| `keeper_pad_out.gd` | that pad out, laid over what his legs are doing on his knees (the butterfly at rest, a scoot, a slide or a rotation it leads): the extension's leg and the body that goes with it, out over the drop's time and back as quick; taken into the pose a save cuts in from |
| `keeper_knee_shuffle.gd` | his knee shuffle's steps, laid over the butterfly while he scoots across (`KeeperKneeShuffle`): the pad on the side he goes lifted off the ice and set down a stride on, the other closed up after it, his hips rocking onto whichever knee is down; paced by how far he has gone, so a knee that is down does not slide; only his own sideways travel steps, and not with a pad out |
| `keeper_hands_low.gd` | his hands set low while he is down with a carrier in tight, laid over the butterfly: the glove down beside his thigh with its fingers down, the blocker down at his hip with the stick still flat on the ice through his fist, his trunk leant on over his knees as far as rests them on his pads (`LEAN_RAD`), each as far down as brings its top to the height they are set for and no further than its arm takes it; at his hands' speed, slowing into place, and back as quick, both going down with him as he drops, the fist from wherever his fall holds the stick; each hand's height at every share of its way measured once off the stance |
| `keeper_save_move.gd` | a low save's body: cut in from whatever pose he is in, into the save's stance in the drop's time, held, gathered into the stance he rests in, the speed it caught him at carried on (stopped by his edges on his feet unless dropped on purpose as he glides, `edges`, then by the pads' friction; dropped on purpose, his edges taking off as he goes down what does not take him to his spot, `hold_to`) |
| `controllers/keeper_controller.gd` | him in a match, in the goalie's seat (below) |
| `actors/keeper/keeper.gd` | the node: solves a pose on the tick, draws it at render rate when it moved |
| `actors/keeper/keeper_gear_meshes.gd` | each gear piece's mesh, built inside its save box, in few broad flat faces as the skaters' gear and cloth are; a quad is lit as one facet (`keeper_mesh_kit.gd`) |
| `actors/keeper/keeper_mask.gd` | the mask: a shell in broad panels, its cheeks running in flat to a tapered chin, the face opening cut out of it wide at the eyes and narrow under the mouth, a cat's-eye cage of a few square bars he looks out between, his own face and beard (`head_surfaces`, drawn from his name as an unpinned bot skater's are, so nothing but the name is sent), and the neck guard, whose top rides the mask's bone and whose foot the chest's |
| `actors/keeper/keeper_trapper.gd` | the trapper's mesh and how it shuts: one cupped shell skinned across the glove's bone and a chain of links each side of its spine, which roll the thumb side and the finger side round a puck in the pocket until their lips meet ahead of it (`KeeperGear.GLOVE_POCKET`); `Keeper.shut` works it at render rate from `holds_in_glove`, which every peer sets from the stance (`CATCHING`, `CATCHING_DOWN`), so nothing more goes on the wire |
| `actors/keeper/keeper_gear_view.gd`, `keeper_box_view.gd` | the gear drawn on the bones and painted from the team kit; the boxes drawn for debugging |
| `actors/keeper/keeper_body_rig.gd` | the gear drawn as one skinned mesh, a bone per piece posed on its save box and a deform bone at each shoulder and elbow and the trapper's folds: the plain slots and the jersey one surface (BodyZonePaint), each kit-shader material one more, its pieces' box-frame places in CUSTOM0 since skinning moves VERTEX |
| `actors/keeper/keeper_jersey_mesh.gd` | the jersey as one connected skin, as the skaters' is (`SkaterConnectedMesh`): the body over the protector with an armhole each side, each sleeve grown from it over the floater and the pads into the glove's cuff, blended across the shoulder and the elbow through their deform bones and hung from the chest under the arm, as the skater's is (`SleeveHang`, `Scripts/actors/CLAUDE.md`); the armhole no wider than the chest's side, since past its corners the body's faces beside the seam lie folded and turn inside out when the arm lifts; authored in a symmetric bind in the chest box's frame, so a right-catcher wears the same mesh with his arms' binds on the other hand's bones; its sleeves in the skater's six faces, one under the number (`SkaterBodyPlanes`); the band between the armhole and the arm wound as the arm's tube is, since no one point is inside all of it; painted by the skaters' decals, the body and tail by a `JerseyDecal` laid out for his size (`lay_out`), the sleeves by `SleeveDecal` |
| `Assets/Shaders/keeper_kit.gdshader` | the kit on the pants (its stripes down the side, as the skaters' are) and the socks (round them) |
| `actors/keeper/keeper_knee_break.gd` | the break above each knee, lofted between the knee stack and the thigh rise |
| `actors/keeper/keeper_jersey_tail.gd` | the jersey's untucked tail, all the way round: cloth (`HemFlaps`, the skater's solver), a flap down each column, skinned onto the body rig from the protector's own hem and shaded and painted on from it (the jersey's `JerseyDecal`, its U and V run on from the body's) so the two read as one jersey; its rest the cloth settled on him standing ready |
| `actors/keeper/keeper_tail_colliders.gd` | what the tail drapes over: the pants and thigh guards as their rounded sections |

## In a match

Every match spawns him (`ActorSpawner` makes a `KeeperController` for each net),
offline and online. The `Goalie` node is his shell, since the puck, the skaters,
the bots and the game all address it: it draws nothing of its own and its
scene boxes are switched off, a `Keeper` child draws him, the node is placed on
him every tick, and one box per piece of his gear (`KeeperGear.box`) is seated
under the part body that names its material for the puck
(`Goalie.set_stand_in`, `add_save_box`, `seat_save_box`). Each part's first box
also places that part body, so the node's getters (the glove and blocker
positions, the pads and hands the bots read through `fill_state`) read his gear. The
controller fills the seat `GoalieController` holds: the tick, the reset, the
stance the bots read and the puck handlers: a release read and saved (below), a
tip read again, a contact only timed, a glove catch taken into the glove's
pocket (`INTO_POCKET_M_S`), the trapper shut on it, and covered for the
whistle, and a loose puck he can reach covered where it lies on the ice
(below); where no whistle
comes (`GameRules.whistles_a_cover`, Off only) he sets it down out from his
glove side as he is turned and sweeps it on, out of his reach, turned ahead as
far as it takes to head away from his net and set down clear in front of his
goal line wherever he held it, the post or below the line included
(`KeeperCover.play_out_way`, `set_down_at`).
A skater's stick meets the same boxes the puck does (`GameManager.get_goalie_boxes`,
gathered once a tick): his gear is a wall to the blade and to a carried puck,
which slide along it, a puck pressed into it coming off the blade at his feet
(`SkaterController.goalie_press_strip_depth`), and, less his stick, to the
skater's body (`get_goalie_body_boxes`, `Skater.clamp_body_to_goalies`), a disc
standing his whole height that slides along it too (`GoalieGearCollision`,
`tests/unit/rules/test_goalie_gear_collision.gd`,
`tests/unit/controllers/test_skater_meets_the_goalie.gd`).

The posts are solid to him (`KeeperIron`, `KeeperController._stop_on_the_iron`):
each tick after his motor moves him, what his trunk and legs wear found in a
post is moved back off it, toward where he came from (`KeeperMotor.shove`), but
not while he stands or skates on his feet (`KeeperMotor.meets_the_posts`): his
stance is set against a post with its pad and skate lapping it, and held clear
of it he stands off the short side. So
a slide across lands its lead pad on the far post and stops there; then a hand
or his stick found in one, or an arm, is moved off it alone by its hand and he
is solved again (`KeeperIron.limbs_off`), in rounds since an arm follows its
hand only part of the way (`KeeperController.LIMB_ROUNDS`), the pose that goes on the wire being the moved one.
A pad is not reached out where its leg would lie through a post where he is
(`KeeperReach._lies_in_a_post`); where he is going is not asked, since a pad
leading a slide across is what stops a deke, and when the post meets it the
pad folds back under him as far as clears it while he slides on to his spot
(`KeeperController._fold_the_pad`): stopped by it he would lie short of the
post with his body off it. Only what the butterfly itself lays on the post
stops him. Planted and not yet on the seal, a pad is asked out only where
the slide to the plant is one that pad leads
(`KeeperController._pad_leads_to_the_plant`): any other way there, the pad
out turns him side-on to the post he is going to. His ways into and out of the RVH are solid too: a boot that would pass through
the post on the way stands him off his way, and he eases back onto it as the
post lets him (`KeeperPost.shove`, `OFF_EASE_M_S`), the move over once he is on
its end or as near as the post lets him. So is a low save: a pad or boot coming
down onto a post moves him off it as it lands, and his save is chosen for that
(`KeeperSaveLanding`: each low candidate's drop played against the posts from
where he is, the flight tested and the hand aimed from where it leaves him). Going
down, he is moved toward the nearest place the landed stance lies clear of the
posts (`KeeperMotor.off_a_post_toward`, `KeeperIron.clear_posed`): on the near
post at a sharp angle his goal-side boot comes down onto the post end on, and
moved the least way each tick he was pushed out from his net, the ice behind
his pad opened; moved toward where the stance lies clear he slides along the
goal line and the pad lies inside the post. The bar and the netting are
not modelled
(`tests/unit/keeper/test_keeper_iron.gd`;
`tests/instruments/keeper/test_post_play_probe.gd` plays a carrier round the
posts and says how far any piece of him got into either past what it gives and
how much of the near post's low corner the puck sees past him at rest).

He plays on the host only. His whole sim state goes on the wire behind each
online snapshot (`KeeperController.wire`, every collaborator that steps and his
own flags and clocks, and which tier he is, `GoalieSkillProfile.tier`; the
tier's tuning, his world and the scratch a tick writes before it reads stay
off), and writing it snaps him to it, so a keeper
rebuilt from the bytes steps exactly as his does
(`tests/unit/controllers/test_keeper_wire_set.gd` holds the set against what
the prediction instrument found a client needs,
`tests/slow/controllers/test_keeper_wire_is_exact.gd` the exactness). A new
field on a keeper class goes into its class's `wire`, or onto the
instrument's `NOT_ON_WIRE` once it is shown a client does without it. His pose goes on the wire with his root
(`fill_state`, `KeeperPoseCodec`: every target his skeleton solves from). A
client draws him as a keeper of its own predicts him on the render clock
(`KeeperPredictor`: re-seeded from each snapshot's blob, stepped by this same
code against the client's world; the rules are the networking doc's goalie
invariant), posed through the same path a snapshot's pose takes, his skeleton
solved and his save boxes seated on it, so its puck prediction stops against
the gear the host saves with. With nothing predicted to draw it buffers the
snapshots and draws him at the interpolated past
(`GoalieController._interpolate_and_apply`, root and pose blended,
`KeeperPose.blend`). A replay (the goal cinematic, the post-game reel, a replay
file) poses him from the snapshots (`apply_replay_state`). Every release he
reads from the tick it is fired on, a remote shooter's too: that is the tick
the shooter's own client drew it on (the networking doc's shot lag comp).

## Saves

A shot is read from its release, the puck's own flight only: no aim before it
(the shooter's drawn body shows that a shot is wound up, not yet where it
goes). Its first look is the launch the release queued
(`Puck.get_release_velocity`, kept until his next tick as `_launch`): the
skater controllers release before he ticks and the puck launches only after
him, so on that tick `linear_velocity` is still the carried puck's, which a
carry never updates: whatever it had when it was picked up (a pass out to the
point, a puck lifted off the ice at rest). A read begun from it rewinds a shot
to that, reads it wide when it was not coming at his net, and lets it in. An instrument that sets the puck's velocity before emitting the
release never sees that order; `test_keeper_controller.gd` fires through
`Puck.release` for it. A release a body hides from his eyes, where his mask is, he reads only
once it comes out of the body's shadow (`GoalieController.screen_delay_for`,
`GoalieScreenRules.screen_occlusion_delay`, the delay the shot log prices),
his read after that; a tip the same from where it was tipped. A puck a body
hides from him before the shot breaks his look at it, as a stickhandle out of
his gaze does, so a screened carrier never primes him. In the zone the brain
looks round a screen (`KeeperScreen`): a body on his sightline to the puck
from the spot it wants him on he steps round, across that line, by the least
step that sees past its silhouette, no further than half his chest, so a shot
down the line he left still meets his chest; a body square on his line, which
only a longer step clears, he cannot see round, and is beaten through. Ducking
into the low ready to look under one buys nothing: it lowers his eye some 0.2
m, and the silhouette narrows from the torso only toward a shin at the ice. His legs and his hands answer after the tier's read, one read for
both (a hand reacts no slower than a foot, and the glove is the lighter limb),
at the tier's speeds (`GoalieSkillProfile`), and after its primed read for a release off a puck he had held in his eyes
on a stick of theirs for `KeeperPlayRead.PRIME_S`, wound up or not (the
quiet-eye read: the save programmed during the look), a look a hard
stickhandle, a deke or a pass breaks, the puck getting out of the gaze that
pursues it (`PURSUIT_RAD_S`, held within `LOOK_WINDOW_RAD`) or going loose; a one-timer and a tip are read cold. He is beaten by a shot that arrives before a limb
can, never by a draw. Once his legs have
read a shot that would go in, he makes the save goalies are taught for where
it passes him (Hockey Canada: the butterfly for a shot below the belly button;
USA Hockey: the glove, the blocker, or the arms closing round one at the body
above it), for every shot, whether or not he would be hit standing still:
below his belly button the butterfly, the half butterfly for a shot wide of a
standing pad (the other leg left loaded), the extension past the flat pad's
reach, the hands leading it (the blade to a puck along the ice, else the hand
on its side, unless the legs' save alone meets it better); above it the glove
on its side or at the chest (trapping it), the blocker on the other. Each
candidate (a low half with a hand half: none, the blade along the ice, the
glove, the blocker) is posed, its hand aimed at the point of the flight the arm
reaches with the most time to spare, and the flight tested against that
pose's gear boxes; he makes the first in the taught order whose gear meets
the flight and holds it. Timing does not choose the save, only whether he
gets there: one he is late for he still makes, and is beaten, as a late
butterfly is beaten through the hole it opens on the way down. A save holds only if what comes off the gear
it meets (`GoalieSaveRules.resolve_contact`, the puck's own contact) is caught,
smothered, goes away from the net or meets more of him before the mouth: a puck
that clips the outside of a pad glances on in. A hand goes only where its gear
stays above the ice, and the blade only for a puck low enough for it.
A stick or blocker save that holds he makes with its face turned to steer the
rebound (`KeeperSave._steer`): the blade turned about the ice
(`STICK_TURNS_RAD`), the blocker's board about the vertical
(`BLOCKER_TURNS_RAD`), each turn posed and the believed flight tested against
it through the puck's own contact as every candidate is, and of those whose
gear still meets it and holds it he takes the one whose rebound goes most
toward the near corner (`to_corner`: out along the goal line on the side of
his net it met him, never back across his mouth; from the middle, either way
out), the straight face where none does better. The face turns no faster than
its far edge moves at the hand's speed, and back with the hand. It is his
read's flight he steers, so a shot he misreads comes off as the face it meets
sends it. A low save cuts whatever
move is under way (`KeeperMotor.save`): his feet's moves, a drop, a rise or a
recovery, and the gather after the last save (a rebound takes him back down),
falling from as far down as he is; mid-slide or on the post none can, and a
save chosen then is chosen again once one can, while the puck is still coming.
The hand rides any pose; one still going back from the last save when the
next is chosen goes on back by itself, and the new save's hand goes out from
its own place, or turns from where it is when it is the same hand. The save goes on
until it is there, and he lets it go once it is and the shot is over: at once
for a puck that hit him, which he feels (goalies are taught to start their
recovery the moment the puck hits them); his leg read after it for one that
went by him, past the line, stopped, or off the iron or boards, which he has
to see (a tip starts a new read, a pick-up ends it at once). So a save made
too late is still seen made; then the hand comes back and the motor rests him where the
save left him for the brain to bring back up. A shot over before his legs
have read it at all (from in tight, in or off him) he answers once they have:
the save for the flight he saw leave the stick, however late, made and held
the same way. The brain rests while
a save is under way (a hand save sets him where he stands, the hand aimed from
there); since his read of the play lags it by his leg read, a shot's flight
reaches the brain no sooner than the save does. A shot that leaves him time
he first moves his body onto (`KeeperSave.square_up_spot`): one whose flight
passes him wider than half his chest, where a T-push across onto its line
still leaves his drop to come before it gets there, he skates there on his
feet, square to it, the brain resting, and makes the save from there. The push
and the drop cost more than any shot from the slot gives him, so it is the
long shot's answer: lobbed from the far end into a low corner, the half
butterfly and the glove reaching from where he stood left a gap between them.
A loose puck he can reach, with no shot being read, he covers
(`KeeperCover`, `KeeperController._cover_the_puck`): one slowing on the ice
that will still be under his glove when the glove can land there, slow enough
by then for the glove to stop it. One in the air, a save's soft pop-up
included, he waits out until it lands, so a save he has felt and let go is
not cut into by a cover before the puck is down. From his feet he drops into the butterfly
(the motor's low save, cutting any move), and the glove goes flat onto it,
palm down and fingers out along the ice toward it, his trunk folding on over
the pads and turning until the puck is ahead of his glove shoulder, as far as
it takes and no faster than a trunk turns (`KeeperSave.COVER_TURN_RAD_S`); for
a puck beside or behind him the turn goes round as far as square to his side,
and his hips sink back between his skates (the W-sit a butterfly allows) and
over toward it, so the glove reaches the ice beside his pads and back behind
them on either side (`KeeperPoses.cover_lean`). The plan solves him from the
stance a drop under way lands him in, not the one he is falling through. The
glove follows the puck as it slides. A puck his pads, boots, skates or thigh
pads come down on as he goes down to cover is smothered under them where it
lies, dead and covered for the whistle like one under the glove, not kicked
away by the pads landing (`KeeperCover.under_pads`, `KeeperController._smother`).
Until then the puck is live: one poked away from his feet ends the cover, and
one still at his feet but out of the glove's reach for longer than a drop
reshaping it (`COVER_GRACE_S`) ends it too, and he plays it from his feet again.
Secured, it is dead under the glove and covered for the whistle.
A loose puck at his feet (`KeeperCover.at_feet`: on the ice, slow enough for
the glove, inside what his gear sweeps as he moves, his blade's toe and a
little more) takes him over: the brain and the fetch stop moving him, so he
never skates or shuffles his gear through it, asked to be where he is, and he
plays it where he is (`KeeperController._play_at_feet`): one he can reach he
covers; one ahead past the glove's reach he steps up to, stopping short of
it; one beside or behind him he turns to on his feet, toward it but short of
facing it (`BLADE_CLEAR_RAD`) so the blade held out ahead never sweeps round
onto it, as far as brings it into reach, up off his knees first.
A carrier of theirs driving at him (closing on him at `KeeperPoke.DRIVING_M_S`
or more, on a line inside his reach) with the puck out in front of his body
he poke checks (`KeeperPoke`, `KeeperController._poke_check`) when his read
says it lands; one skating across, stopped or gliding in he plays with his
body. Set on his feet or down, never sliding or sealed on a post, with no
shot coming or wound up, the blade's lying on the puck as he reads it (late,
carried on along the carrier's skating) is checked on his own skeleton, the
stick pivoting on its heel to his hand, and it is jabbed there at his blocker
speed, sent on after the puck as he reads it at the planner's rate
(`KeeperPoke.track`). It is only his stick: the brain goes on placing him
throughout, so a miss costs the stick out of the five-hole and away from its
spot until it is back, not his position. The blade box meeting the carried
puck on the way out knocks it off its carrier as a skater's poke does
(`Puck.apply_goalie_poke_check`), crediting no skater; the stick comes back
at once once it has, once it gets where it was sent, or once his read says
it no longer lands, so a pull or a deke after his read beats it. A save or a
cover taking his hands ends the poke. His tier reaches it through his read's
delay and his blocker speed.
A puck a carrier of theirs in tight has wide of him he reaches a pad out for
before any shot (`KeeperReach`, `KeeperController._reach_wide`): down, the pad
on the puck's side goes out along the ice (`KeeperPadOut`, the butterfly
extension laid over what his legs are doing) when that shows the puck less of
the low net than the butterfly would from where he is. It is asked at the
planner's rate from the puck as he reads it, so a pull back across beats it by
his read and the leg's time back; it rides a scoot and a slide that pad leads,
so pushed back to a post he gets there pad first; and through a shot he is
reading it stays as it was asked, for his read to answer from. The extension
opens the ice under the extended thigh as it shuts the ice toward the post, so
it is no better shape for a puck only a little wide, and he does not take it
there.
Down against a carrier of theirs he sets his hands for what a shot from there
can do (`KeeperHandsLow`, `KeeperController._set_hands`): it is on him before
his hands answer it, so they stop only what they already cover, and from in
tight a puck is not lifted as high as the butterfly holds them. They are set
no higher than a puck from where it is can be lifted by the time it gets to
him (`PlayerAttributes.steepest_loft_tan` over the gap between them), the
glove turned fingers down beside his thigh and the blocker's board down toward
the pad, his shoulders leant on over his knees to rest them there, going down
with his drop, asked at the planner's rate from the puck as he reads it and held as
asked through a shot he is reading. From further out the height is above where
the butterfly holds them, and they stay there for his read to send.
A puck at his feet that an opponent would get a stick on before his glove
lands on it (`KeeperClear`, `KeeperController._clear`, priced as the fetch's
race with his read as the margin; for one out of the glove's reach, no sooner
than his drop) he sweeps away with the stick when the blade gets there first:
thrust at his blocker speed, turned toe forward as far as it takes to lie flat
on it (a puck in close on his blocker side), and the puck sent off at
`KeeperClear.SPEED_M_S` as the blade comes onto it, a tick's travel early, so
the sweep sends it rather than the blade's box arriving on it. It goes to the
corner away from that opponent, out along the boards in front of his goal
line; beside a post, or against a man coming at it head on, out its own side.
One whose way there runs into his own body he does not sweep across himself:
he covers it, as he does one the man gets to before the stick too. Like the
poke it is only his stick, set on his feet or down. Holding a puck, caught in
the glove, on his chest or covered on the ice, he is frozen where he secured
it (`KeeperMotor.freeze`): no ground covered and no move started, the move
under way only settling his pose, until he plays it out. So a rebound dying at his
feet, a dribble at the crease or a puck caught behind his stick or between his
pads is smothered rather than dropped on and popped up from.
Nothing his own gear's motion does carries a puck toward his goal line: a pad,
skate or stick moving through a puck at his feet pushes it across or out but
never in (`GoalieSaveRules.keep_out_of_own_net`, on the puck's host tick), and
one his moving gear ends up overlapping is put back out across or in front,
never behind (`eject_out_of_own_net`): one caught behind it falls past it to the
ice, and one lying on the slope of it slides off. A puck already sliding at his net, or a
shot, comes off him as the contact sends it, in off a pad included.
A loose puck in front of him is his D's first (`KeeperFetch`): one a teammate
gets to before an opponent he leaves, however near. One nobody on his side
has, a push away, he skates to when he wins the race to it, square to it,
stopping short of it past his blade's reach (`COVER_AHEAD_M`), and once he has
stopped on his spot covers the same way: a loose puck beside the post below
the goal line with nobody near it is his, not left lying there. Further out, as
far as the dots, is an emergency: only a puck an opponent is about to be on
(`KeeperTrip.NOBODY_NEAR_S`) and he still beats them to, and he strides for it
(`KeeperGlide.stride`). A puck sliding on he meets on its way. The race prices
every opponent at full sprint from the first instant, his stick's length short
of it, and he sets out only with his read to spare.
**Behind his net** (`KeeperTrip`, `KeeperController._go_behind_the_net`) he
stops a rim or a dump-in of theirs. He goes when he can be set on the boards,
inside the trapezoid, before the puck is there, with nobody of either side on it
sooner, and be home before the first of them could have it out of there and
shot; so a rim too hard, or a forechecker on its heels, keeps him in his net. A
teammate's rim is a pass and goes by him, and under NHL rules so does a puck
from beyond the red line, which his touch would wave the icing off. The
trapezoid holds in every rule set. He strides round the cage, stands past the
puck turned in toward the boards, his blade on the ice on its line, and it dies
there (`Puck.apply_goalie_stop`). With nobody near, or a teammate on it before
them, he leaves it; else he sends it round the boards away from the nearest of
them. A puck lying back there he goes for only when one of theirs is coming
for it. While he is out the brain, the fetch, the poke check and the cover rest;
once he is in front of his goal line again they have him back. He goes on with
the trip once set out while the puck still comes by where he meets it, and turns
for home the look somebody else has it.
A shot into his chest (`KeeperController._chest_contact`, through
`Goalie.chest_contact`) is caught there at
the logo when his nearer hand closes on it before what the foam leaves of its
pace carries it out of the glove's pocket (`KeeperChestTrap`): held to his
chest where it hit, the glove come over it, and covered for the whistle like a
glove catch. Anywhere else on his chest's save part (the arms, the pants, off
the logo), or too hard for his hands, it rebounds off the foam; it no longer
dies on him whatever its pace. With his hands at rest in the ready stance that
is a puck under about 5 m/s at Hard; a shot his glove was already sent to by
the save (the taught chest save) is closed on much harder.
His eyes are on the puck throughout (`KeeperLook`, laid over the pose after
the save's hand): his face follows it wherever his neck lets it, so a save is
seen tracked into the gear that makes it, and a shot that goes by him is
looked back at over his shoulder. The pose carries it on the wire, and
the mask, which turns with the head, is a save box.

`test_keeper_save.gd` (a low shot at a pad taking him down, his belly button
splitting the legs' saves from the hands', the half butterfly wide of a pad
led by the blade, the glove leading a drop for one off the ice,
the five-hole down with time and down late without, a shot at the chest
trapped with the glove, a save holding or not by its rebound, a new shot's hand going out while the last save's goes back, a long shot moved onto the line of first and one at his body or from the slot not), `test_keeper_rebound_control.gd` (a steered stick
or blocker save meeting and holding as the unsteered one does and sending its
rebound no less toward the corner, straight on from the slot the face turned
and the rebound more toward it, and the face turning at the hand's pace and
back), `tests/unit/controllers/test_keeper_steers_his_rebounds.gd` (the live
keeper and the real puck: off his blocker and his stick straight on, more
toward the corner than unsteered, and out), `test_keeper_cover.gd` (a
puck at his feet coverable from his feet once his drop lands and sooner down,
one out of reach, too fast or in the air not, a sliding one covered where it will be,
the cover played out unbroken with the glove ending flat on it, from in front
and from beside and behind him either side, what lies at his feet, and a held
puck played out away from his net however he is turned),
`tests/unit/controllers/test_keeper_plays_the_puck_at_his_feet.gd` (the live
keeper and the real puck: a dead puck beside him, behind him either side or a
step ahead covered where it lies, not knocked first; and a reset leaving
nothing of what he did before), `test_keeper_poke.gd` (the poke's plan: a puck
driven at him out in front of its carrier poked with the blade onto where it
will be, standing or down, at his blocker speed; out of reach, beside him, at
his feet, behind the carrier's body or behind his line left, and so a carrier
skating across, stopped, gliding in or driving wide of him; under way the
blade sent on after the puck until it is pulled; a right-catcher's the mirror;
and `REACH_M` culling nothing his stick could lie on),
`tests/unit/controllers/test_keeper_poke_check.gd` (the live keeper against a
real carrier driving in, his gear a wall to the carried puck: the puck out in
front poked off crediting nobody, one held behind the body left, one pulled
back once he has thrust missed with the stick home, the brain placing him
throughout),
`test_keeper_clear.gd` (the clear's plan: a puck an opponent beats his cover
to cleared with the blade on it, toe forward in close on his blocker side;
left to the cover with nobody near, his cover first, or the man there before
the stick; away from the man, out its own side by a post or head on, never
toward his goal line),
`tests/unit/controllers/test_keeper_clears_the_puck_at_his_feet.gd` (the live
keeper and the real puck, an opponent closing: by his skate and out in front
swept clean to the corner away from the man and nowhere near his net, by his
skate with the man on that side covered rather than swept across him, and
covered with the man far off),
`tests/unit/controllers/test_keeper_never_walks_a_puck_in.gd` (set on the
near post and in the RVH, the live keeper never puts a slow puck at his feet
in his net, nor one he holds there and plays out),
`test_keeper_screen.gd` (a body on his line stepped round across it, no
further than half his chest, the puck seen past it; one square on his line
not; the step round the near edge; a hidden release read once out of the
shadow), `tests/unit/controllers/test_keeper_reads_through_a_screen.gd` (the
live keeper and a real skater: a shot from behind the skater read later than
with nobody there, and a skater a little off his line stepped round until he
sees the puck),
`test_keeper_reach.gd` (a puck in front not reached for, one carried wide
reached toward and held, his own frame what counts, a right-catcher the
reflection), `test_keeper_pad_out.gd` (out in its time and back as quick, one
side in before the other goes out, in when the leg is not free, the extension
all the way out, his gear out of the ice on the way),
`tests/unit/controllers/test_keeper_reaches_wide.gd` (the live keeper and a
real carrier in tight: the pad on the puck's side out before any shot when it
is carried wide, back under him with the puck in front, none on his feet),
`test_keeper_knee_shuffle.gd` (nothing at rest, the knee that is down still on
the ice while the other steps over it, never closer than the butterfly has
them nor more than a stride wider, and setting off, turning back and stopping
with no jump),
`test_keeper_hands_low.gd` (down at his hands' speed and back as quick, up
when he is not free, the fist brought down from wherever his fall holds the
stick with no jump,
each hand's top no higher than asked, the stick still on the ice through his
fist, his gear out of the ice and nothing jumping on the way, and set low
nothing lifted from in tight getting by beside him above his glove where the
butterfly's own hands leave it open),
`tests/unit/controllers/test_keeper_sets_his_hands_low.gd` (the live keeper
and a real carrier in tight: his hands set for what the carrier can lift
before any shot, back up when he backs off, never asked down on his feet),
`test_keeper_save_move.gd` (cut into a rise and into the gather after a save, and his edges taking off, as he goes down, the speed that does not take him to his spot),
and the match through the
puck's own contact test in `test_keeper_controller.gd`.
`tests/unit/controllers/test_keeper_controller.gd` holds the swap, a catch
played out, a shot in before his read answered late and carried into, a low
shot mid-rise taking him back down, one read mid-slide saved once he lands, a
shot off him let go the tick he feels it, a soft shot at his logo caught on
his chest and a hard one coming off it, a catch on the move freezing
him where he made it, a loose puck beside the post gone for and covered
with nobody near it and left with a stick nearer it, a puck at his feet covered or, poked away first, escaping, one popped up off a save covered only once it lands, a shot lobbed from the far end into his low corner met on its line, and a
client posed from his state through the wire with every save box where the
host's is. `test_keeper_fetch.gd` holds the race, the cage, his teammates' pucks and the emergency. `test_keeper_trip.gd` holds which pucks behind his net are his, the way round the cage and what becomes of a stopped one, and `tests/unit/controllers/test_keeper_plays_the_puck_out_of_his_net.gd` the live keeper stopping a rim, leaving or sending it, home again, and covering a puck in the slot. `test_keeper_chest_trap.gd` holds the logo and the hands closing in time. `test_keeper_look.gd` holds the look: his face onto the puck in every stance,
no faster than a head turns, held at the neck's limit, a puck behind him
looked back at over one shoulder with the trunk, and the stance left
as it is for a puck straight ahead. `test_keeper_pose_codec.gd` holds the pose on the wire: every
stance and every tick of a run of his moves solving to the same gear, the
flags, and a blend that is each snapshot at its ends.

## One body, solved once, read three ways

The skeleton is pure and the gear boxes hang off it, so the save geometry, the
drawn gear and (later) the planner's coverage all come from the same solve —
there is no second copy of his shape to drift. A mesh is built inside the box it
draws on: what he looks like is what he saves with. The skeleton is solved on
the tick wherever its boxes are gameplay, which is why it is not the skater's
render-rate rig. The gear is drawn from that solve at render rate
(`Keeper._process`), once a pose has moved a bone and only while he is on
camera (`SkaterCameraCull`); the boxes are reseated only when a pose moved one.
The jersey's tail is cloth and steps every frame against the acceleration his
controller measures off his motion (`Keeper.acceleration`), on camera or not,
writing its bones only when drawn; it runs in C++ where the extension is built.
A tool that poses him shot by shot steps it itself (`Keeper.step_cloth`).

## Poses are where the body goes, not joint angles

A stance names the ice the skates stand on, where the knees land, where the
hands are held and where the blade lies; the joints follow. Two things decide
more than they look like:

- **A kneeling joint keeps its height.** A pinned knee or ankle is placed at its
  target's height and turns only in plan (`KeeperSkeleton.toward_at_height`), so
  a knee on the ice stays on the ice wherever the hips go.
- **In reach, the stick decides the blocker hand.** The blade lies flat, the
  lie fixes the paddle's angle to it in its own plane (which leans the paddle
  about 27° toward the blocker side), and `stick_tilt` tips it back toward him.
  The grip is up the paddle from there, the gloved fist holds it, and the arm
  reaches the wrist on the back of the fist (`KeeperAnatomy.BLOCKER_WRIST`),
  where the glove's cuff on the forearm meets it. Every taught stance is laid
  in reach.
- **Past reach, the hand brings the stick.** The stick never leaves the fist:
  the arm reaches as far as it goes toward the grip, and the stick, still
  rigid, pivots on its heel to the fist, sliding through it along the shaft
  (`GRIP_LOWEST_M` to `GRIP_HIGHEST_M`), its blade turned to lie flat under the
  new lean. A hand nearer the heel than the paddle's top slides the heel out
  along the ice; the blade comes off the ice only for a hand past the butt or
  under a paddle stood too upright for it to lie flat, and then rests on its
  toe. The glove's hand likewise goes no further than its arm reaches.
- **The glove holds its place on the body.** It is placed in the chest's frame
  (`KeeperPose.glove_from_chest`, `KeeperPoses.GLOVE_FROM_CHEST`): just outside
  the chest's width, the elbow a little out, the same spot standing and down,
  so dropping into the butterfly carries the hand with the trunk instead of
  letting it fall and open a hole. Saves move it out from there.

The thigh rise is the pad carried on past the knee, and it is stiff: it rides
the shin and bends back onto the thigh only at the break above the knee, by at
most `PAD_BREAK_MAX_RAD` and only as far as the shin stands up. Upright, it
leans on the thigh; in the butterfly it lies flat on the ice with the pad, and
the two rises meet under him to close the five-hole. Never hang it on the thigh:
a butterfly would stand it up off the ice. The break itself is drawn as a loft
between the knee stack's and the rise's sections (`KeeperKneeBreak`); it is not
a save surface.

The pad's boot, its toe over the skate, is the pad's: a stiff section of it,
on the shin (`KeeperGear._boot_box`), built turned up from the pad by
`KeeperAnatomy.PAD_TOE_ANGLE_RAD`, the ready stance's angle between shin and
skate, as a real pad is built for its keeper's stance. In the stance it lies
along the skate just off the ice; in the butterfly the foot is turned into it
by the same angle (`leg.flex`); where the foot points down under the shin (a
kick, the RVH's standing leg) the skate shows beneath it, as a real one does.
It turns on the pad only one way: where its built angle would drive its toe
into the ice past the foam's give (a shin leant on over it, as in the low
ready), the toe bridge flexes it up off the ice, no further than it has to.
The skate never comes up through it.

A pad rests on the ice; it is strapped round the leg, not fixed to the bone.
Where a stance tilts the shin far enough that the rigid pad's bottom corner
(or its boot, after the flex) would sink into the ice past its foam's give,
the pad, its boot and its rise ride up the shin together until it rests on it
(`KeeperGear._pad_settle`, up to `PAD_SETTLE_MAX_M`). The skeleton does not
move; only the gear on it. No stance short of that is touched.

The pad's back is open, as a real one's is: its face and two side wings run
back either side of the leg, which lies in the channel between them in the
kit's socks (painted down the shin as the skaters' are), strapped across at
the ankle, calf and under the knee. The channel is lined in a shaded pad
colour, so the leg stands out even in socks the pads' colour.

The pads, the blocker and the trapper are one set in the kit's `goalie_pads`
colour (white in every bundled kit, changeable per side), trimmed alike in
`TeamColorRegistry`'s `goalie_accent`: the team's primary, or its secondary
where the primary is too faint on the pads. A pad's trim is its knee stack's
front and a stripe inside each roll — a symmetric pair, because both legs wear
one mesh and the keeper is mirrored whole.

## Seeing him

`.claude/hooks/render-keeper.sh` renders every stance from the front, side,
three-quarter, the shooter's spot on the dot line and behind, plus the mouth as a
shot straight on sees him (his body grey, his seams red), to `.preview/keeper/`,
diffed against a baseline recorded with `-- --baseline`
(`tools/keeper_capture.gd`), with the save boxes overlaid unless
`KEEPER_CAPTURE_BOXES=0`; `KEEPER_CAPTURE_STANCES` naming `butterfly_hands_low` draws the butterfly with his hands set as low as they go; a one-sided stance renders once per side
(`kick_glove`, `kick_blocker`), and the RVH is drawn against its post
(`KeeperGear.post_pad_contact`, the post pad's toe, on the post's inner face,
on the goal line) with one
more view from a sharp angle on that side. `tests/unit/keeper/
test_keeper_body.gd` holds the proportions, the bones' lengths, the arms
reaching their hands and going into their gloves from the wrist, the gear on the ice and inside the rule book, no skate through its boot, the rigid
stick, the packed layout, the ice sealed in the butterfly, the extension and
the kick, the post sealed in the RVH, and its post pad's toe what meets the
iron (nothing of him past it but that leg's skate, turned out beside the post
under the toe); `test_keeper_coverage.gd` snapshots
each stance's coverage straight on and from the dot line and its closing share,
holds that share to where the posts come into view, and
`test_keeper_seams.gd` holds every hole a puck fits through to its stance's
intended windows (the five-holes the ready stance, the low ready, the half
butterflies, the extensions and the kicks open, and the ice under the RVH's
off pad; neither stance on his feet open along the ice), and
`test_keeper_deflections.gd` holds that no flat puck meeting the face of his
gear in a stance he sets in comes off it on into the net; one clipping a side
of it, as off the outside edge of a pad, may glance on in.
`test_keeper_footwork.gd` holds the T-push, the shuffle and the C-cuts: set on
his spot in `KeeperFootwork.push_time` (the T-push, glided on before its stop
however short) or `GoaliePushRules.time_to_set` (the strokes), a diagonal T-push straight there and
one steeper than it goes to where its spot falls on his line, the T-push skate
on its plant until the leg is out, a stroke's skate holding its place and never sliding back, a
C-cut's skates taking turns with their heels out, the shuffle square, a spot
on the other axis waiting until he is set, skates on and gear out of the ice
every tick, nothing jumping a tick, a slower stop showing less, and the ready
stance once settled. `test_keeper_drop.gd` holds the drop, rise and recovery:
their times, the ready stance to the butterfly, the drop a fall, a change of
mind going from where he is, the recovery's far leg up first and its skate
holding its place, and every tick out of the ice, on the stick and without a
jump. `test_keeper_low_ready.gd` holds the low ready: sunk into its own
pose when set and asked, and kept skating with the play and backing in at full glide, a shuffle across made
in it still sunk with the trail skate holding the ice and back in under him once
set, out of it as a move
starts or a chase, a drop and a low save
from it the shorter fall by the root of the knees' heights (a kick, a push,
not), the save pricing it, and every tick of each out of the ice, on the
stick and without a jump. `test_keeper_slide.gd` holds the slide (short ones too, whose stop comes as the push leg folds): at rest on the spot in
`KeeperSlide.time_to`, or at its reach past it, from the butterfly and from his feet (where the push skate holds from the drop's first frame, the push driving through the end of the fall, sooner from the low ready), friction then the lead edge
slowing him once pushed and the stop beating a coast, the push skate holding
its place, the lead pad down on the ice the whole way and both through the
stop, butterfly to butterfly, a spot off his line turning him to it as he loads, a spot behind him one slide with the load held while he turns to it, a
rotation on his knees onto its facing in its time without leaving his spot, one
stopped part way turning no further and down sooner than it would have been, a
push called off as it loads leaving him on his spot turned as asked, a
push off the post from the RVH to rest on its spot in its time, quicker than
folding out and sliding, the boot on the post holding it until the push ends
and never toward the post, a slide to a post landing the pad's end on it angled back and opened toward
that side, and every tick out of the ice, on the stick and without a jump.
`test_keeper_post.gd` holds the RVH's ways in and out: each in its time, from
and to the overlap and the butterfly, sealed with the pad's end on the post,
the puck dead ahead of him turned on the post (`overlap_facing`),
the off skate on the ice through the drop-in and the rise, and every tick out
of the ice, on the stick and without a jump. `test_keeper_motor.gd` holds the
moves strung together: whole sequences across the crease and back with nothing
jumping at a hand-off, the pivot at its rate onto its facing, footwork in his
turned frame, a move from the wrong rest refused, asked down while skating
down at once carrying his speed, the slide riding on to a goal behind him
and let go short of it at a scoot's pace, a goal across him pushed for as he
lands with the speed that was carrying him back edged off, asked down where
he already is not slid on past it, a goal within his knees' reach
scooted to in the butterfly and followed as it moves, a turn on his knees giving way to a push, but not one already coming round toward it, and stopped for a facing the other way within his knees' reach or a goal on his feet, and a push not yet made to a goal where he is, a push made from a drop's slide going back and across at once and stopping on its goal, one still loading made for where the goal has moved to, his knees stepping under a scoot, a pad out riding a
scoot and a slide it leads and brought back in for a slide the other way or
getting up, a save taking it into the pose it cuts in from, and down pushes one after another, the next
going as soon as the last stops. `test_keeper_route.gd`
holds him given where to be: from every rest to every kind of goal, there,
every tick unbroken, no move refused and in the time the route planned, to within a few ticks (the
brain will read it); a near spot skated to and a far one pushed for, past the
glide's reach a turn first, a recovery toward a spot on his feet, a drop-in
from the overlap, and straight in from it turned to a sharp angle, or
skated onto it still turned from short of it; down on his spot a new facing
rotated to, a small one left to his trunk, a spot within one push kept on
his knees for, one within his knees' reach scooted to and one behind him slid
to turned, not stood up or spun round for, one past a push pushed toward and
one straight behind him that no slide goes to scooted to all the way, never
stood up for; in the RVH the other post or a spot across pushed off the post
for, one in front on the post's side folded out for; a spot or facing moved under a move taken on by it; and the
last order winning. `test_keeper_glide.gd` holds the glide: a moving spot
caught and skated with, never stopped for, gliding once matched; a still one
stroked for, glided on and stopped on, no further, in the glide's time; one that turns back followed
unbroken; in depth no faster than the C-cuts. `test_keeper_positioning.gd` holds a carrier cutting across the slot
tracked on the angle line, his depth against the puck's motion (the top of the
crease still or slow, a loose puck coming at him backing him in no further than
the floor and on it in time, a swing across him no faster than his shuffle, a
carrier of theirs coming across in front no faster than his shuffle anywhere on the way he has to skate, a
carrier of theirs met where he hides both posts, one stopped in tight still
holding him in where a loose puck there does not, one coming backing him in no
faster than his C-cuts onto the closing depth of where he comes in tight and
never past it, a breakaway met out and played down in tight, a carrier going by him down the wall backed in for before the angle is sharp, in the butterfly as the carrier comes in tight and giving ground on the speed he dropped with, a carrier standing just outside tight not taking him down and one coming fast taking him down from further out, down not stood back up for a carrier who backs out until the puck can be lifted over his hands, in tight the butterfly showing a shot no more of what it can reach than the low ready, down giving ground with the carrier by what his knees reach, the speed he drops with carries him or a push across gives back, further for a carrier still coming on, a carrier read on no further than he has to go and short of him where he comes at him, one who carries wide round him pushed back to the post with, one sprinting across the front of the crease to the far post gone with, one who dishes across to a stick at the back door as he goes down gone for on his knees, never stood up for, and one who sells a side and stops met down on the puck's line, never back on his feet and not slid round past it), a rush straight in
skated back as it comes, and an open receiver across the slot holding him as
deep as the push to its angle he has time for, a shot wound up on the rush
met set at the top, a wound-up carrier skating across in front held on the angle as any is, a pass he reads played from its stick's angle, turned
to it, in front of the net for a pass out from behind it, and the low ready
asked for once a shot of theirs could beat his reaction, held a margin past
it, a shorter reach once primed, none for a puck of ours, on the post at a sharp angle too, and
a pass by when its stick can shoot it; a carrier driving down the wing at a
post, him on his feet until it is in tight, the ice inside the post covered
as the puck gets there and then sealed; the same drive feinted from range
finding him still on the angle line, and cut back out bringing him back up;
a carrier of theirs driven to just outside the post met planted in the
butterfly on it, the ice inside the post sealed and him turned toward the
carrier no further than a slide back across goes, and a cut across the top of
the crease from there slid with on his knees, never back up, ending square to
the carrier on the far side; a carrier of theirs out of tight holding the puck
out to one side faced where it is and stood a little toward his body from its
line, nearer the puck's than the body's, square on it when it is in front of
him, wound up or carried by nobody he reads, the hedge what he could not make
up of a pull, and one in tight met down on the puck's line, square to it.
`test_keeper_shot_read.gd` holds which shots he reads as going in: every line
the game scores clean, and one tight inside the far post or on the inner half
of the iron, none wide of a post or over the bar.
`test_keeper_play_read.gd` holds the read: a puck on its line read where it
is, a change of direction read after his read (a slower tier later), a
wind-up seen his read late, a steady look at the puck on a stick of theirs
priming the save once held long enough, an ordinary stickhandle skated across
the slot still priming it and a hard one in close, a pass or a body between
breaking it, the
receivers a pass can reach, a carried puck read his read late and carried on
along its carrier's skating, a stickhandle not led on past where he saw it, a release seen his read late, and a pass read to the stick that meets
it once seen and until seen caught, none for a line no stick reaches or a
puck that stops short.
`test_keeper_stances_are_whole.gd` holds that every taught stance writes the
whole of what the skeleton solves from: written over a pose left anywhere
else (a foot turned along its shin, a cover's lean, the hands out), it solves
to the same body and gear as over a fresh one, so his gear never depends on
what he did before.
`test_keeper_body.gd` also holds a grip past reach in every direction, both
catching hands: the fist on the stick, the arm no longer than an arm, the grip
on the shaft, the lie, and the blade flat on the ice unless it cannot be.
`test_keeper_positioning.gd` holds the first brain: the spot and facing in
each zone (on the angle line at the top of the crease, the middle of it out of
the zone, the near post turned at a sharp angle with his edge on it and the
near post sealed along the ice as the puck sees it, the RVH on
the near post below the line), behind the net the post held until the puck
will beat him across by his own time to the other, a boundary crossed back and
forth holding him in one zone, and a puck carried round the zone tracked every
tick unbroken to rest where it stops.
`tests/instruments/keeper/test_keeper_save_timing.gd` says why a shot beats him:
per tier, spot, speed and aim, the save chosen and its margin, how far his hand
and his drop had got when the shot was decided, and what decided it; a
rebound fired at gaps after a save, against what he was doing as it left; and
shots from the far end (`test_report_long_range`).
`tests/instruments/keeper/test_rebound_control.gd` says how far rebound
control steers what comes off him: the live keeper and the real puck, shots
from the slot, the circles and the dots at his blocker and along the ice at
his stick, each steered and unsteered, the share of the rebound heading for
the near corner per shot and on the mean, and the goals each way.
`tests/instruments/keeper/test_priming_look.gd` says how often he gets primed
against a carrier standing, skating across or driving in, stickhandling softly
to hard, at 6, 9 and 12 m, and how fast the puck crosses his view.
`tests/instruments/keeper/test_route_timing.gd` says how far the time
`KeeperRoute` plans for a way is from the time the motor takes over it: every
start against every goal from a standstill, worst first, each move of a way
that is off traced with what the plan had left as it began.
`tests/instruments/keeper/test_lateral_race.gd` says how fast he gets across
from the low ready, skated there or slid, and from the butterfly how soon a
down push gets there and he could push again. `tests/instruments/keeper/
test_close_play_probe.gd` plays a carrier in tight moving the puck (a dangle, a
drag across, a walk across the slot, a cut in, a drive with a late pull) and
says per tick how far his angle lags the puck's and how much of the mouth he
covers where he is against the same stance set on the puck's line, and the
saves on shots after a drag by delay.
`tests/instruments/keeper/test_loose_puck_at_his_feet.gd` lays a slow loose
puck all round his feet, set square, at an angle, on the post and in the RVH,
and says how each ended: covered, gone, left lying at his feet or near him,
slid in untouched, or in off him, every goal printed with what touched it last
and what he was doing, and where each puck left at his feet lies;
`test_trace_the_goals_off_him` traces the goals it names contact by contact,
against where each puck goes with him not there.
`tests/instruments/keeper/test_slot_save_probe.gd` fires every loft and lane
at him from the slot, the carrier set or driving in, each save played out
(`test_slot_saves`), against a breakaway's drive released in tight and
just outside it (`test_tight_saves`), and the lifted shots against a carrier
set in tight with the parts that made each cell's saves (`test_set_in_tight`). `tests/instruments/keeper/test_long_feed_probe.gd` feeds a one-timer (or a catch and shot) across the zone at each pace and says how far off its angle he is as it leaves and what scores; `tests/instruments/keeper/test_put_back_probe.gd` has an opponent skate onto his rebound and says whether he is down, rising or up as it is shot. `tests/instruments/keeper/test_angle_cut_probe.gd` plays a carrier in at an angle curling across the top of the crease, one skating near straight across in front of him off the bottom of the circle (with a wrister held wound up the whole way, `ANGLE_CUT_WINDING`), and one driven at the post and pulled back out, and says per tick where his brain sends him and how much of the mouth he covers, and the saves on shots released cold along the way and after. `tests/instruments/keeper/test_drive_deke_probe.gd` drives a carrier straight in at rush pace and has him deke a few metres out (a pull either way, a double, a fake and pull, a walk wide, a stop, a pull up and walk across, the puck pushed out ahead to bait his poke and pulled back; `DRIVE_DEKE_FROMS` sets where the moves start), saying where the keeper is as the move starts and ends and the saves at delays after it, and passes across to a stick loaded for a one-timer at the back door or the far side of the slot (`test_dish`). `tests/instruments/keeper/test_drop_seal_timing.gd` says how soon the
butterfly covers the low net: tick by tick through the drop, from the ready
stance and from the low ready, the share of lines across the mouth a puck on
the ice, at 10 cm and at 20 cm meets his gear on and stays out.
`tests/instruments/ai/test_goalie_scoreboard.gd` scores him against scripted
shooters (`test_report_the_keeper`, his numbers in
`data/keeper_scoreboard.txt`, printed beside the old goalie's last recorded
table), through the shot harness the bots' shot field is measured with: it
reads him through the seat's getters (his stance, lateral x and challenge
radius). The shooter is a skater he sees, and each staging looks afresh, since a
goalie stepped by hand never advances the frame his view is cached on.
`test_report_the_bait_sweep` runs its cutback and walkaround over where the
pull across starts: which of the two scores turns on whether the pull lands
before or after he goes down, so the one range the scoreboard's rows pull at
reads as a deke he stops or one he never does.
`.claude/hooks/render-keeper-strip.sh` draws a move a few ticks a frame from
the shooter's side, behind and high in front (`tools/keeper_strip.gd`), the
stick swept out of reach (`stick_reach`), a pad out through a scoot and a
slide it leads (`pad_out`), and the first brain tracking a puck round the zone
(`track`).

He is authored left-catching. A right-catcher (`KeeperSkeleton.mirrored`) is
that body reflected across his centre line once solved: each bone frame is
reflected on both sides, so every save box is the reflected box, and the stick's
boxes are turned to the same frame. A stance's `side` stays his own (the glove
side is his right); `KeeperSkeleton.world_side` turns it into keeper space's,
which is what `KeeperGear.post_contact` and `post_pad_contact` take. The drawn gear, which is not
symmetric, is turned over on each piece's own x (`KeeperGearView`); the jersey,
which is, keeps its mesh and paint and only swaps which hand's bones each arm
rides (`KeeperJerseyMesh.bind_bones`), so its lettering reads forwards on
either (`test_keeper_jersey.gd` holds him the left-catcher's reflection, corner for
corner). `KEEPER_CAPTURE_RIGHT=1` renders him.
