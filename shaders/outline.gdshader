shader_type spatial;
render_mode unshaded, cull_front, shadows_disabled;
// Schwarze Comic-Umrandung: Die Form wird etwas groesser und nur von hinten gezeichnet.

uniform float width = 0.03;
uniform bool is_box = false;

void vertex() {
	VERTEX += (is_box ? sign(VERTEX) : NORMAL) * width;
}

void fragment() {
	ALBEDO = vec3(0.05, 0.05, 0.08);
}
