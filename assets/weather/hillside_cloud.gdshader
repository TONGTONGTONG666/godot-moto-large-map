shader_type spatial;
render_mode cull_disabled, depth_draw_never, specular_disabled;
uniform float density;
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = smoothstep(vec2(0.),vec2(1.),fract(p));
	vec4 n = fract(sin(dot(i,vec2(17.1,93.4))+vec4(0.,17.1,93.4,110.5))*4375.13);
	return mix(mix(n.x,n.y,f.x),mix(n.z,n.w,f.x),f.y);
}
void fragment(){
	vec2 p = UV * vec2(9.,2.1) + vec2(TIME*.025,0.);
	float vapor = noise2(p)*.70 + noise2(p*2.7)*.30;
	float center = .5+.14*sin(p.x*1.3)+.09*(vapor-.5);
	float band = 1.-smoothstep(.025,.19+.23*vapor,abs(UV.y-center));
	float ends = smoothstep(0.,.17,UV.x)*smoothstep(0.,.17,1.-UV.x);
	ALBEDO = vec3(.64,.72,.78);
	ROUGHNESS = 1.;
	ALPHA = density*ends*band*smoothstep(.20,.76,vapor);
}
