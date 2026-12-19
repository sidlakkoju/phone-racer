#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace metal::raytracing;

// Instance zero is the road. Car transforms are rigid and paint is linear.
// See pr_rays_frame for the matching float4 layout.
struct Car {
    float4 right, up, back, origin, paint;
};

struct Frame {
    float4 eye, right, up, forward;
    Car cars[12];
};

kernel void trace_road(instance_acceleration_structure scene [[buffer(0)]],
                       const device float4 *faces [[buffer(1)]],
                       constant Frame &frame [[buffer(2)]],
                       texture2d<half, access::write> output [[texture(0)]],
                       uint2 tid [[thread_position_in_grid]]) {
    float2 uv = (float2(tid) + 0.5f) / float2(output.get_width(), output.get_height());
    float2 xy = (uv * 2.0f - 1.0f) * float2(1, -1);
    bool wet = frame.eye.w > 0.5f;
    float3 view = normalize(frame.forward.xyz + xy.x * frame.right.xyz + xy.y * frame.up.xyz);
    intersector<triangle_data, instancing> tracer;
    tracer.assume_geometry_type(geometry_type::triangle);
    tracer.force_opacity(forced_opacity::opaque);
    // The metal pass runs before the renderer submits its depth buffer.
    // Intersect the actual road and pits so hills can occlude the far lane.
    ray r(frame.eye.xyz, view, 0.03f, wet ? 52.0f : 26.0f);
    auto road = tracer.intersect(r, scene, 1u);
    half4 result = half4(0);
    if (road.type != intersection_type::none) {
        float3 n = faces[road.primitive_id].xyz;
        if (dot(n, view) > 0) n = -n;
        float3 p = r.origin + road.distance * view + 0.003f * n;
        if (wet) {
            r = ray(p, reflect(view, n), 0.002f, 16.0f);
            auto hit = tracer.intersect(r, scene, 2u);
            if (hit.type != intersection_type::none) {
                constant Car &car = frame.cars[hit.instance_id - 1];
                float4 face = faces[uint(car.right.w) + hit.primitive_id];
                float3 normal = float3x3(car.right.xyz, car.up.xyz, car.back.xyz) * face.xyz;
                if (dot(normal, r.direction) > 0) normal = -normal;
                // Cloudy sky, ground bounce and a dielectric layer over the
                // paint. Preserve running lights even at the darkest angles.
                float sky = saturate(normal.y * 0.5f + 0.5f);
                float f = powr(saturate(1.0f + dot(r.direction, normal)), 5.0f);
                float3 light = mix(float3(0.08f), float3(0.78f, 0.89f, 1.0f), sky);
                float3 coat = float3(0.54f, 0.64f, 0.8f) * (0.04f + 0.56f * f) * sky;
                float3 c;
                switch (int(face.w)) {
                    case 5: c = car.paint.rgb * light + coat; break;
                    case 7: c = light * 0.04f + coat; break;
                    case 8: c = float3(4.0f, 0.065f, 0.023f); break;
                    case 9: c = float3(2.6f, 2.9f, 3.1f); break;
                    case 10: c = light * 0.26f + coat; break;
                    default: c = light * 0.019f; break;
                }
                float coverage = (1.0f - smoothstep(36.0f, 52.0f, road.distance))
                    * (1.0f - smoothstep(11.0f, 16.0f, hit.distance));
                result = half4(float4(c * coverage, coverage));
            }
        } else {
            // Sample skylight blocked by nearby bodywork. Deterministic
            // directions keep stationary cars stable without a history pass.
            // Keep the nearest hit because the falloff depends on distance.
            float3 tangent = normalize(cross(n, float3(0, 0, 1)));
            float3 bitangent = cross(n, tangent);
            float occlusion = 0.0f;
            for (int i = 0; i < 4; ++i) {
                float3 offset = i < 2 ? tangent : bitangent;
                float3 dir = normalize(n + (i & 1 ? 0.63f : -0.63f) * offset);
                auto hit = tracer.intersect(ray(p, dir, 0.002f, 1.6f), scene, 2u);
                if (hit.type != intersection_type::none)
                    occlusion += 0.25f * (1.0f - smoothstep(0.05f, 1.6f, hit.distance));
            }
            result.a = half(occlusion * (1.0f - smoothstep(17.0f, 26.0f, road.distance)));
        }
    }
    output.write(result, tid);
}
