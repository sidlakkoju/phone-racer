// Metal ray queries for Forward+ and Mobile. The output has its own tracked
// texture. Commit on Godot's queue before the renderer draws the pavement.
// Inputs are immutable uploads, never a deferred Godot depth or color pass.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <simd/simd.h>
#import <stdatomic.h>

enum { MaxCars = 12, MaxMeshes = 16 };

static bool capable(id<MTLDevice> device) {
#if TARGET_OS_SIMULATOR
    (void)device;
    return false;
#else
    // The kernel uses compute ray queries. Earlier Apple GPUs can run this
    // pipeline too, even if traversal is not hardware accelerated.
    if (@available(macOS 11.0, iOS 17.0, *)) {
        return device.supportsRaytracing;
    }
    return false;
#endif
}

bool pr_rays_supported(void) {
    @autoreleasepool {
        return capable(MTLCreateSystemDefaultDevice());
    }
}

@interface PRRays : NSObject {
@public
    id<MTLCommandQueue> queue;
    id<MTLTexture> image;
    id<MTLComputePipelineState> pipeline;
    NSMutableArray<id<MTLAccelerationStructure>> *meshes;
    NSMutableData *faces;
    NSUInteger offsets[MaxMeshes];
    id<MTLBuffer> materials;
    id<MTLAccelerationStructure> scene;
    id<MTLBuffer> scratch;
    atomic_int state;
}
@end
@implementation PRRays
@end

static void fail(PRRays *r, NSError *error) {
    if (atomic_exchange(&r->state, -1) != -1) {
        NSLog(@"Roadster Racing Metal rays stopped: %@", error);
    }
}

static void submit(PRRays *r, id<MTLCommandBuffer> commands) {
    [commands addCompletedHandler:^(id<MTLCommandBuffer> done) {
        if (done.status == MTLCommandBufferStatusError) fail(r, done.error);
    }];
    [commands commit];
}

void *pr_rays_create(uint64_t queueHandle, uint32_t width, uint32_t height,
                     uint64_t *imageHandle, const void *source, size_t length) {
    @autoreleasepool {
        PRRays *r = [PRRays new];
        r->queue = (__bridge id<MTLCommandQueue>)(void *)(uintptr_t)queueHandle;
        id<MTLDevice> device = r->queue.device;
        if (!capable(device)) return NULL;
        // Godot normally creates untracked heap textures. Its barriers can't
        // see an external command buffer, so share a tracked texture instead.
        MTLTextureDescriptor *desc = [MTLTextureDescriptor
            texture2DDescriptorWithPixelFormat:MTLPixelFormatRGBA16Float
            width:width height:height mipmapped:NO];
        desc.storageMode = MTLStorageModePrivate;
        desc.hazardTrackingMode = MTLHazardTrackingModeTracked;
        desc.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        r->image = [device newTextureWithDescriptor:desc];
        if (!r->image || r->image.hazardTrackingMode != MTLHazardTrackingModeTracked) return NULL;
        *imageHandle = (uint64_t)(uintptr_t)(__bridge void *)r->image;
        r->meshes = [NSMutableArray new];
        r->faces = [NSMutableData new];
        atomic_init(&r->state, 0);
        NSString *text = [[NSString alloc] initWithBytes:source length:length encoding:NSUTF8StringEncoding];
        // Compiling for the first time must not stall the render thread.
        [device newLibraryWithSource:text options:nil completionHandler:^(id<MTLLibrary> lib, NSError *error) {
            id<MTLFunction> fn = [lib newFunctionWithName:@"trace_road"];
            if (!fn) { fail(r, error); return; }
            [device newComputePipelineStateWithFunction:fn completionHandler:^(id<MTLComputePipelineState> p, NSError *err) {
                if (!p) { fail(r, err); return; }
                r->pipeline = p;
                int pending = 0;
                atomic_compare_exchange_strong(&r->state, &pending, 1);
            }];
        }];
        return (__bridge_retained void *)r;
    }
}

void pr_rays_destroy(void *context) {
    // In-flight Metal commands retain their resources until completion.
    (void)CFBridgingRelease(context);
}

static simd_float3 point(const float *v, uint32_t i) {
    return simd_make_float3(v[i * 3], v[i * 3 + 1], v[i * 3 + 2]);
}

