shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
#include "atlas_common.gdshaderinc"
uniform sampler2D lamp_field : filter_linear_mipmap,repeat_disable;
uniform vec3 observer_focus;
uniform float local_lighting = 0.0;
uniform float signal_half = 40.0;
varying vec3 world_normal;
varying flat int finish;
varying flat float value;
bool digit_segment(int d,int segment) {
	int masks[10] = {63,6,91,79,102,109,125,7,127,111};
	return (masks[clamp(d,0,9)] & (1 << segment)) != 0;
}
bool visible_pedestrian_led(int style,float clearance_seconds) {
	int segment=(style-40)%16;
	float t=mod(atlas_seconds-float((style-40)/16)*signal_half,2.*signal_half);
	bool clearing=t>=signal_half-6.-clearance_seconds && t<signal_half-6.;
	if(segment==0) { return t<signal_half-6.-clearance_seconds; }
	if(segment==1) { return t>=signal_half-6. || (clearing && fract(atlas_seconds)<.5); }
	int seconds=int(ceil(signal_half-6.-t));
	int d=segment<9 ? seconds/10 : seconds%10;
	return clearing && (segment>=9 || d>0) && digit_segment(d,(segment-2)%7);
}
void vertex(){
	finish=int(round(UV2.x));value=UV2.y;
	if(finish>=40 && !visible_pedestrian_led(finish,value)){ VERTEX=vec3(0.); }
	if(finish==3){
		float height=clamp(VERTEX.y,0.0,40.0);
		float phase=dot(MODEL_MATRIX[3].xz,vec2(.019,.013));
		float bend=sin(atlas_seconds*1.35+phase)+.32*sin(atlas_seconds*2.7+phase+height*.21);
		VERTEX.xz+=normalize(wind+vec2(.001))*(bend*gust*.0015*height*height);
	}
	world_position=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	world_normal=normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
	vec3 base=from_srgb(COLOR.rgb);
	float rough=UV.x,metal=UV.y;
	float phase=finish>=40?floor(float(finish-40)/16.0):floor(float(finish-20)/3.0);
	float t=mod(atlas_seconds-phase*signal_half,signal_half*2.0);
	float emissive=value/16.;
	if(finish>=40){
		emissive=2.25;
	}else if(finish>=20&&finish<=25){
		int lamp=(finish-20)%3;
		bool green=t>=3.&&t<signal_half-6.;
		bool amber=t>=signal_half-6.&&t<signal_half-2.;
		bool on=lamp==2?green:(lamp==1?amber:!green&&!amber);
		base=on?base:vec3(.011,.016,.014);emissive=on?2.15:0.;
	}else if(finish==4){emissive*=climate.w;}
	float top=smoothstep(.28,.94,world_normal.y);
	float texture_lod=1.-smoothstep(.12,2.4,length(fwidth(world_position)));
	if(finish==1||finish==2){
		float grain=noise2(world_position.xz*(finish==1?6.3:1.8))-.5;
		base*=1.+grain*(finish==1?.085:.09)*texture_lod;
		rough+=.05*grain;NORMAL=normalize(NORMAL+vec3(dFdx(grain),dFdy(grain),0.)*.075*texture_lod);
	}
	float damp=wet_ground*top;
	base*=1.-.22*damp;rough=mix(rough,max(.15,rough*.36),damp);
	float snow=climate.y*top*smoothstep(.10,.78,noise2(world_position.xz*.16)*.32+top*.7);
	if(finish>=4){snow*=finish==4?.22:0.;}
	base=mix(base,vec3(.74,.84,.91),snow);rough=mix(rough,.78,snow);
	vec2 uv=(world_position.xz+vec2(4096.,3300.))/8192.;
	vec4 field=texture(lamp_field,uv);
	float support=1.-smoothstep(5.,22.,abs(world_position.y-(field.a*1100.-100.)));
	float distant=1.-local_lighting*(1.-smoothstep(65.,150.,distance(world_position.xz,observer_focus.xz)));
	EMISSION=base*emissive+base*field.rgb*field.rgb*2.7*climate.w*support*top*distant;
	ALBEDO=base;ROUGHNESS=clamp(rough,.04,1.);METALLIC=metal;SPECULAR=.43;
}
