shader_type spatial;
render_mode world_vertex_coords,depth_draw_always;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D ripple_normal : hint_normal, repeat_enable, filter_linear_mipmap_anisotropic;
varying vec3 world_pos;
void vertex(){world_pos=VERTEX;}
void fragment(){
	vec2 p=world_pos.xz;
	float w=sin(p.x*.38+TIME*.7)*.35+sin(p.y*.53-TIME*.9)*.25+sin((p.x+p.y)*1.5+TIME)*.07;
	float depth=texture(depth_texture,SCREEN_UV).r;
	vec4 floor_view=INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,depth,1.);
	floor_view.xyz/=floor_view.w;
	float thickness=max(0.,-floor_view.z+VERTEX.z);
	float foam=(1.-smoothstep(.25,1.5,thickness))*smoothstep(-.2,.3,w);
	float cape = smoothstep(4260., 4390., p.x) * (1. - smoothstep(4750., 5000., p.x));
	vec2 fetch = texture(ripple_normal, p*.012 + vec2(.18, .31)).xy - .5;
	float swell = sin(p.x*.16 + p.y*.41 + sin(p.x*.041 - p.y*.092)*1.6 + fetch.x*4.3 - TIME*1.64);
	float crossing = sin(p.x*.34 - p.y*.22 + fetch.y*3.9 + TIME*.78);
	vec3 shallows = mix(vec3(.025,.15,.135), vec3(.045,.195,.195), cape);
	vec3 deep = mix(vec3(.008,.035,.065), vec3(.022,.070,.118), cape);
	ALBEDO = mix(shallows, deep, 1.-exp(-thickness*.105))
		* (1. + cape * (swell*.072 + crossing*.027));
	float swash = foam*smoothstep(-.45,.68,swell*.76+crossing*.24);
	ALBEDO = mix(ALBEDO,vec3(.68,.77,.75),swash*.77);
	vec3 n1=texture(ripple_normal,p*.065+vec2(TIME*.009,TIME*.006)).rgb;
	vec3 n2=texture(ripple_normal,p.yx*.11+vec2(-TIME*.008,TIME*.005)).rgb;
	float attenuation=clamp(120./max(-VERTEX.z,1.),.12,1.);
	vec2 swell_normal = vec2(swell*.11 + crossing*.06, crossing*.07 - swell*.085) * cape;
	NORMAL_MAP=vec3(vec2(.5)+(((n1.xy-.5)+(n2.xy-.5))*.58+swell_normal)*attenuation,1.);
	ROUGHNESS=.23+foam*.5;
	METALLIC=.05;
	SPECULAR=.6;
	ALPHA=1.0;
}
