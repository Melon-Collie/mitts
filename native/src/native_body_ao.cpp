#include "native_body_ao.h"

#include <godot_cpp/core/class_db.hpp>

#include <algorithm>
#include <cmath>
#include <unordered_map>

using namespace godot;

namespace mitts {

namespace {

// TriangleMesh::create's vertex weld.
const float SNAP_M = 0.0001f;
// Math's CMP_EPSILON, which the engine's triangle test reads twice.
const float CMP_EPS = 0.00001f;

// A node's box is grown by this and a nearer hit is looked for this far past
// the nearest so far, so that rounding at a box's wall loses no hit.
const float BOX_SLACK_M = 0.0005f;
const uint32_t LEAF_TRIS = 2;
const int SPLIT_BINS = 12;
const int STACK_DEPTH = 96;

struct WeldKey {
	int32_t x, y, z;
	uint8_t group;
	bool operator==(const WeldKey &p_o) const {
		return x == p_o.x && y == p_o.y && z == p_o.z && group == p_o.group;
	}
};

struct WeldHash {
	size_t operator()(const WeldKey &p_k) const {
		uint64_t h = uint64_t(uint32_t(p_k.x)) * 0x9E3779B97F4A7C15ull;
		h = (h ^ uint32_t(p_k.y)) * 0xC2B2AE3D27D4EB4Full;
		h = (h ^ uint32_t(p_k.z)) * 0x165667B19E3779F9ull;
		return size_t(h ^ (h >> 29) ^ p_k.group);
	}
};

inline float snapped(float p_v) {
	return std::floor(p_v / SNAP_M + 0.5f) * SNAP_M;
}

// Geometry3D::segment_intersects_triangle.
inline bool segment_hits(const Vector3 &p_from, const Vector3 &p_to, const Vector3 &p_v0, const Vector3 &p_v1,
		const Vector3 &p_v2, Vector3 &r_res) {
	const Vector3 rel = p_to - p_from;
	const Vector3 e1 = p_v1 - p_v0;
	const Vector3 e2 = p_v2 - p_v0;
	const Vector3 h = rel.cross(e2);
	const float a = e1.dot(h);
	if (std::fabs(a) < CMP_EPS) {
		return false;
	}
	const float f = 1.0f / a;
	const Vector3 s = p_from - p_v0;
	const float u = f * s.dot(h);
	if (u < 0.0f || u > 1.0f) {
		return false;
	}
	const Vector3 q = s.cross(e1);
	const float v = f * rel.dot(q);
	if (v < 0.0f || u + v > 1.0f) {
		return false;
	}
	const float t = f * e2.dot(q);
	if (t > CMP_EPS && t <= 1.0f) {
		r_res = p_from + rel * t;
		return true;
	}
	return false;
}

} // namespace

void NativeBodyAO::Occluder::build(const Vector3 *p_faces, int p_corners) {
	const uint32_t count = uint32_t(p_corners / 3);
	tris.clear();
	nodes.clear();
	if (count == 0) {
		return;
	}
	std::vector<Vector3> source(size_t(count) * 3);
	for (uint32_t i = 0; i < count * 3; i++) {
		const Vector3 v = p_faces[i];
		source[i] = Vector3(snapped(v.x), snapped(v.y), snapped(v.z));
	}
	std::vector<uint32_t> order(count);
	for (uint32_t t = 0; t < count; t++) {
		order[t] = t;
	}
	nodes.reserve(size_t(count) * 2);
	nodes.emplace_back();
	split(0, order, 0, count, source);
	tris.resize(source.size());
	for (uint32_t t = 0; t < count; t++) {
		for (int c = 0; c < 3; c++) {
			tris[t * 3 + c] = source[order[t] * 3 + c];
		}
	}
}

namespace {

struct Box {
	Vector3 lo = Vector3(1e30f, 1e30f, 1e30f);
	Vector3 hi = Vector3(-1e30f, -1e30f, -1e30f);
	uint32_t count = 0;

