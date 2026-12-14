class_name ReplayEffectClock
extends RefCounted

# Stops and clears the particle emitters of a replay whose clock the viewer
# controls. Particles simulate on wall time whatever the replay's clock does,
# so a paused frame keeps spraying and a seek leaves the old moment's spray
# hanging over the new one.
#
# A held emitter that is no longer emitting still expires on wall time
# (CPUParticles3D stops drawing once it has been idle for its lifetime), so a
# one-shot burst caught by a long pause is gone when play resumes.

const _RATE_META: StringName = &"replay_effect_rate"


static func collect(root: Node) -> Array[Node]:
	var found: Array[Node] = root.find_children("*", "GPUParticles3D", true, false)
	found.append_array(root.find_children("*", "CPUParticles3D", true, false))
	return found


# Held emitters simulate at rate zero; released, at the rate they were built
# with.
static func set_held(emitters: Array[Node], held: bool) -> void:
	for emitter: Node in emitters:
		if not is_instance_valid(emitter):
			continue
		if held:
			if not emitter.has_meta(_RATE_META):
				emitter.set_meta(_RATE_META, emitter.get("speed_scale"))
			emitter.set("speed_scale", 0.0)
		elif emitter.has_meta(_RATE_META):
			emitter.set("speed_scale", emitter.get_meta(_RATE_META))
			emitter.remove_meta(_RATE_META)


# Drops every live particle. restart() is the one call that does, and it also
# starts the emitter, so each is put back as it was: a continuous emitter keeps
# running, a spent one-shot stays spent.
static func clear(emitters: Array[Node]) -> void:
	for emitter: Node in emitters:
		if not is_instance_valid(emitter):
			continue
		var was_emitting: bool = emitter.get("emitting")
		var one_shot: bool = emitter.get("one_shot")
		emitter.call("restart")
		emitter.set("emitting", was_emitting and not one_shot)
