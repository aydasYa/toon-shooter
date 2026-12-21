shader_type spatial;
// Toon-Look: Statt weicher Schatten gibt es nur "hell" oder "dunkel", wie im Comic.

uniform vec3 color : source_color = vec3(1.0);

void fragment() {
	ALBEDO = color;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float amount = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float band = smoothstep(0.08, 0.12, amount) * 0.6 + smoothstep(0.55, 0.59, amount) * 0.4;
	DIFFUSE_LIGHT += band * LIGHT_COLOR / PI;
}
