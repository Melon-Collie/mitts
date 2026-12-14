class_name RenderClock
extends Object

# The rate the drawn figures' own time runs at against the frame's: the cloth,
# the stick's flex, the eases a rig runs at render rate. 1 in a match. The
# replay viewer writes its playback speed here and 0 while paused, so a held
# frame is one instant for the bodies as it is for the poses the file gives
# them, and restores 1 as it leaves.
#
# A plain static for the same reason CosmeticFreeze's are: it is read in every
# figure's _process.
static var rate: float = 1.0
