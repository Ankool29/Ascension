// Corps du grimpeur (MakeHuman) : vêtements peints selon des poids interpolés (UV2.x veste, UV2.y pantalon,
// UV.x chaussons, peau sinon) ; manches et jambes de pantalon teintées par la fatigue de leur membre (COLOR).
// Cel shading à deux tons avec ombres bleutées, comme toon.gdshader.
shader_type spatial;
render_mode specular_disabled;

uniform vec4 skin : source_color = vec4(0.88, 0.68, 0.54, 1.0);
uniform vec4 jacket : source_color = vec4(0.17, 0.38, 0.6, 1.0);
uniform vec4 pants : source_color = vec4(0.27, 0.26, 0.3, 1.0);
uniform vec4 shoes : source_color = vec4(0.3, 0.13, 0.1, 1.0);
uniform vec4 limb0 : source_color = vec4(0.17, 0.38, 0.6, 1.0);
uniform vec4 limb1 : source_color = vec4(0.17, 0.38, 0.6, 1.0);
uniform vec4 limb2 : source_color = vec4(0.27, 0.26, 0.3, 1.0);
uniform vec4 limb3 : source_color = vec4(0.27, 0.26, 0.3, 1.0);
varying vec3 cloth;
varying vec4 limb;

void vertex() {
	cloth = vec3(UV2, UV.x);
	limb = COLOR;
}

void fragment() {
	vec3 col = skin.rgb;
	float m = 0.5;
	if (cloth.x > m) { col = jacket.rgb; m = cloth.x; }
	if (cloth.y > m) { col = pants.rgb; m = cloth.y; }
	if (cloth.z > m) { col = shoes.rgb; m = cloth.z; }
	if (m > 0.5 && cloth.z < m) {  // vêtement du membre : teinte de sa fatigue
		float lm = 0.5;
		if (limb.r > lm) { col = limb0.rgb; lm = limb.r; }
		if (limb.g > lm) { col = limb1.rgb; lm = limb.g; }
		if (limb.b > lm) { col = limb2.rgb; lm = limb.b; }
		if (limb.a > lm) { col = limb3.rgb; }
	}
	ALBEDO = col;
}

void light() {
	float nd = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, nd) * smoothstep(0.35, 0.5, ATTENUATION);
	DIFFUSE_LIGHT += mix(vec3(0.42, 0.47, 0.64), vec3(1.0), lit) * LIGHT_COLOR / PI;
}
