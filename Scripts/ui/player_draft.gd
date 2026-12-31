class_name PlayerDraft
extends RefCounted

# Everything the player screen edits, as one value. The screen opens a draft
# from the saved prefs, edits a copy, and compares the two: Apply commits the
# difference, Cancel drops the copy.
#
# Opened from the free-play side menu only, so a commit applies live: each
# changed field goes to PlayerPrefs and through NetworkManager's local_* path
# that GameManager listens on.

var player_name: String = ""
var jersey_number: int = 0
var is_left_handed: bool = true
# PlayerRules.POSITION_NAMES index.
var position: int = 0
var color_slot: int = TeamColorRegistry.DEFAULT_HOME_SLOT
# Packed FaceConfig: the skin tone and the features.
var face_code: int = FaceConfig.DEFAULT_CODE
# The build in canonical order: height in, weight lbs, gear slots 0/1/2.
var height: int = PlayerAttributes.HEIGHT_MEDIUM
var weight: int = int(PlayerAttributes.NEUTRAL_WEIGHT_LBS)
var profile: int = PlayerAttributes.GEAR_BALANCED
var curve: int = PlayerAttributes.GEAR_BALANCED
var flex: int = PlayerAttributes.GEAR_BALANCED
var length: int = PlayerAttributes.GEAR_BALANCED
var tape_code: int = StickTapeConfig.DEFAULT_CODE
# Packed GearStyleConfig: equipment models, the helmet's face gear, tuck, and the hair.
var gear_code: int = GearStyleConfig.DEFAULT_CODE
# Titles id worn, "" for none.
var title_id: String = ""
# The FigurePoses struck in the opening lineup and among the three stars.
var lineup_pose: int = FigurePoses.DEFAULT_LINEUP
var star_pose: int = FigurePoses.DEFAULT_STAR


static func from_prefs() -> PlayerDraft:
	var d := PlayerDraft.new()
	d.player_name = PlayerPrefs.player_name
	d.jersey_number = PlayerPrefs.jersey_number
	d.is_left_handed = PlayerPrefs.is_left_handed
	d.position = clampi(PlayerPrefs.preferred_position, 0, PlayerRules.POSITION_NAMES.size() - 1)
	d.color_slot = PlayerPrefs.preferred_color_slot if PlayerPrefs.preferred_color_slot >= 0 \
			else TeamColorRegistry.DEFAULT_HOME_SLOT
	d.face_code = FaceConfig.coerce(PlayerPrefs.face_code)
	var attrs := PlayerAttributes.new(PlayerPrefs.attr_height, PlayerPrefs.attr_weight,
			PlayerPrefs.attr_profile, PlayerPrefs.attr_curve, PlayerPrefs.attr_flex,
			PlayerPrefs.attr_length)
	d.set_attributes(attrs)
	d.tape_code = PlayerPrefs.worn_tape_code()
	d.gear_code = PlayerPrefs.worn_gear_style_code()
	d.title_id = Titles.coerce(PlayerPrefs.equipped_title)
	var poses: int = PlayerPrefs.worn_pose_code()
	d.lineup_pose = FigurePoses.lineup_of(poses)
	d.star_pose = FigurePoses.star_of(poses)
	return d


func look() -> PlayerLook:
	var l := PlayerLook.new()
	l.player_name = player_name
	l.jersey_number = jersey_number
	l.is_left_handed = is_left_handed
	l.attributes = attributes()
	l.face_code = face_code
	l.tape_code = tape_code
	l.gear_style_code = gear_code
	l.title_id = title_id
	l.pose_code = pose_code()
	return l


func copy() -> PlayerDraft:
	var d := PlayerDraft.new()
	d.player_name = player_name
	d.jersey_number = jersey_number
	d.is_left_handed = is_left_handed
	d.position = position
	d.color_slot = color_slot
	d.face_code = face_code
	d.height = height
	d.weight = weight
	d.profile = profile
	d.curve = curve
	d.flex = flex
	d.length = length
	d.tape_code = tape_code
	d.gear_code = gear_code
	d.title_id = title_id
	d.lineup_pose = lineup_pose
	d.star_pose = star_pose
	return d


# Coerced, so the draft only ever holds a legal body.
func attributes() -> PlayerAttributes:
	return PlayerAttributes.new(height, weight, profile, curve, flex, length)


func set_attributes(attrs: PlayerAttributes) -> void:
	height = attrs.height
	weight = attrs.weight
	profile = attrs.profile
	curve = attrs.curve
	flex = attrs.flex
	length = attrs.length


