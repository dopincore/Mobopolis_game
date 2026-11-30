shader_type spatial;
render_mode unshaded,cull_disabled,shadows_disabled;
void fragment(){vec3 c=COLOR.rgb;ALBEDO=mix(c/12.92,pow((c+.055)/1.055,vec3(2.4)),step(vec3(.04045),c));}
