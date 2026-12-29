#include "native_shot_odds.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/math.hpp>

#include <algorithm>
#include <cmath>

using namespace godot;

namespace mitts {

template <typename T, typename P>
static void copy_out(const P &packed, std::vector<T> &out) {
	out.resize(packed.size());
	for (int64_t i = 0; i < packed.size(); i++) {
		out[i] = (T)packed[i];
	}
}

// The engine's angle_difference (core/math/math_funcs.h), which GDScript calls.
static double angle_difference(double from, double to) {
	const double difference = std::fmod(to - from, Math_TAU);
	return std::fmod(2.0 * difference, Math_TAU) - difference;
}

void NativeShotOdds::set_grid(const PackedFloat64Array &p_row_fwd,
		const PackedInt32Array &p_row_first, const PackedFloat64Array &p_spot_x,
		const PackedInt32Array &p_spot_first, const PackedInt32Array &p_spot_count) {
	copy_out(p_row_fwd, row_fwd);
	copy_out(p_row_first, row_first);
	copy_out(p_spot_x, spot_x);
	copy_out(p_spot_first, spot_first);
	copy_out(p_spot_count, spot_count);
}

void NativeShotOdds::set_cells(const PackedByteArray &p_is_shot_sample,
		const PackedByteArray &p_is_feed, const PackedByteArray &p_one_timer,
		const PackedByteArray &p_stance, const PackedByteArray &p_kind,
		const PackedByteArray &p_in_seal_zone, const PackedFloat32Array &p_offset,
		const PackedFloat32Array &p_velocity, const PackedFloat32Array &p_depth,
		const PackedFloat32Array &p_square, const PackedFloat32Array &p_travel,
		const PackedFloat32Array &p_flight) {
	copy_out(p_is_shot_sample, is_shot_sample);
	copy_out(p_is_feed, is_feed);
	copy_out(p_one_timer, one_timer);
	copy_out(p_stance, stance);
	copy_out(p_kind, kind);
	copy_out(p_in_seal_zone, in_seal_zone);
	copy_out(p_offset, offset);
	copy_out(p_velocity, velocity);
	copy_out(p_depth, depth);
	copy_out(p_square, square);
	copy_out(p_travel, travel);
	copy_out(p_flight, flight);
	cells = (int64_t)kind.size();
	q_cells.resize(cells);
	q_weights.resize(cells);
	q_worst2.resize(cells);
}

void NativeShotOdds::set_odds(const PackedFloat32Array &p_odds,
		const PackedFloat32Array &p_aim_odds, int64_t p_aims_per_cell) {
	copy_out(p_odds, odds);
	copy_out(p_aim_odds, aim_odds);
	aims_per_cell = p_aims_per_cell;
	blend.resize(aims_per_cell);
}

void NativeShotOdds::set_bandwidths(double p_offset, double p_velocity, double p_depth,
		double p_square, double p_travel, double p_flight, double p_min_weight,
		double p_far_share, int64_t p_post_seal_stance) {
	offset_bw = p_offset;
	velocity_bw = p_velocity;
	depth_bw = p_depth;
	square_bw = p_square;
	travel_bw = p_travel;
	flight_bw = p_flight;
	min_weight = p_min_weight;
	far_share = p_far_share;
	post_seal_stance = p_post_seal_stance;
}

// AIShotOdds._bracket over grid[first, end): the index in `grid`.
int NativeShotOdds::bracket(const double *grid, int first, int end, double v) {
	for (int i = end - 2; i > first; i--) {
		if (v >= grid[i]) {
			return i;
		}
	}
	return first;
}

// The engine's lerp (core/math/math_funcs.h), which GDScript's lerpf calls.
static double lerp(double from, double to, double weight) {
	return from + (to - from) * weight;
}

void NativeShotOdds::push(int cell, double w, double worst2) {
	if (q_count >= (int64_t)q_cells.size()) {
		q_cells.resize(q_count + 1);
		q_weights.resize(q_count + 1);
		q_worst2.resize(q_count + 1);
	}
	q_cells[q_count] = cell;
	q_weights[q_count] = (float)w;
	q_worst2[q_count] = (float)worst2;
	q_count++;
}

// AIShotOdds._weigh_spot.
double NativeShotOdds::weigh_spot(int spot, double spot_weight, bool p_is_feed,
		bool p_one_timer, int64_t p_stance, double a, double b, double p_depth,
		double p_square, int64_t p_in_seal_zone, int64_t p_kinds) {
	const double ha = p_is_feed ? travel_bw : offset_bw;
	const double hb = p_is_feed ? flight_bw : velocity_bw;
	const bool has_depth = !std::isnan(p_depth);
	const bool has_square = !std::isnan(p_square);
	const int64_t first = q_count;
	double wsum = 0.0;
	double least_worst2 = INFINITY;
	const int c0 = spot_first[spot];
	const int c1 = c0 + spot_count[spot];
	for (int c = c0; c < c1; c++) {
		double ca;
		double cb;
		if (p_is_feed) {
			if (is_feed[c] == 0 || (one_timer[c] == 1) != p_one_timer) {
				continue;
			}
			ca = travel[c];
			cb = flight[c];
		} else {
			if (is_shot_sample[c] == 0 || stance[c] != p_stance
					|| ((p_kinds >> kind[c]) & 1) == 0) {
				continue;
			}
			if (p_stance == post_seal_stance && in_seal_zone[c] != p_in_seal_zone) {
				continue;
			}
			ca = offset[c];
			cb = velocity[c];
		}
		const double da = (a - ca) / ha;
		const double db = (b - cb) / hb;
		double d2 = da * da + db * db;
		double worst2 = MAX(da * da, db * db);
		if (!p_is_feed) {
			if (has_depth) {
				const double dd = (p_depth - (double)depth[c]) / depth_bw;
				d2 += dd * dd;
				worst2 = MAX(worst2, dd * dd);
			}
			if (has_square) {
				const double ds = angle_difference(square[c], p_square) / square_bw;
				d2 += ds * ds;
				worst2 = MAX(worst2, ds * ds);
			}
		}
		const double w = std::exp(-0.5 * d2);
		push(c, w, worst2);
		wsum += w;
		least_worst2 = MIN(least_worst2, worst2);
	}
	if (q_count == first) {
		return 0.0;
	}
	double share = spot_weight * MIN(wsum, 1.0);
	if (wsum < min_weight) {
		share = spot_weight * min_weight / least_worst2;
		wsum = 0.0;
		for (int64_t j = first; j < q_count; j++) {
			const double w = std::exp(-0.5 * ((double)q_worst2[j] / least_worst2 - 1.0)
					/ (far_share * far_share));
			q_weights[j] = (float)w;
			wsum += w;
		}
	}
	const double scale = share / wsum;
	for (int64_t j = first; j < q_count; j++) {
		q_weights[j] = (float)((double)q_weights[j] * scale);
	}
	return share;
}

// AIShotOdds._weigh, each corner spot bracketed on its own row (._corner).
double NativeShotOdds::weigh(double local_x, double local_y, bool p_is_feed, bool p_one_timer,
		int64_t p_stance, double a, double b, double p_depth, double p_square,
		int64_t p_in_seal_zone, int64_t p_kinds, int64_t pace_a, int64_t pace_b, double pace_t) {
	q_count = 0;
	const int fi = bracket(row_fwd.data(), 0, (int)row_fwd.size(), local_y);
	const double tf = CLAMP((local_y - row_fwd[fi]) / (row_fwd[fi + 1] - row_fwd[fi]),
			0.0, 1.0);
	double total = 0.0;
	for (int corner = 0; corner < 4; corner++) {
		const int row = fi + (corner >> 1);
		const int s = bracket(spot_x.data(), row_first[row], row_first[row + 1], local_x);
		const double tx = CLAMP((local_x - spot_x[s]) / (spot_x[s + 1] - spot_x[s]), 0.0, 1.0);
		// Through float, as the GDScript's Vector2 carries it.
		const double w = (float)(((corner & 1) ? tx : 1.0 - tx) * ((corner >> 1) ? tf : 1.0 - tf));
		if (w <= 0.0) {
			continue;
		}
		total += weigh_spot(s + (corner & 1), w, p_is_feed, p_one_timer, p_stance, a, b, p_depth,
				p_square, p_in_seal_zone, p_kinds);
	}
	if (total <= 0.0) {
		q_count = 0;
		return 0.0;
	}
	double v = 0.0;
	for (int64_t j = 0; j < q_count; j++) {
		const float normalised = (float)((double)q_weights[j] / total);
		q_weights[j] = normalised;
		v += (double)normalised * lerp((double)odds[pace_a * cells + q_cells[j]],
										  (double)odds[pace_b * cells + q_cells[j]], pace_t);
	}
	return MIN(v, 1.0);
}

// AIShotOdds._blend_best (the caller has seen the weighed odds above zero): each
// aim summed over the cells and stored as float, as the GDScript's packed blend.
double NativeShotOdds::blend_best(int64_t pace_a, int64_t pace_b, double pace_t) {
	std::fill(blend.begin(), blend.end(), 0.0f);
	for (int64_t j = 0; j < q_count; j++) {
		const double w = q_weights[j];
		const float *at_a = aim_odds.data() + (pace_a * cells + q_cells[j]) * aims_per_cell;
		const float *at_b = aim_odds.data() + (pace_b * cells + q_cells[j]) * aims_per_cell;
		for (int64_t i = 0; i < aims_per_cell; i++) {
			blend[i] = (float)((double)blend[i]
					+ w * lerp((double)at_a[i], (double)at_b[i], pace_t));
		}
	}
	double best = 0.0;
	for (int64_t i = 0; i < aims_per_cell; i++) {
		best = MAX(best, (double)blend[i]);
	}
	return MIN(best, 1.0);
}

PackedInt32Array NativeShotOdds::get_cells() const {
	PackedInt32Array out;
	out.resize(q_count);
	int32_t *w = out.ptrw();
	for (int64_t j = 0; j < q_count; j++) {
		w[j] = q_cells[j];
	}
	return out;
}

PackedFloat32Array NativeShotOdds::get_weights() const {
	PackedFloat32Array out;
	out.resize(q_count);
	float *w = out.ptrw();
	for (int64_t j = 0; j < q_count; j++) {
		w[j] = q_weights[j];
	}
	return out;
}

void NativeShotOdds::_bind_methods() {
	ClassDB::bind_method(D_METHOD("set_grid", "row_fwd", "row_first", "spot_x", "spot_first",
								 "spot_count"),
			&NativeShotOdds::set_grid);
	ClassDB::bind_method(D_METHOD("set_cells", "is_shot_sample", "is_feed", "one_timer",
								 "stance", "kind", "in_seal_zone", "offset", "velocity",
								 "depth", "square", "travel", "flight"),
			&NativeShotOdds::set_cells);
	ClassDB::bind_method(D_METHOD("set_odds", "odds", "aim_odds", "aims_per_cell"),
			&NativeShotOdds::set_odds);
	ClassDB::bind_method(D_METHOD("set_bandwidths", "offset", "velocity", "depth", "square",
								 "travel", "flight", "min_weight", "far_share",
								 "post_seal_stance"),
			&NativeShotOdds::set_bandwidths);
	ClassDB::bind_method(D_METHOD("weigh", "local_x", "local_y", "is_feed", "one_timer",
								 "stance", "a", "b", "depth", "square", "in_seal_zone",
								 "kinds", "pace_a", "pace_b", "pace_t"),
			&NativeShotOdds::weigh);
	ClassDB::bind_method(D_METHOD("blend_best", "pace_a", "pace_b", "pace_t"),
			&NativeShotOdds::blend_best);
	ClassDB::bind_method(D_METHOD("get_count"), &NativeShotOdds::get_count);
	ClassDB::bind_method(D_METHOD("get_cells"), &NativeShotOdds::get_cells);
	ClassDB::bind_method(D_METHOD("get_weights"), &NativeShotOdds::get_weights);
}

} // namespace mitts