# A height move keeps the FRAME, not the pounds: riding frame-t keeps a lean
# build lean (and a neutral one neutral) across the whole range, where raw BMI
# would drift at the short heights the playable-mass floor truncates.
func set_height(inches: int) -> void:
	var frame: float = PlayerAttributes.frame_t_for(height, weight)
	height = PlayerAttributes.coerce_height(inches)
	weight = PlayerAttributes.weight_for_frame_t(height, frame)


func set_weight(lbs: int) -> void:
	weight = PlayerAttributes.coerce_weight(height, lbs)


func face() -> FaceConfig:
	return FaceConfig.from_code(face_code)


func set_face(f: FaceConfig) -> void:
	face_code = f.coerced().to_code()


func gear() -> GearStyleConfig:
	return GearStyleConfig.from_code(gear_code)


# Round-trips through the code so an out-of-range field lands where the wire
# format would put it.
func set_gear(g: GearStyleConfig) -> void:
	gear_code = GearStyleConfig.from_code(g.to_code()).to_code()


func tape() -> StickTapeConfig:
	return StickTapeConfig.from_code(tape_code)


func set_tape(t: StickTapeConfig) -> void:
	tape_code = t.to_code()


# A new pattern starts in its own default colours.
func set_stick_pattern(pattern: int) -> void:
	var g: GearStyleConfig = gear()
	g.stick_model = pattern
	set_gear(g)
	var t: StickTapeConfig = tape()
	t.clear_paint()
	set_tape(t)


# Paints one zone of the stick, the others keeping the colours they wear now.
func set_stick_zone(zone: int, color: int) -> void:
	var t: StickTapeConfig = tape()
	var colors: Array[int] = StickModelRegistry.zone_colors(gear().stick_model, t)
	colors[zone] = color
	t.set_paint(colors)
	set_tape(t)


func pose_code() -> int:
	return FigurePoses.pack(lineup_pose, star_pose)


func team_colors() -> Dictionary:
	return TeamColorRegistry.get_colors(maxi(color_slot, 0), 0)


func build_differs(other: PlayerDraft) -> bool:
	return height != other.height or weight != other.weight or profile != other.profile \
			or curve != other.curve or flex != other.flex or length != other.length


func differs(other: PlayerDraft) -> bool:
	return build_differs(other) or player_name != other.player_name \
			or jersey_number != other.jersey_number or is_left_handed != other.is_left_handed \
			or position != other.position or color_slot != other.color_slot \
			or face_code != other.face_code or tape_code != other.tape_code or gear_code != other.gear_code \
			or title_id != other.title_id or pose_code() != other.pose_code()


# Saves and applies every field that differs from `since`.
func commit(since: PlayerDraft) -> void:
	if player_name != since.player_name:
		PlayerPrefs.player_name = player_name
	if jersey_number != since.jersey_number:
		PlayerPrefs.jersey_number = jersey_number
	if is_left_handed != since.is_left_handed:
		PlayerPrefs.is_left_handed = is_left_handed
	if player_name != since.player_name or jersey_number != since.jersey_number \
			or is_left_handed != since.is_left_handed:
		# GameManager turns local_identity_changed into a live skater update
		# without a respawn.
		NetworkManager.apply_local_identity(player_name, jersey_number, is_left_handed)
	if position != since.position:
		PlayerPrefs.preferred_position = position
		# Peer-map mirror only — the preference is read at the next lobby seat.
		NetworkManager.apply_local_position(position)
	if face_code != since.face_code:
		PlayerPrefs.face_code = face_code
		NetworkManager.apply_local_face(face_code)
	if color_slot != since.color_slot:
		# Writes the pref too; GameManager re-tints the home team and re-rolls
		# away if the two now collide.
		NetworkManager.apply_preferred_color(color_slot)
	if build_differs(since):
		var attrs: PlayerAttributes = attributes()
		PlayerPrefs.set_player_attributes(attrs)
		# The next spawn reads the peer map; the live skater re-applies its
		# multipliers through local_attributes_changed.
		NetworkManager.apply_local_attributes(attrs)
	if tape_code != since.tape_code:
		PlayerPrefs.stick_tape_code = tape_code
		NetworkManager.apply_local_tape(tape_code)
	if gear_code != since.gear_code:
		PlayerPrefs.gear_style_code = gear_code
		NetworkManager.apply_local_gear_style(gear_code)
	if title_id != since.title_id:
		PlayerPrefs.equipped_title = title_id
		NetworkManager.apply_local_title(title_id)
	if pose_code() != since.pose_code():
		PlayerPrefs.pose_code = pose_code()
		NetworkManager.apply_local_poses(pose_code())
	PlayerPrefs.save()
	NetworkManager.share_local_look()
