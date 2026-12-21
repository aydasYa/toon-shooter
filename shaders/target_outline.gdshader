shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled, depth_draw_never;
// Rote Umrandung fuer die Figur, auf die man zielt.
// Die Form wird etwas groesser gezeichnet, aber nur ihre Rueckseite. So sieht man nur den Rand.

uniform vec4 color : source_color = vec4(1.0, 0.16, 0.12, 0.55);
uniform float width = 0.022;    // Meter: etwas mehr als die schwarze Comic-Linie
uniform float pixels = 2.0;     // Dazu ein fester Rand, damit man ihn auch von weitem sieht.

void vertex() {
	vec4 place = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX + NORMAL * width, 1.0));
	vec2 side = (PROJECTION_MATRIX * vec4(MODELVIEW_NORMAL_MATRIX * NORMAL, 0.0)).xy;
	if (length(side) > 0.0001) {
		place.xy += normalize(side) * pixels * 2.0 / VIEWPORT_SIZE * place.w;
	}
	POSITION = place;
}

void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
