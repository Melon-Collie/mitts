class_name FigurePacer
extends RefCounted

# One display figure (LockerMannequin, Keeper) built a frame, whoever asks: each
# costs milliseconds of main thread, so a roster built together is a hitch.

static var _last_frame: int = -1


# True for the first caller in a frame, who may build one figure.
static func claim() -> bool:
	var frame: int = Engine.get_process_frames()
	if frame == _last_frame:
		return false
	_last_frame = frame
	return true
