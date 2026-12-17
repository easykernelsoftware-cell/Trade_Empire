shader_type spatial;
// Globe surface (design.md §2.1, art-direction.md §2.1): land SDF coastline with an outline, shelf band, graticule.
// No lighting, shadows or post-processing. The texture is equirectangular, sampled from the object-space position,
// so there is no UV seam and the poles stay clean.
// Axis convention (shared with GlobeMath.gd): +Y = north pole, lon 0 / lat 0 = +Z, lon +90 = +X.
render_mode unshaded, cull_back;

// Data, not color: no source_color (that would convert the distances from sRGB and move the coastline).
// repeat_enable joins the left and right edges (lon -180 / +180) when filtering; v is clamped below so the poles never wrap.
uniform sampler2D land_sdf : filter_linear_mipmap, repeat_enable;
uniform sampler2D land_details : filter_linear_mipmap, repeat_enable;
uniform sampler2D land_details_asia : filter_linear_mipmap, repeat_disable;
uniform bool show_rivers = false;
uniform float tex_width = 4096.0;      // SDF texture width in px (distances below are in these px)
uniform float fine_range = 4.0;        // must match tools/bake_land_sdf.py FINE_RANGE
uniform float coarse_range = 32.0;     // must match tools/bake_land_sdf.py COARSE_RANGE

uniform vec4 deep_sea : source_color = vec4(0.122, 0.651, 0.800, 1.0);    // #1FA6CC
uniform vec4 shelf : source_color = vec4(0.384, 0.827, 0.871, 1.0);       // #62D3DE
uniform vec4 coast_line : source_color = vec4(0.169, 0.616, 0.690, 1.0);  // #2B9DB0
uniform vec4 land : source_color = vec4(0.984, 0.945, 0.863, 1.0);        // #FBF1DC
uniform vec4 grid_land : source_color = vec4(0.914, 0.867, 0.776, 1.0);   // #E9DDC6
uniform vec4 grid_sea : source_color = vec4(0.302, 0.729, 0.847, 1.0);    // #4DBAD8
uniform vec4 river_ink : source_color = vec4(0.102, 0.439, 0.510, 1.0);

// Band widths in texture px of a 4K texture (scaled for 2K by tex_width).
uniform float shelf_px = 9.0;          // shelf / deep-sea edge: a crisp line, antialiased over ~1 screen px
uniform float grid_step_deg = 10.0;
uniform float grid_width_px = 1.2;     // screen px
uniform float coast_line_px = 2.0;     // screen px: outline drawn on the sea side of the coast, same width at every zoom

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