	void take(const Vector3 &p_lo, const Vector3 &p_hi) {
		lo = lo.min(p_lo);
		hi = hi.max(p_hi);
		count++;
	}
	// Half its surface, times what it holds: what a ray pays to enter it.
	float cost() const {
		if (count == 0) {
			return 0.0f;
		}
		const Vector3 s = hi - lo;
		return (s.x * s.y + s.y * s.z + s.z * s.x) * float(count);
	}
};

inline void tri_box(const std::vector<Vector3> &p_source, uint32_t p_tri, Vector3 &r_lo, Vector3 &r_hi) {
	r_lo = p_source[p_tri * 3].min(p_source[p_tri * 3 + 1]).min(p_source[p_tri * 3 + 2]);
	r_hi = p_source[p_tri * 3].max(p_source[p_tri * 3 + 1]).max(p_source[p_tri * 3 + 2]);
}

} // namespace

// Bounds triangles [p_from, p_to) of `p_order` in `p_node` and parts them at
// the plane, of SPLIT_BINS an axis, that leaves the two halves the least
// surface to hit; a leaf where no plane parts them.
void NativeBodyAO::Occluder::split(uint32_t p_node, std::vector<uint32_t> &p_order, uint32_t p_from, uint32_t p_to,
		const std::vector<Vector3> &p_source) {
	Box all;
	Box centres;
	for (uint32_t i = p_from; i < p_to; i++) {
		Vector3 lo, hi;
		tri_box(p_source, p_order[i], lo, hi);
		all.take(lo, hi);
		centres.take((lo + hi) * 0.5f, (lo + hi) * 0.5f);
	}
	const Vector3 pad(BOX_SLACK_M, BOX_SLACK_M, BOX_SLACK_M);
	nodes[p_node].lo = all.lo - pad;
	nodes[p_node].hi = all.hi + pad;
	nodes[p_node].first = p_from;
	nodes[p_node].count = p_to - p_from;
	if (p_to - p_from <= LEAF_TRIS) {
		return;
	}
	int best_axis = -1;
	float best_at = 0.0f;
	float best_cost = 1e30f;
	for (int axis = 0; axis < 3; axis++) {
		const float span = centres.hi[axis] - centres.lo[axis];
		if (span <= 0.0f) {
			continue;
		}
		Box bins[SPLIT_BINS];
		for (uint32_t i = p_from; i < p_to; i++) {
			Vector3 lo, hi;
			tri_box(p_source, p_order[i], lo, hi);
			const float centre = (lo[axis] + hi[axis]) * 0.5f;
			const int bin = std::min(SPLIT_BINS - 1, int((centre - centres.lo[axis]) / span * float(SPLIT_BINS)));
			bins[bin].take(lo, hi);
		}
		Box right[SPLIT_BINS];
		Box run;
		for (int bin = SPLIT_BINS - 1; bin > 0; bin--) {
			if (bins[bin].count > 0) {
				run.lo = run.lo.min(bins[bin].lo);
				run.hi = run.hi.max(bins[bin].hi);
				run.count += bins[bin].count;
			}
			right[bin] = run;
		}
		Box left;
		for (int bin = 0; bin < SPLIT_BINS - 1; bin++) {
			if (bins[bin].count > 0) {
				left.lo = left.lo.min(bins[bin].lo);
				left.hi = left.hi.max(bins[bin].hi);
				left.count += bins[bin].count;
			}
			if (left.count == 0 || right[bin + 1].count == 0) {
				continue;
			}
			const float cost = left.cost() + right[bin + 1].cost();
			if (cost < best_cost) {
				best_cost = cost;
				best_axis = axis;
				best_at = centres.lo[axis] + span * float(bin + 1) / float(SPLIT_BINS);
			}
		}
	}
	if (best_axis < 0) {
		return;
	}
	const auto middle = std::partition(p_order.begin() + p_from, p_order.begin() + p_to,
			[&p_source, best_axis, best_at, &centres](uint32_t p_tri) {
				Vector3 lo, hi;
				tri_box(p_source, p_tri, lo, hi);
				const float span = centres.hi[best_axis] - centres.lo[best_axis];
				const float centre = (lo[best_axis] + hi[best_axis]) * 0.5f;
				const int bin = std::min(SPLIT_BINS - 1, int((centre - centres.lo[best_axis]) / span * float(SPLIT_BINS)));
				return centres.lo[best_axis] + span * float(bin + 1) / float(SPLIT_BINS) <= best_at;
			});
	const uint32_t mid = uint32_t(middle - p_order.begin());
	if (mid == p_from || mid == p_to) {
		return;
	}
	const uint32_t left = uint32_t(nodes.size());
	nodes.emplace_back();
	nodes.emplace_back();
	nodes[p_node].first = left;
	nodes[p_node].count = 0;
	split(left, p_order, p_from, mid, p_source);
	split(left + 1, p_order, mid, p_to, p_source);
}

// The share of the segment at which it enters the node's box, or 2 where it
// does not before `p_until`.
float NativeBodyAO::Occluder::enters(const Node &p_node, const Vector3 &p_from, const Vector3 &p_rel,
		const float p_inv[3], float p_until) const {
	float t_in = 0.0f;
	float t_out = p_until;
	for (int axis = 0; axis < 3; axis++) {
		if (p_rel[axis] == 0.0f) {
			if (p_from[axis] < p_node.lo[axis] || p_from[axis] > p_node.hi[axis]) {
				return 2.0f;
			}
			continue;
		}
		float t0 = (p_node.lo[axis] - p_from[axis]) * p_inv[axis];
		float t1 = (p_node.hi[axis] - p_from[axis]) * p_inv[axis];
		if (t0 > t1) {
			std::swap(t0, t1);
		}
		t_in = std::max(t_in, t0);
		t_out = std::min(t_out, t1);
	}
	return t_in > t_out ? 2.0f : t_in;
}

// The hit nearest `p_from`, as TriangleMesh::intersect_segment picks it. The
// nearer child is walked first, so a hit there prunes the further one.
bool NativeBodyAO::Occluder::nearest(const Vector3 &p_from, const Vector3 &p_to, Vector3 &r_point) const {
	if (nodes.empty()) {
		return false;
	}
	const Vector3 rel = p_to - p_from;
	const Vector3 n = rel.normalized();
	const float from_along = n.dot(p_from);
	const float length = rel.length();
	float inv[3];
	for (int axis = 0; axis < 3; axis++) {
		inv[axis] = rel[axis] != 0.0f ? 1.0f / rel[axis] : 0.0f;
	}
	float d = 1e10f;
	// The share of the segment the nearest hit so far lies at, a box's slack on.
	float t_best = 1.0f;
	bool hit = false;
	if (enters(nodes[0], p_from, rel, inv, t_best) > 1.0f) {
		return false;
	}
	uint32_t stack[STACK_DEPTH];
	float stack_in[STACK_DEPTH];
	int depth = 0;
	stack[depth] = 0;
	stack_in[depth++] = 0.0f;
	while (depth > 0) {
		depth--;
		if (stack_in[depth] > t_best) {
			continue;
		}
		const Node &node = nodes[stack[depth]];
		if (node.count == 0) {
			const float a = enters(nodes[node.first], p_from, rel, inv, t_best);
			const float b = enters(nodes[node.first + 1], p_from, rel, inv, t_best);
			if (depth + 2 > STACK_DEPTH) {
				continue;
			}
			const uint32_t near_child = a <= b ? node.first : node.first + 1;
			const uint32_t far_child = a <= b ? node.first + 1 : node.first;
			if (std::max(a, b) <= 1.0f) {
				stack[depth] = far_child;
				stack_in[depth++] = std::max(a, b);
			}
			if (std::min(a, b) <= 1.0f) {
				stack[depth] = near_child;
				stack_in[depth++] = std::min(a, b);
			}
			continue;
		}
		for (uint32_t t = node.first; t < node.first + node.count; t++) {
			Vector3 res;
			if (segment_hits(p_from, p_to, tris[t * 3], tris[t * 3 + 1], tris[t * 3 + 2], res)) {
				const float nd = n.dot(res);
				if (nd < d) {
					d = nd;
					r_point = res;
					hit = true;
					t_best = std::min(1.0f, (d - from_along + BOX_SLACK_M) / length);
				}
			}
		}
	}
	return hit;
}

void NativeBodyAO::cast(const Vector3 *p_points, const Vector3 *p_facings, const uint8_t *p_groups, int p_count,
		float p_reach, float p_bias, float p_floor, int p_rings, int p_rays_a_ring, float *r_open) {
	// The rays' tilts and turns, the same for every point.
	const int rays = p_rings * p_rays_a_ring;
	std::vector<float> up(rays), out(rays), side_a(rays), side_b(rays);
	const double tau = 6.283185307179586;
	for (int ring = 0; ring < p_rings; ring++) {
		const double sin_tilt = std::sqrt((double(ring) + 0.5) / double(p_rings));
		const double cos_tilt = std::sqrt(1.0 - sin_tilt * sin_tilt);
		for (int k = 0; k < p_rays_a_ring; k++) {
			const double turn = tau * (double(k) + 0.5 * double(ring)) / double(p_rays_a_ring);
			const int ray = ring * p_rays_a_ring + k;
			up[ray] = float(cos_tilt);
			out[ray] = float(sin_tilt);
			side_a[ray] = float(std::cos(turn));
			side_b[ray] = float(std::sin(turn));
		}
	}
	for (int i = 0; i < p_count; i++) {
		const Occluder &occluder = occluders[p_groups[i] != 0 ? 1 : 0];
		if (occluder.nodes.empty()) {
			r_open[i] = 1.0f;
			continue;
		}
		const Vector3 n = p_facings[i];
		const Vector3 across = n.cross(std::fabs(n.y) < 0.9f ? Vector3(0, 1, 0) : Vector3(1, 0, 0)).normalized();
		const Vector3 along = n.cross(across);
		const Vector3 from = p_points[i] + n * p_bias;
		double shut = 0.0;
		for (int ray = 0; ray < rays; ray++) {
			const Vector3 dir = n * up[ray] + (across * side_a[ray] + along * side_b[ray]) * out[ray];
			Vector3 point;
			if (occluder.nearest(from, from + dir * p_reach, point)) {
				shut += 1.0 - double(from.distance_to(point)) / double(p_reach);
			}
		}
		r_open[i] = float(1.0 + (double(p_floor) - 1.0) * (shut / double(rays)));
	}
}

PackedColorArray NativeBodyAO::bake(const PackedColorArray &p_colors, const PackedVector3Array &p_verts, const PackedVector3Array &p_normals,
		const PackedVector2Array &p_zones, const PackedInt32Array &p_indices, const PackedByteArray &p_arm_zone,
		const PackedByteArray &p_unshaded_zone, float p_weld_per_m, float p_reach, float p_bias, float p_floor,
		int p_rings, int p_rays_a_ring) {
	PackedColorArray out = p_colors;
	const int count = int(p_verts.size());
	if (p_colors.size() != count || p_normals.size() != count || p_zones.size() != count || p_rings <= 0 || p_rays_a_ring <= 0) {
		return out;
	}
	const Vector3 *verts = p_verts.ptr();
	const Vector3 *normals = p_normals.ptr();
	const Vector2 *zones = p_zones.ptr();
	const int32_t *indices = p_indices.ptr();
	const int zone_count = int(std::min(p_arm_zone.size(), p_unshaded_zone.size()));
	std::vector<uint8_t> arm(count), unshaded(count);
	for (int i = 0; i < count; i++) {
		const int zone = int(std::round(zones[i].x));
		const bool known = zone >= 0 && zone < zone_count;
		arm[i] = known && p_arm_zone[zone] != 0 ? 1 : 0;
		unshaded[i] = known && p_unshaded_zone[zone] != 0 ? 1 : 0;
	}
	// A triangle is its first corner's group.
	std::vector<Vector3> faces[2];
	const int index_count = int(p_indices.size()) / 3 * 3;
	for (int t = 0; t < index_count; t += 3) {
		if (indices[t] < 0 || indices[t] >= count || indices[t + 1] < 0 || indices[t + 1] >= count
				|| indices[t + 2] < 0 || indices[t + 2] >= count) {
			return out;
		}
		std::vector<Vector3> &group = faces[arm[indices[t]]];
		for (int c = 0; c < 3; c++) {
			group.push_back(verts[indices[t + c]]);
		}
	}
	for (int g = 0; g < 2; g++) {
		occluders[g].build(faces[g].data(), int(faces[g].size()));
	}
	// Corners at one place and of one group share a point, facing their
	// normals' sum.
	std::unordered_map<WeldKey, int, WeldHash> slot_of;
	slot_of.reserve(size_t(count));
	std::vector<int> slots(count);
	std::vector<Vector3> sums;
	std::vector<int> first;
	for (int i = 0; i < count; i++) {
		const Vector3 p = verts[i] * p_weld_per_m;
		const WeldKey key = { int32_t(std::round(p.x)), int32_t(std::round(p.y)), int32_t(std::round(p.z)), arm[i] };
		const auto found = slot_of.find(key);
		if (found == slot_of.end()) {
			slot_of.emplace(key, int(sums.size()));
			slots[i] = int(sums.size());
			sums.push_back(normals[i]);
			first.push_back(-1);
		} else {
			slots[i] = found->second;
			sums[found->second] += normals[i];
		}
		// The reference casts from the first corner it shades, and falls back
		// on that corner's own normal.
		if (!unshaded[i] && first[slots[i]] < 0) {
			first[slots[i]] = i;
		}
	}
	std::vector<Vector3> points, facings;
	std::vector<uint8_t> groups;
	std::vector<int> cast_of(sums.size(), -1);
	for (size_t s = 0; s < sums.size(); s++) {
		if (first[s] < 0) {
			continue;
		}
		const Vector3 facing = sums[s].normalized();
		cast_of[s] = int(points.size());
		points.push_back(verts[first[s]]);
		facings.push_back(facing == Vector3() ? normals[first[s]] : facing);
		groups.push_back(arm[first[s]]);
	}
	std::vector<float> shade(points.size());
	cast(points.data(), facings.data(), groups.data(), int(points.size()), p_reach, p_bias, p_floor, p_rings,
			p_rays_a_ring, shade.data());
	Color *colors = out.ptrw();
	for (int i = 0; i < count; i++) {
		colors[i].a = unshaded[i] ? 1.0f : shade[cast_of[slots[i]]];
	}
	return out;
}

void NativeBodyAO::_bind_methods() {
	ClassDB::bind_method(D_METHOD("bake", "colors", "verts", "normals", "zones", "indices", "arm_zone", "unshaded_zone", "weld_per_m",
								 "reach", "bias", "floor", "rings", "rays_a_ring"),
			&NativeBodyAO::bake);
}

} // namespace mitts
