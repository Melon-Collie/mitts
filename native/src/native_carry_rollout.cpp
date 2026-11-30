#include "native_carry_rollout.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>

#include <cmath>

using namespace godot;

namespace mitts {

// GDScript's sign() on a float.
static double signd(double x) {
	return x > 0.0 ? 1.0 : (x < 0.0 ? -1.0 : 0.0);
}

// The engine's smoothstep (core/math/math_funcs.h), which GDScript calls; the
// godot-cpp one differs when the edges coincide.
static double smoothstep(double from, double to, double s) {
	if (Math::is_equal_approx(from, to)) {
		if (from <= to) {
			return s <= from ? 0.0 : 1.0;
		}
		return s <= to ? 1.0 : 0.0;
	}
	const double x = CLAMP((s - from) / (to - from), 0.0, 1.0);
	return x * x * (3.0 - 2.0 * x);
}

void NativeCarryRollout::set_geometry(double p_inner_half_width, double p_inner_half_length,
		double p_inner_corner_radius, double p_corner_center_x, double p_corner_center_z,
		double p_goal_line_z, double p_net_depth, double p_net_back_half_width) {
	inner_half_width = p_inner_half_width;
	inner_half_length = p_inner_half_length;
	inner_corner_radius = p_inner_corner_radius;
	corner_center_x = p_corner_center_x;
	corner_center_z = p_corner_center_z;
	goal_line_z = p_goal_line_z;
	net_depth = p_net_depth;
	net_back_half_width = p_net_back_half_width;
}

void NativeCarryRollout::set_moves(double p_soft_turn_rad, double p_hard_turn_rad,
		double p_tick_dt, int64_t p_ticks, int64_t p_samples_per_move) {
	soft_turn_rad = p_soft_turn_rad;
	hard_turn_rad = p_hard_turn_rad;
	tick_dt = p_tick_dt;
	ticks = p_ticks;
	samples_per_move = MAX(p_samples_per_move, (int64_t)1);
	end_pos.resize(MOVE_COUNT);
	end_vel.resize(MOVE_COUNT);
	end_facing.resize(MOVE_COUNT);
	end_turn_rate.resize(MOVE_COUNT);
	samples.resize(MOVE_COUNT * samples_per_move);
}

void NativeCarryRollout::set_stance(double p_window_s, double p_cut_max_rad,
		double p_release_fraction, double p_max_turn_rate, double p_square_blend) {
	stance_window_s = p_window_s;
	stance_cut_max_rad = p_cut_max_rad;
	stance_release_fraction = p_release_fraction;
	max_turn_rate = p_max_turn_rate;
	stance_square_blend = p_square_blend;
}

String NativeCarryRollout::configure(Object *caps) {
	ERR_FAIL_NULL_V(caps, String("null caps"));
	String missing;
	const Variant movement = caps->get(StringName("movement"));
	if (movement.get_type() != Variant::OBJECT) {
		missing += "movement ";
	} else {
		missing += load_movement_tunables((Object *)movement, move_cfg);
	}
	const Variant facing_rules = caps->get(StringName("facing_rules"));
	if (facing_rules.get_type() != Variant::OBJECT) {
		missing += "facing_rules ";
	} else {
		Object *fr = (Object *)facing_rules;
#define X(name)                                                    \
	{                                                              \
		const Variant v = fr->get(StringName(#name));              \
		if (v.get_type() == Variant::NIL) {                        \
			missing += #name " ";                                  \
		} else {                                                   \
			facing_cfg.name = (double)v;                           \
		}                                                          \
	}
		MITTS_FACING_TUNABLES(X)
#undef X
	}
	const Variant carry_rules = caps->get(StringName("carry_facing_rules"));
	if (carry_rules.get_type() != Variant::OBJECT) {
		missing += "carry_facing_rules ";
	} else {
		Object *cr = (Object *)carry_rules;
		const Variant fore = cr->get(StringName("forehand_edge_rad"));
		const Variant back = cr->get(StringName("backhand_edge_rad"));
		const Variant yield = cr->get(StringName("forehand_yield_rad"));
		if (fore.get_type() == Variant::NIL || back.get_type() == Variant::NIL
				|| yield.get_type() == Variant::NIL) {
			missing += "carry_facing_rules.edges ";
		} else {
			carry_forehand_edge_rad = (double)fore;
			carry_backhand_edge_rad = (double)back;
			carry_forehand_yield_rad = (double)yield;
		}
	}
#define X(name)                                                    \
	{                                                              \
		const Variant v = caps->get(StringName(#name));            \
		if (v.get_type() == Variant::NIL) {                        \
			missing += #name " ";                                  \
		} else {                                                   \
			body.name = (double)v;                                 \
		}                                                          \
	}
	MITTS_ROLLOUT_BODY_TUNABLES(X)
#undef X
	const Variant lefty = caps->get(StringName("is_left_handed"));
	if (lefty.get_type() != Variant::BOOL) {
		missing += "is_left_handed ";
	} else {
		is_left_handed = (bool)lefty;
	}
	return missing;
}

// GameRules.clamp_to_rink_inner.
Vector2 NativeCarryRollout::clamp_to_rink_inner(const Vector2 &world_xz, double margin) const {
	const double half_w = inner_half_width - margin;
	const double half_l = inner_half_length - margin;
	const double corner_r = inner_corner_radius - margin;
	const double ax = Math::abs((double)world_xz.x);
	const double az = Math::abs((double)world_xz.y);
	if (ax > corner_center_x && az > corner_center_z) {
		const double dx = ax - corner_center_x;
		const double dz = az - corner_center_z;
		const double dist = Math::sqrt(dx * dx + dz * dz);
		if (dist > corner_r) {
			const double scale = corner_r / dist;
			return Vector2((real_t)(signd(world_xz.x) * (corner_center_x + dx * scale)),
					(real_t)(signd(world_xz.y) * (corner_center_z + dz * scale)));
		}
	} else {
		if (ax > half_w) {
			return Vector2((real_t)(signd(world_xz.x) * half_w), world_xz.y);
		}
		if (az > half_l) {
			return Vector2(world_xz.x, (real_t)(signd(world_xz.y) * half_l));
		}
	}
	return world_xz;
}

// GameRules.push_out_of_net.
Vector2 NativeCarryRollout::push_out_of_net(const Vector2 &world_xz, double radius) const {
	const double az = Math::abs((double)world_xz.y);
	const double x = world_xz.x;
	const double end_sign = signd(world_xz.y);
	const double lo_z = goal_line_z;
	const double hi_z = goal_line_z + net_depth;
	if (az <= lo_z - radius || az >= hi_z + radius || Math::abs(x) >= net_back_half_width + radius) {
		return world_xz;
	}
	const Vector2 near((real_t)CLAMP(x, -net_back_half_width, net_back_half_width),
			(real_t)CLAMP(az, lo_z, hi_z));
	const Vector2 off = Vector2((real_t)x, (real_t)az) - near;
	if (off != Vector2()) {
		const double d = off.length();
		if (d >= radius) {
			return world_xz;
		}
		const Vector2 out = near + off * (real_t)(radius / d);
		return Vector2(out.x, (real_t)(end_sign * (double)out.y));
	}
	const double pen_front = az - lo_z + radius;
	const double pen_back = hi_z - az + radius;
	const double pen_left = x + net_back_half_width + radius;
	const double pen_right = net_back_half_width - x + radius;
	const double min_pen = MIN(MIN(pen_front, pen_back), MIN(pen_left, pen_right));
	if (min_pen == pen_front) {
		return Vector2((real_t)x, (real_t)(end_sign * (lo_z - radius)));
	}
	if (min_pen == pen_back) {
		return Vector2((real_t)x, (real_t)(end_sign * (hi_z + radius)));
	}
	if (min_pen == pen_left) {
		return Vector2((real_t)(-net_back_half_width - radius), world_xz.y);
	}
	return Vector2((real_t)(net_back_half_width + radius), world_xz.y);
}

// AISteering.stance_cuts_onto over _stance_out_turns.
bool NativeCarryRollout::stance_cuts_onto(const Vector2 &dir, const Vector3 &v,
		double upright_lateral_accel, bool was_holding) const {
	const Vector2 velocity(v.x, v.z);
	const double speed = velocity.length();
	if (speed < 0.01 || dir.length_squared() < 0.0001 || stance_window_s <= 0.0) {
		return false;
	}
	if (upright_lateral_accel >= speed * max_turn_rate) {
		return false;
	}
	const double turn = Math::abs((double)velocity.angle_to(dir));
	if (turn > stance_cut_max_rad) {
		return false;
	}
	const double required = turn / stance_window_s;
	const double upright_rate = upright_lateral_accel / speed;
	return required > upright_rate * (was_holding ? stance_release_fraction : 1.0);
}

// FacingRules.reach_edge.
double NativeCarryRollout::reach_edge(const Vector2 &facing, const Vector2 &dir,
		double forehand_edge, double backhand_edge) const {
	const double forehand_sign = is_left_handed ? -1.0 : 1.0;
	if (signd(facing.angle_to(dir)) == forehand_sign) {
		return forehand_edge;
	}
	return backhand_edge;
}

// FacingRules._line_share.
double NativeCarryRollout::line_share(const Vector2 &f, const Vector2 &line, const Vector2 &cur,
		double speed, bool stance) const {
	double share = Math::abs((double)f.angle_to(line)) <= Math::abs((double)f.angle_to(cur))
			? smoothstep(facing_cfg.hold_min_speed, facing_cfg.hold_full_speed, speed)
			: smoothstep(facing_cfg.engage_min_speed, facing_cfg.engage_full_speed, speed);
	if (stance) {
		share = MIN(share, smoothstep(facing_cfg.stance_square_max_speed - stance_square_blend,
				facing_cfg.stance_square_max_speed, speed));
	}
	return share;
}

// FacingRules.turn_rate: a turn takes up its rate at most `max_accel`, and gives
// it up at once.
static double turn_rate_step(double prev_rate, double wanted_rate, double max_accel,
		double delta) {
	const double from = prev_rate * wanted_rate > 0.0 ? prev_rate : 0.0;
	if (Math::abs(wanted_rate) <= Math::abs(from)) {
		return wanted_rate;
	}
	const double reach = max_accel * delta;
	return wanted_rate > from ? MIN(from + reach, wanted_rate) : MAX(from - reach, wanted_rate);
}

// AICarryRollout._face over FacingRules.solve / reach_edge / turned_toward /
// yield_on_forehand and
// BoardPlayRules.board_proximity / board_shield_facing.
Vector2 NativeCarryRollout::face(const Vector2 &f, const Vector2 &cur, const Vector3 &v,
		const Vector3 &p, bool braking, bool stance, double step, bool has_puck,
		bool shield) const {
	const double fore = facing_cfg.forehand_edge_rad;
	const double back = facing_cfg.backhand_edge_rad;
	Vector2 target = cur;
	const Vector2 velocity(v.x, v.z);
	const double speed = velocity.length();
	if (!braking && speed >= 0.001) {
		const Vector2 travel = velocity / (real_t)speed;
		Vector2 line = f.dot(travel) >= 0.0 ? travel : -travel;
		double share = line_share(f, line, cur, speed, stance);
		const double off_line = line.angle_to(cur);
		const double turned = MAX((double)line.angle_to(f) * signd(off_line)
				- (1.0 - share) * Math::abs(off_line), 0.0);
		const double edge = has_puck
				? reach_edge(line, cur, carry_forehand_edge_rad, carry_backhand_edge_rad)
				: reach_edge(line, cur, fore, back);
		if (Math::abs(off_line) + MIN(turned, facing_cfg.pivot_commit_rad) > edge) {
			line = -line;
			share = line_share(f, line, cur, speed, stance);
		}
		if (share > 0.0) {
			target = cur.slerp(line, (real_t)share);
		}
	}
	const bool behind = Math::abs((double)f.angle_to(cur)) >= reach_edge(f, cur, fore, back);
	if (shield) {
		Vector2 proximity;
		const double probe = body.board_shield_probe;
		if (probe > 0.0) {
			const Vector2 pos_xz(p.x, p.z);
			const Vector2 correction = clamp_to_rink_inner(pos_xz, probe) - pos_xz;
			const double depth = correction.length();
			if (depth >= 0.0001) {
				proximity = correction * (real_t)(CLAMP(depth / probe, 0.0, 1.0) / depth);
			}
		}
		const double closeness = proximity.length();
		const double max_turn = body.board_shield_max_rad;
		if (!(closeness < 0.0001 || max_turn <= 0.0 || target.length_squared() < 0.0001)) {
			const Vector2 inward = proximity / (real_t)closeness;
			if (target.dot(inward) < 0.0) {
				Vector2 along(-inward.y, inward.x);
				if (target.dot(along) < 0.0) {
					along = -along;
				}
				const double turn = target.angle_to(along);
				target = target.rotated((real_t)(CLAMP(turn, -max_turn, max_turn) * closeness))
								 .normalized();
			}
		}
	}
	// FacingRules.turned_toward.
	Vector2 turned;
	double turn = f.angle_to(target);
	if (behind || Math::abs(turn) >= reach_edge(f, target, fore, back)) {
		// FacingRules.turn_round_angle.
		if (turn * (double)f.angle_to(cur) < 0.0) {
			turn -= signd(turn) * Math_TAU;
		}
	}
	const double ratio = step < 0.5 ? step / (1.0 - step) : 1.0;
	if (Math::abs(turn) > Math::acos(-ratio)) {
		turned = f.rotated((real_t)(signd(turn) * MIN(Math::asin(ratio), Math::abs(turn))));
	} else {
		const Vector2 chord = f.lerp(target, (real_t)step);
		turned = (double)chord.length_squared() < 0.00000001
				? f.rotated((real_t)(turn * MIN(step, 1.0)))
				: chord.normalized();
	}
	if (has_puck) {
		// FacingRules.yield_on_forehand.
		const double fore_sign = is_left_handed ? -1.0 : 1.0;
		const double past = (double)turned.angle_to(cur) * fore_sign - carry_forehand_yield_rad;
		if (past > 0.0) {
			turned = turned.rotated((real_t)(past * fore_sign));
		}
	}
	return turned;
}

// GameRules.distance_to_rink_inner.
double NativeCarryRollout::distance_to_rink_inner(const Vector2 &world_xz) const {
	const double qx = Math::abs((double)world_xz.x) - corner_center_x;
	const double qz = Math::abs((double)world_xz.y) - corner_center_z;
	const double ox = qx > 0.0 ? qx : 0.0;
	const double oz = qz > 0.0 ? qz : 0.0;
	const double inside = qx > qz ? qx : qz;
	return inner_corner_radius - Math::sqrt(ox * ox + oz * oz) - (inside < 0.0 ? inside : 0.0);
}

// GameRules.ray_to_rink_inner.
double NativeCarryRollout::ray_to_rink_inner(const Vector2 &origin_xz, const Vector2 &dir_xz,
		double margin) const {
	if ((double)dir_xz.length_squared() < 0.000001) {
		return INFINITY;
	}
	const double half_w = inner_half_width - margin;
	const double half_l = inner_half_length - margin;
	const double corner_r = inner_corner_radius - margin;
	const double dx = dir_xz.x;
	const double dz = dir_xz.y;
	double t = INFINITY;
	if (Math::abs(dx) > 0.000001) {
		const double wall_x = dx > 0.0 ? half_w : -half_w;
		t = (wall_x - (double)origin_xz.x) / dx;
	}
	if (Math::abs(dz) > 0.000001) {
		const double wall_z = dz > 0.0 ? half_l : -half_l;
		const double tz = (wall_z - (double)origin_xz.y) / dz;
		t = tz < t ? tz : t;
	}
	if (std::isinf(t)) {
		return INFINITY;
	}
	const double hx = (double)origin_xz.x + dx * t;
	const double hz = (double)origin_xz.y + dz * t;
	if (Math::abs(hx) > corner_center_x && Math::abs(hz) > corner_center_z) {
		const double mx = (double)origin_xz.x - signd(hx) * corner_center_x;
		const double mz = (double)origin_xz.y - signd(hz) * corner_center_z;
		const double b = mx * dx + mz * dz;
		const double c = mx * mx + mz * mz - corner_r * corner_r;
		const double disc = b * b - c;
		if (disc > 0.0) {
			const double far = -b + Math::sqrt(disc);
			t = far < t ? far : t;
		}
	}
	return t > 0.0 ? t : 0.0;
}

// BoardCheckRules.outward_at.
Vector2 NativeCarryRollout::board_outward_at(const Vector2 &xz) const {
	const double qx = Math::abs((double)xz.x) - corner_center_x;
	const double qz = Math::abs((double)xz.y) - corner_center_z;
	if (qx > 0.0 && qz > 0.0) {
		const Vector2 centre((real_t)(signd(xz.x) * corner_center_x),
				(real_t)(signd(xz.y) * corner_center_z));
		return (xz - centre).normalized();
	}
	if (inner_half_width - Math::abs((double)xz.x) < inner_half_length - Math::abs((double)xz.y)) {
		return Vector2((real_t)signd(xz.x), 0.0);
	}
	return Vector2(0.0, (real_t)signd(xz.y));
}

// AIBoardBrakeRead.crashes.
bool NativeCarryRollout::crashes_into_boards(const Vector3 &pos, const Vector2 &velocity_xz,
		double radius, double margin, double stop_decel) const {
	const double speed = velocity_xz.length();
	if (speed <= brace_speed) {
		return false;
	}
	const Vector2 p(pos.x, pos.z);
	if (distance_to_rink_inner(p) - radius >= margin
			+ (speed * speed - brace_speed * brace_speed) / (2.0 * stop_decel)) {
		return false;
	}
	const Vector2 dir = velocity_xz / (real_t)speed;
	const double room = ray_to_rink_inner(p, dir, radius);
	if (std::isinf(room)) {
		return false;
	}
	const double into = velocity_xz.dot(board_outward_at(p + dir * (real_t)room));
	if (into <= brace_speed) {
		return false;
	}
	const double braced = speed * brace_speed / into;
	const double shortfall = room - margin;
	return speed * speed - braced * braced > 2.0 * stop_decel * (shortfall > 0.0 ? shortfall : 0.0);
}

void NativeCarryRollout::set_board_brake(double p_brace_speed, double p_engage_margin,
		double p_release_margin) {
	brace_speed = p_brace_speed;
	brake_engage_margin = p_engage_margin;
	brake_release_margin = p_release_margin;
}

// AICarryRollout._roll.
void NativeCarryRollout::roll(int m, const Vector2 &stick, const Vector2 &cursor, bool braking,
		const Vector3 &pos, const Vector3 &vel, const Vector2 &facing, double turn_rate,
		bool has_puck, int64_t step_ticks) {
	const double drag = braking ? body.facing_drag_speed_braking : body.facing_drag_speed;
	const double radius = body.body_radius;
	const double dt = tick_dt * (double)step_ticks;
	const double contain_x = inner_half_width - radius;
	const double shield_x = inner_half_width - body.board_shield_probe;
	const int64_t ticks_per_sample = ticks / samples_per_move;
	const double upright = move_cfg.turn_accel * move_cfg.lateral_grip;
	Vector3 p = pos;
	Vector3 v = vel;
	Vector2 f = facing;
	double rate = turn_rate;
	bool touched = false;
	bool stance = false;
	bool walled = false;
	for (int64_t i = step_ticks - 1; i < ticks; i += step_ticks) {
		walled = !braking && crashes_into_boards(p, Vector2(v.x, v.z), radius,
				walled ? brake_release_margin : brake_engage_margin, move_cfg.stop_decel);
		const bool stop = braking || walled;
		stance = !stop && stance_cuts_onto(stick, v, upright, stance);
		// AICarryRollout._roll: a brake is skated as a stop, its stick dropped.
		v = movement_step(move_cfg, v, stop ? Vector2() : stick,
				Math::atan2((double)-f.x, (double)-f.y), has_puck,
				stop, dt, stance ? POSTURE_STANCE : POSTURE_UPRIGHT, move_cfg.thrust, 1.0);
		v.y = 0.0;
		const bool between_arcs = Math::abs((double)p.z) <= corner_center_z;
		const Vector2 turned = face(f, cursor, v, p, stop, stance,
				(stop ? body.facing_drag_speed_braking : drag) * dt, has_puck,
				has_puck && !(between_arcs && Math::abs((double)p.x) <= shield_x));
		rate = turn_rate_step(rate, (double)f.angle_to(turned) / dt,
				body.facing_turn_accel_max, dt);
		f = f.rotated((real_t)(rate * dt));
		p += v * (real_t)dt;
		const bool on_sample = (i + 1) % ticks_per_sample == 0;
		if (Math::abs((double)p.z) <= corner_center_z && Math::abs((double)p.x) <= contain_x) {
			if (on_sample) {
				samples.set(m * samples_per_move + (i + 1) / ticks_per_sample - 1, p);
			}
			continue;
		}
		const Vector2 xz(p.x, p.z);
		const Vector2 held = push_out_of_net(clamp_to_rink_inner(xz, radius), radius);
		if (xz.distance_squared_to(held) > 1e-6) {
			const Vector2 out_dir = (held - xz).normalized();
			Vector2 vxz(v.x, v.z);
			const double into = vxz.dot(out_dir);
			if (into < 0.0) {
				vxz -= out_dir * (real_t)into;
				v.x = vxz.x;
				v.z = vxz.y;
			}
			p.x = held.x;
			p.z = held.y;
			touched = true;
		}
		if (on_sample) {
			samples.set(m * samples_per_move + (i + 1) / ticks_per_sample - 1, p);
		}
	}
	end_pos.set(m, p);
	end_vel.set(m, v);
	end_facing.set(m, f);
	end_turn_rate.set(m, rate);
	if (touched) {
		touched_mask |= (int64_t)1 << m;
	}
}

// AICarryRollout.roll_all with _set_move.
void NativeCarryRollout::roll_all(const Vector3 &pos, const Vector3 &vel, const Vector2 &facing,
		const Vector2 &toward, bool has_puck, int64_t step_ticks, double turn_rate) {
	touched_mask = 0;
	const int64_t st = MAX(step_ticks, (int64_t)1);
	for (int m = 0; m < MOVE_COUNT; m++) {
		Vector2 stick = toward;
		bool braking = false;
		switch (m) {
			case SOFT_LEFT:
				stick = toward.rotated((real_t)-soft_turn_rad);
				break;
			case SOFT_RIGHT:
				stick = toward.rotated((real_t)soft_turn_rad);
				break;
			case HARD_LEFT:
				stick = toward.rotated((real_t)-hard_turn_rad);
				break;
			case HARD_RIGHT:
				stick = toward.rotated((real_t)hard_turn_rad);
				break;
			case BRAKE:
				braking = true;
				break;
			case CUT_BACK:
				stick = -toward;
				break;
			case COAST:
				stick = Vector2();
				break;
			default:
				break;
		}
		const Vector2 cursor = (m == BRAKE || m == CUT_BACK || m == COAST) ? toward : stick;
		roll(m, stick, cursor, braking, pos, vel, facing, turn_rate, has_puck, st);
	}
}

void NativeCarryRollout::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_geometry", "inner_half_width", "inner_half_length",
			"inner_corner_radius", "corner_center_x", "corner_center_z", "goal_line_z",
			"net_depth", "net_back_half_width"),
			&NativeCarryRollout::set_geometry);
	ClassDB::bind_method(D_METHOD("set_moves", "soft_turn_rad", "hard_turn_rad", "tick_dt",
			"ticks", "samples_per_move"),
			&NativeCarryRollout::set_moves);
	ClassDB::bind_method(D_METHOD("set_stance", "window_s", "cut_max_rad", "release_fraction",
			"max_turn_rate", "square_blend"),
			&NativeCarryRollout::set_stance);
	ClassDB::bind_method(D_METHOD("configure", "caps"), &NativeCarryRollout::configure);
	ClassDB::bind_method(D_METHOD("roll_all", "pos", "vel", "facing", "toward", "has_puck",
			"step_ticks", "turn_rate"),
			&NativeCarryRollout::roll_all);
	ClassDB::bind_method(D_METHOD("get_end_pos"), &NativeCarryRollout::get_end_pos);
	ClassDB::bind_method(D_METHOD("get_end_vel"), &NativeCarryRollout::get_end_vel);
	ClassDB::bind_method(D_METHOD("get_end_facing"), &NativeCarryRollout::get_end_facing);
	ClassDB::bind_method(D_METHOD("get_end_turn_rate"), &NativeCarryRollout::get_end_turn_rate);
	ClassDB::bind_method(D_METHOD("get_samples"), &NativeCarryRollout::get_samples);
	ClassDB::bind_method(D_METHOD("get_touched_mask"), &NativeCarryRollout::get_touched_mask);
	ClassDB::bind_method(D_METHOD("get_move_count"), &NativeCarryRollout::get_move_count);
	ClassDB::bind_method(D_METHOD("set_board_brake", "brace_speed", "engage_margin",
			"release_margin"), &NativeCarryRollout::set_board_brake);
}

} // namespace mitts
