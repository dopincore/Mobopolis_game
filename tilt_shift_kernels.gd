extends RefCounted
## The player lens leaves the working district at native resolution. Only eligible
## background pixels contribute to the circular aperture, in scene-linear HDR.
const BACKGROUND := """
layout(local_size_x=8, local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform readonly image2D scene;
layout(set=0,binding=1) uniform sampler2D depth_map;
layout(rgba16f,set=0,binding=2) uniform writeonly image2D color_radius;

layout(push_constant,std430) uniform Lens {
	float near_clip; float far_clip; float pivot_depth; float view_height;
	float pitch_sin; float pitch_cos; float start_distance; float end_distance;
	float strength; float plane_slope; float guard_distance; float pad;
} lens;

// Invert the orthographic view transform about the gameplay pivot. Ground and
// altitude are in world metres; even tall foreground silhouettes stay protected.
float blur_fraction(ivec2 pixel, float depth, float height) {
	float axial = mix(lens.far_clip, lens.near_clip, depth) - lens.pivot_depth;
	float up = (.5 - (float(pixel.y)+.5)/height) * lens.view_height;
	float ground = axial*lens.pitch_cos + up*lens.pitch_sin;
	float altitude = up*lens.pitch_cos - axial*lens.pitch_sin;
	float signed_distance = ground - lens.plane_slope*altitude;
	return smoothstep(lens.guard_distance*.5, lens.guard_distance, ground)
		* smoothstep(lens.start_distance,lens.end_distance,signed_distance);
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy), size = imageSize(scene);
	if (any(greaterThanEqual(pixel, size))) return;
	float height = float(size.y);
	float depth = texelFetch(depth_map, pixel, 0).r;
	float fraction = blur_fraction(pixel, depth, height);
	vec4 sample_value = vec4(0);
	if (depth > 0.0 && fraction > 0.0) {
		// A resolved MSAA edge can contain foreground color and background depth.
		// Protect the one-pixel fringe around nearer opaque surfaces as well.
		for (int y=-1; y<=1; ++y) for (int x=-1; x<=1; ++x) {
			ivec2 q = clamp(pixel+ivec2(x,y),ivec2(0),size-1);
			float neighbor = texelFetch(depth_map,q,0).r;
			if (neighbor > 0.0) fraction = min(fraction,blur_fraction(q,neighbor,height));
		}
		float radius = lens.strength * fraction * min(12.0,.0068*height);
		if (radius > .04) sample_value = vec4(imageLoad(scene,pixel).rgb, radius);
	}
	imageStore(color_radius, pixel, sample_value);
}
"""

const APERTURE := """
layout(local_size_x=8, local_size_y=8) in;
layout(rgba16f,set=0,binding=0) uniform readonly image2D color_radius;
layout(rgba16f,set=0,binding=1) uniform image2D scene;

// Share overlapping pupil samples; a fully sharp workgroup reads no halo.
shared uint halo;
shared vec4 tile[32*32]; // 8 work pixels plus at most 12 samples on either side.

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy), size = imageSize(scene);
	bool inside = all(lessThan(pixel,size));
	vec4 center = inside ? imageLoad(color_radius,pixel) : vec4(0);
	if (gl_LocalInvocationIndex==0u) halo=0u;
	barrier();
	atomicMax(halo,uint(ceil(center.a)));
	barrier();
	if (halo==0u) return;
	int margin=int(halo), width=8+margin*2;
	ivec2 origin = ivec2(gl_WorkGroupID.xy)*8 - ivec2(margin);
	for (int i=int(gl_LocalInvocationIndex); i<width*width; i+=64) {
		ivec2 q=clamp(origin+ivec2(i%width,i/width),ivec2(0),size-1);
		tile[i]=imageLoad(color_radius,q);
	}
	barrier();
	if (!inside || center.a==0.0) return;
	ivec2 local = ivec2(gl_LocalInvocationID.xy)+ivec2(margin);
	float support = 1.0 + center.a;
	int reach = int(ceil(support))-1;
	float inv_area = 1.0/(support*support);
	vec3 sum = center.rgb;
	float weight = 1.0;
	for (int y=-reach; y<=reach; ++y) for (int x=-reach; x<=reach; ++x) {
		int d2 = x*x+y*y;
		float kernel = 1.0 - float(d2)*inv_area;
		if (d2==0 || kernel<=0.0) continue;
		vec4 neighbor = tile[(local.y+y)*width + local.x+x];
		if (neighbor.a==0.0) continue;
		float visibility = 1.0-smoothstep(.25,1.25,neighbor.a-center.a);
		float w = kernel*kernel*visibility;
		sum += neighbor.rgb*w;
		weight += w;
	}
	imageStore(scene,pixel,vec4(sum/weight,imageLoad(scene,pixel).a));
}
"""
