shader_type spatial;
// Wie toon.gdshader, nur kommt die Farbe aus den Ecken (Vertices) des Modells.
// So passt ein ganzes Dorf in ein einziges Modell, und das Spiel bleibt schnell.

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

void light() {
	float amount = clamp(dot(NORMAL, LIGHT), 0.0, 1.0) * ATTENUATION;
	float band = smoothstep(0.08, 0.12, amount) * 0.6 + smoothstep(0.55, 0.59, amount) * 0.4;
	DIFFUSE_LIGHT += band * LIGHT_COLOR / PI;
}
