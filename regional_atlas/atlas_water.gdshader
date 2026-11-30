shader_type spatial;
render_mode cull_disabled,diffuse_burley,specular_schlick_ggx;
#include "atlas_common.gdshaderinc"
uniform sampler2D seabed : source_color,filter_linear_mipmap,repeat_disable;
uniform float wave_gain = 1.0;
uniform float period = 10.0;
varying float beach;
varying float swash;
varying float level;
varying vec3 texture_axes;
void vertex(){
	float phase=atlas_seconds*6.2831853/period;
	float displacement=dot(CUSTOM0,vec4(cos(phase),sin(phase),cos(2.*phase),sin(2.*phase)))+dot(CUSTOM1.xy,vec2(cos(3.*phase),sin(3.*phase)));
	level=displacement*wave_gain;VERTEX.y+=level;
	swash=CUSTOM1.z;beach=CUSTOM1.w;
	world_position=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	texture_axes=vec3(UV,UV2.y);
}
void fragment(){
	vec2 xz=world_position.xz;float depth=max(UV2.x,.03);
	vec2 adv=texture_axes.xy;
	float scale=length(fwidth(xz));
	float detail=1.-smoothstep(.32,3.8,scale);
	float broad=1.-smoothstep(2.,18.,scale);
	float q=atlas_seconds*6.2831853/period;
	vec2 phase=vec2(cos(q),sin(q));
	float turbulence=noise2(adv*vec2(.085,.18)+phase*.65)*.68+noise2(adv*.32-phase*.84)*.32;
	float k1=dot(adv,vec2(.64,.27))+4.3*turbulence-2.*q;
	float k2=dot(adv,vec2(.39,-.52))+5.9*turbulence-2.*q;
	vec2 slope=vec2(cos(k1)*.064+cos(k2)*.031,cos(k1)*.027-cos(k2)*.043)*(.65+.6*gust)*detail;
	slope+=vec2(sin(dot(xz,vec2(.033,.028))-q),cos(dot(xz,vec2(.021,-.037))-q))*.021*broad*wave_gain;
	vec2 cell=xz*1.7;
	vec2 drop=fract(cell)-.5;
	float radius=length(drop);
	float ring=fract(atlas_seconds*2.4+hash21(floor(cell)));
	float ripple=sin((radius-ring*.63)*48.)*exp(-abs(radius-ring*.63)*13.)*(1.-ring);
	slope+=drop/max(radius,.02)*ripple*climate.x*.074*detail;
	vec3 macro=normalize(cross(dFdx(world_position),dFdy(world_position)));
	macro*=sign(macro.y);
	vec3 n=normalize(vec3(macro.x-slope.x,macro.y,macro.z-slope.y));NORMAL=normalize(mat3(VIEW_MATRIX)*n);
	vec3 eye=normalize(INV_VIEW_MATRIX[2].xyz);
	if(PROJECTION_MATRIX[3][3]<.5){eye=normalize(CAMERA_POSITION_WORLD-world_position);}
	vec3 ray=refract(-eye,n,1./1.333);
	vec2 floor_uv=(xz+ray.xz*min(depth,28.)/max(.28,-ray.y)+vec2(4096.,3300.))/8192.;
	vec3 bed=texture(seabed,floor_uv).rgb,body=from_srgb(COLOR.rgb);
	float transmit=exp(-depth*.22/max(.5,-ray.y));
	float shorefoam=swash*smoothstep(.80,.99,sin(beach*.55-q*2.+2.6*noise2(xz*.035)))*(1.-smoothstep(.25,3.7,depth));
	ALBEDO=mix(mix(body*.68,bed*vec3(.72,.98,.91),transmit*.57),vec3(.70,.87,.80),shorefoam*.64);
	ROUGHNESS=clamp(.13+.11*gust+.075*climate.x+.19*shorefoam,.105,.46);
	METALLIC=0.;SPECULAR=.27;CLEARCOAT=.19;CLEARCOAT_ROUGHNESS=.15+.13*gust;
}
