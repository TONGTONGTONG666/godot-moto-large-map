shader_type spatial;
uniform sampler2D stone : source_color, hint_default_white, filter_linear_mipmap_anisotropic;
uniform sampler2D relief : hint_normal, filter_linear_mipmap;
varying vec3 site;
void vertex(){site = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;}
void fragment(){
	float line = .68+.13*sin(site.x*1.7+site.z*.83)+.045*sin(TIME*.51+site.z);
	float wet = 1.-smoothstep(line-.20,line+.20,site.y);
	ALBEDO = texture(stone,UV).rgb * mix(vec3(.89,.90,.87),vec3(.36,.42,.40),wet);
	NORMAL_MAP = texture(relief,UV).rgb;
	ROUGHNESS = mix(.84,.32,wet);
	SPECULAR = mix(.30,.49,wet);
}
