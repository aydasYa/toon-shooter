shader_type canvas_item;
// Zielfernrohr: runder Ausschnitt, aussen schwarz, innen ein feines Fadenkreuz.

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / SCREEN_PIXEL_SIZE.x;
	vec2 p = (UV - 0.5) * vec2(aspect, 1.0);
	float far = length(p);
	float shade = smoothstep(0.44, 0.46, far);
	bool line = (abs(p.x) < 0.0013 || abs(p.y) < 0.0013) && far > 0.012;
	// Kleine Striche unter der Mitte: Hilfe fuer den Bullet Drop.
	bool marks = abs(p.x) < 0.012 && p.y > 0.0 && p.y < 0.2 && fract(p.y / 0.04 + 0.03) < 0.06 && p.y > 0.03;
	COLOR = vec4(0.0, 0.0, 0.0, max(shade, (line || marks) ? 0.85 : 0.0));
	if (far < 0.0027) {
		COLOR = vec4(1.0, 0.15, 0.1, 0.9);
	}
}