// Cubic B-spline sample from 4 bilinear taps (mip 0): smooth contours where one texel spans many screen px,
// instead of the kinks of plain bilinear filtering.
vec4 sample_bicubic(sampler2D tex, vec2 uv, vec2 size) {
	vec2 p = uv * size - 0.5;
	vec2 i = floor(p);
	vec2 f = p - i;
	vec2 f2 = f * f;
	vec2 f3 = f2 * f;
	vec2 w0 = (1.0 - 3.0 * f + 3.0 * f2 - f3) / 6.0;
	vec2 w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0;
	vec2 w3 = f3 / 6.0;
	vec2 g0 = w0 + w1;
	vec2 g1 = w2 + w3;
	vec2 h0 = (i - 0.5 + w1 / g0) / size;
	vec2 h1 = (i + 1.5 + w3 / g1) / size;
	vec4 s00 = textureLod(tex, vec2(h0.x, h0.y), 0.0);
	vec4 s10 = textureLod(tex, vec2(h1.x, h0.y), 0.0);
	vec4 s01 = textureLod(tex, vec2(h0.x, h1.y), 0.0);
	vec4 s11 = textureLod(tex, vec2(h1.x, h1.y), 0.0);
	return g0.y * (g0.x * s00 + g1.x * s10) + g1.y * (g0.x * s01 + g1.x * s11);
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
	// Zoomed in (a texel wider than ~2 screen px): blend in the bicubic sample. Zoomed out keeps the single mipmapped tap.
	vec2 tex_size = vec2(textureSize(land_sdf, 0));
	float texels_per_px = max(length(vec2(gx.x, gy.x) * tex_size), length(vec2(gx.y, gy.y) * tex_size));
	float cubic_t = 1.0 - smoothstep(0.35, 0.6, texels_per_px);
	if (cubic_t > 0.0) {
		s = mix(s, sample_bicubic(land_sdf, uv, tex_size), cubic_t);
	}

	float px_scale = tex_width / 4096.0;   // band widths are authored for 4K
	float d_fine = (s.r - 0.5) * 2.0 * fine_range / px_scale;      // in 4K px, > 0 = land
	float d_coarse = (s.g - 0.5) * 2.0 * coarse_range / px_scale;
	float aa = max(fwidth(d_fine), 0.0001);
	float aa_c = max(fwidth(d_coarse), 0.0001);

	// Distance to the coast in screen px (> 0 = land): the fine field where it is not clamped, else the coarse one
	// (zoomed out, a few screen px span more than the fine range).
	float fine_ok = fine_range / px_scale * 0.75;
	float d_scr = abs(d_fine) < fine_ok ? d_fine / aa : d_coarse / aa_c;

	// Sea: deep -> shelf (crisp edge); coast outline on top.
	float shelf_t = 1.0 - smoothstep(shelf_px - aa_c, shelf_px + aa_c, -d_coarse);
	vec3 sea = mix(deep_sea.rgb, shelf.rgb, shelf_t);
	float line_t = 1.0 - smoothstep(coast_line_px - 0.5, coast_line_px + 0.5, -d_scr);
	float land_t = smoothstep(-0.5, 0.5, d_scr);

	// Graticule: constant screen width.
	vec2 deg = vec2(degrees(lon), degrees(lat)) / grid_step_deg;
	vec2 f = abs(fract(deg + 0.5) - 0.5);
	vec2 w = vec2(fwidth(deg.x), fwidth(deg.y)) * grid_width_px;
	float lon_line = 1.0 - smoothstep(w.x * 0.5, w.x, f.x);
	lon_line *= 1.0 - smoothstep(0.85, 0.95, abs(p.y));   // meridians fade out near the poles
	float lat_line = 1.0 - smoothstep(w.y * 0.5, w.y, f.y);
	float grid = max(lon_line, lat_line) * 0.85;

	vec3 sea_c = mix(mix(sea, grid_sea.rgb, grid), coast_line.rgb, line_t);
	vec3 land_c = mix(land.rgb, grid_land.rgb, grid);
	float river = textureGrad(land_details, uv, vec2(gx.x, gy.x), vec2(gx.y, gy.y)).r;
	// Regional raster bounds in bake_land_details.py: lon 65..150, lat -10..55.
	vec2 asia_uv = (vec2(degrees(lon), -degrees(lat)) - vec2(65.0, -55.0)) / vec2(85.0, 65.0);
	vec2 asia_edge = min(asia_uv, 1.0 - asia_uv);
	float asia_weight = smoothstep(0.0, 0.065, min(asia_edge.x, asia_edge.y));
	float camera_distance = distance(CAMERA_POSITION_WORLD, NODE_POSITION_WORLD);
	if (asia_weight > 0.0) {
		vec2 asia_scale = vec2(360.0 / 85.0, 180.0 / 65.0);
		vec2 ax = vec2(gx.x, gy.x) * asia_scale;
		vec2 ay = vec2(gx.y, gy.y) * asia_scale;
		vec2 sample_rg = textureGrad(land_details_asia, asia_uv, ax, ay).rg;
		vec2 size = vec2(textureSize(land_details_asia, 0));
		float aa_river = max(0.08, 0.55 * max(length(ax * size), length(ay * size)));
		float river_distance = (sample_rg.g * 255.0 - 128.0) * (3.0 / 127.0);
		float crisp_river = 1.0 - smoothstep(-aa_river, aa_river, river_distance - 0.12);
		float asia_river = mix(sample_rg.r, crisp_river, 1.0 - smoothstep(1.35, 1.85, camera_distance));
		river = mix(river, asia_river, asia_weight);
	}
	float detail_strength = mix(0.45, 1.0, 1.0 - smoothstep(1.4, 3.1, camera_distance));
	if (show_rivers) {
		land_c = mix(land_c, river_ink.rgb, river * detail_strength);
	}
	ALBEDO = mix(sea_c, land_c, land_t);
}
