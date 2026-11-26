shader_type spatial;
render_mode cull_disabled, depth_draw_never;
uniform sampler2D scene_color : hint_screen_texture, repeat_disable, filter_linear;
uniform vec4 rain_moisture_airflow_travel;
uniform float tint_alpha = .079;
varying vec2 pane;

void vertex() {
	pane = vec2(VERTEX.x*length(MODEL_MATRIX[0].xyz), VERTEX.y*length(MODEL_MATRIX[1].xyz));
}
vec2 bead(vec2 point, vec2 stretch, float coverage) {
	vec2 grid = point * stretch;
	vec2 cell = floor(grid);
	vec2 random = fract(sin(vec2(dot(cell,vec2(13.5,71.7)),dot(cell,vec2(58.1,19.4))))*4375.17);
	vec2 delta = fract(grid)-(.22+.56*random);
	float radius = .095 + .11*random.y;
	float mask = (1.-smoothstep(radius*.40,radius+min(.07,fwidth(grid.x)),length(delta))) * step(random.x,coverage);
	return mask*delta/radius;
}
void fragment() {
	vec2 static_bead = bead(pane,vec2(93.,88.),rain_moisture_airflow_travel.y*.82);
	vec2 run = vec2(pane.x-.125*pane.y*sign(pane.x),pane.y-rain_moisture_airflow_travel.w);
	vec2 streak = bead(run,vec2(69.,mix(56.,13.,rain_moisture_airflow_travel.z)),rain_moisture_airflow_travel.x*.70);
	vec2 slope = static_bead + streak;
	float mask = clamp(length(slope)*1.65,0.,1.);
	float edge = pow(1.-abs(dot(normalize(NORMAL), normalize(VIEW))),3.4);
	NORMAL = normalize(NORMAL + vec3(slope*.26,0.));
	vec3 through = texture(scene_color,clamp(SCREEN_UV+slope*.0015,vec2(.001),vec2(.999))).rgb;
	ALBEDO = vec3(.22,.29,.32)*(1.-mask);
	EMISSION = mask*(through + vec3(.24)*max(slope.y,0.));
	ROUGHNESS = mix(.26,.10,mask);
	SPECULAR = .32 + mask*.15;
	CLEARCOAT = .30;
	CLEARCOAT_ROUGHNESS = .19;
	ALPHA = mix(tint_alpha+edge*.24,.72,mask);
}
