shader_type sky;
uniform vec3 zenith : source_color = vec3(.30,.57,.84);
uniform vec3 horizon : source_color = vec3(.82,.87,.89);
uniform vec3 cloud_tint : source_color = vec3(.96,.97,1.);
uniform vec3 solar_vector = vec3(-.56,.69,.45);
uniform vec3 lunar_vector=vec3(.38,.65,-.54);
uniform float night=0.;
uniform float cover=.08;
uniform vec2 cloud_offset=vec2(0.);
float hsh(vec2 p){vec3 p3=fract(vec3(p.xyx)*.1031);p3+=dot(p3,p3.yzx+33.33);return fract((p3.x+p3.y)*p3.z);}
float noise2d(vec2 p){vec2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);return mix(mix(hsh(i),hsh(i+vec2(1.,0.)),f.x),mix(hsh(i+vec2(0.,1.)),hsh(i+1.),f.x),f.y);}
float clouds(vec2 p){return .52*noise2d(p)+.27*noise2d(p*2.07+4.3)+.14*noise2d(p*4.19)+.07*noise2d(p*8.4);}
void sky(){
	float y=EYEDIR.y;vec3 c=mix(horizon,zenith,smoothstep(0.,.74,y));
	if(y<0.){c=mix(horizon,zenith*.33,smoothstep(0.,.6,-y));}
	else{
		vec2 p=EYEDIR.xz/max(y+.16,.02)*2.65+cloud_offset;
		float f=smoothstep(.77-cover*.54,.86-cover*.46,clouds(p))*smoothstep(0.,.12,y);
		c=mix(c,cloud_tint*(.72+clouds(p+.2)*.33),f*(.65+.32*cover));
		float disk=dot(EYEDIR,normalize(solar_vector));
		c+=vec3(1.,.88,.72)*smoothstep(.99988,.999995,disk)*3.*(1.-f)*(1.-night);
		float moon=dot(EYEDIR,normalize(lunar_vector));
		c+=vec3(.52,.69,.91)*smoothstep(.99988,.99997,moon)*night*(1.-f);
		vec3 starcell=floor(EYEDIR*830.);
		c+=vec3(.55,.71,.96)*step(.9988,hsh(starcell.xy+starcell.z))*night*(1.-f)*smoothstep(.15,.55,y);
	}
	COLOR=c;
}
