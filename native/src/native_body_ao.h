#pragma once

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_color_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_vector2_array.hpp>
#include <godot_cpp/variant/packed_vector3_array.hpp>
#include <godot_cpp/variant/vector3.hpp>

#include <cstdint>
#include <vector>

namespace mitts {

// BodyAmbientOcclusion.bake (Scripts/actors/body_ambient_occlusion.gd), which
// stays the reference. It touches no tick: a body mesh is shaded once, when it
// is first worn, and that one frame is what this is for.
//
// The reference casts through the engine's TriangleMesh, so the triangle test
// here is the engine's own (Geometry3D::segment_intersects_triangle, its
// epsilons included) over vertices snapped as TriangleMesh::create snaps them.
// tests/unit/actors/test_native_body_ao_parity.gd holds the two together.
class NativeBodyAO : public godot::RefCounted {
	GDCLASS(NativeBodyAO, godot::RefCounted)

	struct Node {
		godot::Vector3 lo, hi;
		// A leaf holds triangles [first, first + count); a branch's children
		// are `first` and `first + 1`.
		uint32_t first = 0;
		uint32_t count = 0;
	};

	struct Occluder {
		std::vector<godot::Vector3> tris;  // three corners a triangle, in leaf order
		std::vector<Node> nodes;

		void build(const godot::Vector3 *p_faces, int p_corners);
		void split(uint32_t p_node, std::vector<uint32_t> &p_order, uint32_t p_from, uint32_t p_to,
				const std::vector<godot::Vector3> &p_source);
		float enters(const Node &p_node, const godot::Vector3 &p_from, const godot::Vector3 &p_rel, const float p_inv[3],
				float p_until) const;
		bool nearest(const godot::Vector3 &p_from, const godot::Vector3 &p_to, godot::Vector3 &r_point) const;
	};

	Occluder occluders[2];

	void cast(const godot::Vector3 *p_points, const godot::Vector3 *p_facings, const uint8_t *p_groups, int p_count,
			float p_reach, float p_bias, float p_floor, int p_rings, int p_rays_a_ring, float *r_open);

protected:
	static void _bind_methods();

public:
	// BodyAmbientOcclusion.bake entire: `colors` with each vertex's shade in its
	// alpha, 1 where open; `colors` itself on arrays that do not fit each other.
	// `zones` is the mesh's UV2 (x the zone); `arm_zone` and `unshaded_zone`
	// answer the reference's two questions by zone index.
	godot::PackedColorArray bake(const godot::PackedColorArray &p_colors, const godot::PackedVector3Array &p_verts, const godot::PackedVector3Array &p_normals,
			const godot::PackedVector2Array &p_zones, const godot::PackedInt32Array &p_indices,
			const godot::PackedByteArray &p_arm_zone, const godot::PackedByteArray &p_unshaded_zone, float p_weld_per_m,
			float p_reach, float p_bias, float p_floor, int p_rings, int p_rays_a_ring);

};

} // namespace mitts
