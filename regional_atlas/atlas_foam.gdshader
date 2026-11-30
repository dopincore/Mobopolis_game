shader_type spatial;
render_mode cull_disabled;
uniform float atlas_seconds=0.;
uniform float wave_gain=1.;
void vertex(){float t=atlas_seconds*.62831853;VERTEX+=wave_gain*(CUSTOM0.xyz*sin(t)+CUSTOM1.xyz*cos(t));}
void fragment(){ALBEDO=vec3(.64,.82,.76);ROUGHNESS=.38;SPECULAR=.31;}
