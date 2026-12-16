shader_type spatial;
// Globe surface (design.md §2.1, art-direction.md §2.1): land SDF coastline, shelf and foam bands, graticule.
// No lighting, shadows or post-processing. The texture is equirectangular, sampled from the object-space position,
// so there is no UV seam and the poles stay clean.
// Axis convention (shared with GlobeMath.gd): +Y = north pole, lon 0 / lat 0 = +Z, lon +90 = +X.
render_mode unshaded, cull_back;

// Data, not color: no source_color (that would convert the distances from sRGB and move the coastline).
// repeat_enable joins the left and right edges (lon -180 / +180) when filtering; v is clamped below so the poles never wrap.
uniform sampler2D land_sdf : filter_linear_mipmap, repeat_enable;
uniform float tex_width = 4096.0;      // SDF texture width in px (distances below are in these px)
uniform float fine_range = 4.0;        // must match tools/bake_land_sdf.py FINE_RANGE
uniform float coarse_range = 32.0;     // must match tools/bake_land_sdf.py COARSE_RANGE

uniform vec4 deep_sea : source_color = vec4(0.122, 0.651, 0.800, 1.0);    // #1FA6CC
uniform vec4 shelf : source_color = vec4(0.384, 0.827, 0.871, 1.0);       // #62D3DE
uniform vec4 foam : source_color = vec4(0.902, 0.980, 0.965, 1.0);        // #E6FAF6
uniform vec4 land : source_color = vec4(0.984, 0.945, 0.863, 1.0);        // #FBF1DC
uniform vec4 grid_land : source_color = vec4(0.914, 0.867, 0.776, 1.0);   // #E9DDC6
uniform vec4 grid_sea : source_color = vec4(0.302, 0.729, 0.847, 1.0);    // #4DBAD8

// Band widths in texture px of a 4K texture (scaled for 2K by tex_width).
uniform float foam_px = 1.6;
uniform float shelf_px = 9.0;          // shelf / deep-sea edge: a crisp line, antialiased over ~1 screen px
uniform float grid_step_deg = 10.0;
uniform float grid_width_px = 1.2;     // screen px

varying vec3 obj_pos;


void vertex() {
	obj_pos = VERTEX;
}

// Picks the derivative of the two longitude parametrisations that has no jump at the antimeridian.
vec2 seamless_grad(float u, vec2 du_a) {
	float u2 = fract(u + 0.5);
	vec2 du_b = vec2(dFdx(u2), dFdy(u2));
	return dot(du_a, du_a) < dot(du_b, du_b) ? du_a : du_b;
}

void fragment() {
	vec3 p = normalize(obj_pos);
	float lon = atan(p.x, p.z);
	float lat = asin(clamp(p.y, -1.0, 1.0));
	vec2 uv = vec2(lon / (2.0 * PI) + 0.5, 0.5 - lat / PI);
	float half_texel_v = 0.5 / float(textureSize(land_sdf, 0).y);
	uv.y = clamp(uv.y, half_texel_v, 1.0 - half_texel_v);
	vec2 gx = vec2(dFdx(uv.x), dFdy(uv.x));
	gx = seamless_grad(uv.x, gx);
	vec2 gy = vec2(dFdx(uv.y), dFdy(uv.y));
	vec4 s = textureGrad(land_sdf, uv, vec2(gx.x, gy.x), vec2(gx.y, gy.y));

	float px_scale = tex_width / 4096.0;   // band widths are authored for 4K
	float d_fine = (s.r - 0.5) * 2.0 * fine_range / px_scale;      // in 4K px, > 0 = land
	float d_coarse = (s.g - 0.5) * 2.0 * coarse_range / px_scale;
	float aa = max(fwidth(d_fine), 0.001);

	// Sea: deep -> shelf (crisp edge) -> foam ring right at the coast.
	float aa_c = max(fwidth(d_coarse), 0.001);
	float shelf_t = 1.0 - smoothstep(shelf_px - aa_c, shelf_px + aa_c, -d_coarse);
	vec3 sea = mix(deep_sea.rgb, shelf.rgb, shelf_t);
	float foam_t = 1.0 - smoothstep(foam_px - aa, foam_px + aa, -d_fine);
	sea = mix(sea, foam.rgb, foam_t);
	float land_t = smoothstep(-aa, aa, d_fine);

	// Graticule: constant screen width.
	vec2 deg = vec2(degrees(lon), degrees(lat)) / grid_step_deg;
	vec2 f = abs(fract(deg + 0.5) - 0.5);
	vec2 w = vec2(fwidth(deg.x), fwidth(deg.y)) * grid_width_px;
	float lon_line = 1.0 - smoothstep(w.x * 0.5, w.x, f.x);
	lon_line *= 1.0 - smoothstep(0.85, 0.95, abs(p.y));   // meridians fade out near the poles
	float lat_line = 1.0 - smoothstep(w.y * 0.5, w.y, f.y);
	float grid = max(lon_line, lat_line) * 0.85;

	vec3 sea_c = mix(sea, grid_sea.rgb, grid * (1.0 - foam_t));
	vec3 land_c = mix(land.rgb, grid_land.rgb, grid);
	ALBEDO = mix(sea_c, land_c, land_t);
}
