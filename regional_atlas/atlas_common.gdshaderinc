uniform float atlas_seconds = 0.0;
uniform vec2 wind = vec2(2.4, 1.2);
// Precipitation, snow accumulation, cloud cover and night.
uniform vec4 climate = vec4(0.0);
uniform float wet_ground = 0.0;
uniform float gust = 0.2;
varying vec3 world_position;
float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}
float noise2(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	vec2 w = f*f*(3.0-2.0*f);
	return mix(mix(hash21(i),hash21(i+vec2(1,0)),w.x),mix(hash21(i+vec2(0,1)),hash21(i+vec2(1,1)),w.x),w.y);
}
vec3 from_srgb(vec3 c) {return mix(c/12.92,pow((c+0.055)/1.055,vec3(2.4)),step(vec3(0.04045),c));}