// Upload one bottom-level structure per shared model. The circuit is mesh 0.
int32_t pr_rays_mesh(void *context, const float *v, size_t count,
                     const uint32_t *ids, const int32_t *kinds, size_t triangles) {
    @autoreleasepool {
        PRRays *r = (__bridge PRRays *)context;
        id<MTLDevice> device = r->queue.device;
        NSUInteger slot = r->meshes.count;
        if (slot >= MaxMeshes || !triangles || count > UINT32_MAX / 3) return -1;
        MTLAccelerationStructureTriangleGeometryDescriptor *geo = [MTLAccelerationStructureTriangleGeometryDescriptor descriptor];
        geo.vertexBuffer = [device newBufferWithBytes:v length:count * 12 options:MTLResourceStorageModeShared];
        geo.vertexStride = 12;
        geo.indexBuffer = [device newBufferWithBytes:ids length:triangles * 12 options:MTLResourceStorageModeShared];
        geo.indexType = MTLIndexTypeUInt32;
        geo.triangleCount = triangles;
        geo.opaque = YES;
        if (!geo.vertexBuffer || !geo.indexBuffer) return -1;
        MTLPrimitiveAccelerationStructureDescriptor *desc = [MTLPrimitiveAccelerationStructureDescriptor descriptor];
        desc.geometryDescriptors = @[geo];
        MTLAccelerationStructureSizes sizes = [device accelerationStructureSizesWithDescriptor:desc];
        id<MTLAccelerationStructure> mesh = [device newAccelerationStructureWithSize:sizes.accelerationStructureSize];
        id<MTLBuffer> work = [device newBufferWithLength:sizes.buildScratchBufferSize options:MTLResourceStorageModePrivate];
        if (!mesh || !work) return -1;
        id<MTLCommandBuffer> cb = [r->queue commandBuffer];
        cb.label = @"Roadster Racing • static ray mesh";
        id<MTLAccelerationStructureCommandEncoder> build = [cb accelerationStructureCommandEncoder];
        if (!build) return -1;
        [build buildAccelerationStructure:mesh descriptor:desc scratchBuffer:work scratchBufferOffset:0];
        [build endEncoding];
        submit(r, cb);
        [r->meshes addObject:mesh];

        // Store the normal and material in primitive order. Metal copies the
        // triangle data into the BLAS, so the original buffers can now retire.
        NSUInteger start = r->faces.length / sizeof(simd_float4);
        r->offsets[slot] = start;
        [r->faces increaseLengthBy:triangles * sizeof(simd_float4)];
        simd_float4 *dst = (simd_float4 *)r->faces.mutableBytes + start;
        for (size_t i = 0; i < triangles; ++i, ids += 3) {
            simd_float3 a = point(v, ids[0]);
            simd_float3 n = simd_cross(point(v, ids[1]) - a, point(v, ids[2]) - a);
            dst[i] = simd_make_float4(simd_length_squared(n) > 1e-18f ? simd_normalize(n) : simd_make_float3(0,1,0), kinds[i]);
        }
        r->materials = nil;
        return (int32_t)slot;
    }
}

// Packed float4 vectors. The first four describe the camera. For each car
// supply three basis columns, its origin, then linear paint. Column 0.w
// holds its mesh ID, replaced here with the primitive offset.
int32_t pr_rays_frame(void *context, const float *data, size_t cars) {
    @autoreleasepool {
        PRRays *r = (__bridge PRRays *)context;
        int ready = atomic_load(&r->state);
        if (ready != 1) return ready;
        if (!r->meshes.count || cars > MaxCars) return -1;
        id<MTLDevice> device = r->queue.device;
        if (!r->materials) {
            r->materials = [device newBufferWithBytes:r->faces.bytes length:r->faces.length options:MTLResourceStorageModeShared];
            if (!r->materials) return -1;
        }
        MTLAccelerationStructureInstanceDescriptor instances[MaxCars + 1] = {0};
        simd_float4 packet[4 + 5 * MaxCars] = {0};
        size_t bytes = (4 + 5 * cars) * sizeof(simd_float4);
        memcpy(packet, data, bytes);
        for (size_t i = 0; i <= cars; ++i) {
            simd_float4 *item = i ? packet + 4 + 5 * (i - 1) : NULL;
            float slot = item ? item[0].w : 0;
            if (slot < (i ? 1 : 0) || slot >= r->meshes.count) return -1;
            instances[i].mask = i ? 2 : 1;
            instances[i].accelerationStructureIndex = (uint32_t)slot;
            if (item) item[0].w = (float)r->offsets[(uint32_t)slot];
            for (int k = 0; k < 4; ++k) {
                simd_float4 c = item ? item[k] : matrix_identity_float4x4.columns[k];
                instances[i].transformationMatrix.columns[k] = MTLPackedFloat3Make(c.x, c.y, c.z);
            }
        }
        MTLInstanceAccelerationStructureDescriptor *desc = [MTLInstanceAccelerationStructureDescriptor descriptor];
        desc.instancedAccelerationStructures = r->meshes;
        desc.instanceCount = cars + 1;
        desc.instanceDescriptorBuffer = [device newBufferWithBytes:instances length:(cars + 1) * sizeof(instances[0]) options:MTLResourceStorageModeShared];
        if (!desc.instanceDescriptorBuffer) return -1;
        MTLAccelerationStructureSizes sizes = [device accelerationStructureSizesWithDescriptor:desc];
        if (r->scene.size < sizes.accelerationStructureSize)
            r->scene = [device newAccelerationStructureWithSize:sizes.accelerationStructureSize];
        if (r->scratch.length < sizes.buildScratchBufferSize)
            r->scratch = [device newBufferWithLength:sizes.buildScratchBufferSize options:MTLResourceStorageModePrivate];
        if (!r->scene || !r->scratch) return -1;
        id<MTLCommandBuffer> cb = [r->queue commandBuffer];
        cb.label = @"Roadster Racing • pavement rays";
        id<MTLAccelerationStructureCommandEncoder> build = [cb accelerationStructureCommandEncoder];
        if (!build) return -1;
        [build buildAccelerationStructure:r->scene descriptor:desc scratchBuffer:r->scratch scratchBufferOffset:0];
        [build endEncoding];
        id<MTLComputeCommandEncoder> pass = [cb computeCommandEncoder];
        if (!pass) return -1;
        [pass setComputePipelineState:r->pipeline];
        [pass setAccelerationStructure:r->scene atBufferIndex:0];
        [pass setBuffer:r->materials offset:0 atIndex:1];
        [pass setBytes:packet length:sizeof(packet) atIndex:2];
        [pass setTexture:r->image atIndex:0];
        for (id<MTLAccelerationStructure> mesh in r->meshes)
            [pass useResource:mesh usage:MTLResourceUsageRead];
        [pass dispatchThreads:MTLSizeMake(r->image.width, r->image.height, 1) threadsPerThreadgroup:MTLSizeMake(8, 8, 1)];
        [pass endEncoding];
        submit(r, cb);
        return 1;
    }
}
