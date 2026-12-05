// Terrain façon Cairn (sol, plateau du sommet, flancs de la paroi, blocs) : textures photographiées
// (herbe, éboulis, granit) projetées dans le monde et ramenées à des teintes peintes, cel shading à ombres bleues.
// COLOR : r = herbe, g = éboulis, b = roche, a = neige ; la roche gagne aussi sur les pentes raides, la mousse sur les dessus.
shader_type spatial;
render_mode specular_disabled;

uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D scree_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_nor : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float nor_strength = 0.9;
uniform vec3 grass_mean = vec3(0.446, 0.381, 0.143);
uniform vec3 scree_mean = vec3(0.472, 0.443, 0.393);
uniform vec3 rock_mean = vec3(0.557, 0.488, 0.396);
uniform vec3 grass_col : source_color = vec3(0.34, 0.41, 0.23);
uniform vec3 scree_col : source_color = vec3(0.55, 0.53, 0.5);
uniform vec3 rock_col : source_color = vec3(0.53, 0.525, 0.505);
uniform float scale = 0.3;
uniform float rock_scale = 0.45;
uniform float steep = 1.0;  // la roche prend les pentes raides
uniform float moss = 0.0;   // herbe sur les dessus (blocs)
uniform float far_fade = 90.0;  // au loin, aplats sans texture
uniform vec3 snow_col : source_color = vec3(0.92, 0.94, 0.98);
uniform vec4 hole = vec4(0.0);  // (x0, z0, x1, z1) : rectangle laissé aux tuiles fines

varying vec3 wpos;
varying vec3 wnrm;
varying vec3 w;
varying float snow;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	w = COLOR.rgb;
	snow = COLOR.a;
}

vec3 styl(vec3 t, vec3 mean, vec3 col) {
	vec3 r = t / mean;
	return col * mix(vec3(dot(r, vec3(0.333))), r, 0.45);
}

void fragment() {
	if (hole.z > hole.x && wpos.x > hole.x && wpos.x < hole.z && wpos.z > hole.y && wpos.z < hole.w) discard;
	vec3 n = normalize(wnrm);
	float up = n.y;
	vec3 ww = max(w, vec3(0.0));
	ww.b = max(ww.b, steep * smoothstep(0.75, 0.5, up));
	ww.r = max(ww.r, moss * smoothstep(0.65, 0.9, up));
	ww /= max(ww.r + ww.g + ww.b, 0.001);
	float fade = smoothstep(far_fade, far_fade * 0.4, length(wpos - CAMERA_POSITION_WORLD));
	vec2 top = wpos.xz * scale;
	vec3 g = styl(texture(grass_tex, top).rgb, grass_mean, grass_col);
	vec3 s = styl(texture(scree_tex, top * 1.3).rgb, scree_mean, scree_col);
	// roche : projection sur les trois plans, pondérée par la normale
	vec3 bw = pow(abs(n), vec3(4.0));
	bw /= bw.x + bw.y + bw.z;
	vec2 ux = wpos.zy * rock_scale, uy = wpos.xz * rock_scale, uz = wpos.xy * rock_scale;
	vec3 rt = texture(rock_tex, ux).rgb * bw.x + texture(rock_tex, uy).rgb * bw.y + texture(rock_tex, uz).rgb * bw.z;
	// relief de la photo sur la roche (normales des trois projections ramenées dans le monde)
	vec2 nx = texture(rock_nor, ux).rg * 2.0 - 1.0;
	vec2 ny = texture(rock_nor, uy).rg * 2.0 - 1.0;
	vec2 nz = texture(rock_nor, uz).rg * 2.0 - 1.0;
	vec3 dn = vec3(0.0, nx.y, nx.x * sign(n.x)) * bw.x + vec3(ny.x, 0.0, ny.y * sign(n.y)) * bw.y
			+ vec3(nz.x * sign(n.z), nz.y, 0.0) * bw.z;
	vec3 nn = normalize(n + dn * nor_strength * ww.b * fade);
	NORMAL = normalize((VIEW_MATRIX * vec4(nn, 0.0)).xyz);
	vec3 r = styl(rt, rock_mean, rock_col);
	vec3 c = g * ww.r + s * ww.g + r * ww.b;
	vec3 plain = grass_col * ww.r + scree_col * ww.g + rock_col * ww.b;
	c = mix(plain, c, fade);
	ALBEDO = mix(c, snow_col, clamp(snow, 0.0, 1.0));
}

void light() {
	float nd = dot(NORMAL, LIGHT);
	float lit = smoothstep(0.0, 0.06, nd) * smoothstep(0.35, 0.5, ATTENUATION);
	DIFFUSE_LIGHT += mix(vec3(0.42, 0.47, 0.64), vec3(1.0), lit) * LIGHT_COLOR / PI;
}
