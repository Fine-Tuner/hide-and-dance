extends RefCounted
class_name NightFx
## 술래 시야용 셰이더와 작은 텍스처들.

const DARK_SHADER := """
shader_type canvas_item;
uniform vec2 seeker_pos;
uniform float aim;
uniform float near_r;
uniform float cone_range;
uniform float cone_half;
uniform vec3 lights[24];
uniform int light_count;
uniform vec4 dark_color : source_color = vec4(0.02, 0.02, 0.07, 0.86);
varying vec2 wpos;

void vertex() {
	wpos = VERTEX;
}

void fragment() {
	vec2 p = floor(wpos / 2.0) * 2.0 + 1.0; // 2px 계단: 픽셀 아트 느낌
	vec2 d = p - seeker_pos;
	float dist = length(d);
	float lit = 1.0 - smoothstep(near_r * 0.75, near_r, dist);
	float a = atan(d.y, d.x) - aim;
	a = abs(atan(sin(a), cos(a)));
	float cone = (1.0 - smoothstep(cone_range * 0.8, cone_range, dist))
		* (1.0 - smoothstep(cone_half * 0.82, cone_half, a));
	lit = max(lit, cone);
	for (int i = 0; i < 24; i++) {
		if (i >= light_count) {
			break;
		}
		vec3 l = lights[i];
		lit = max(lit, 1.0 - smoothstep(l.z * 0.6, l.z, distance(p, l.xy)));
	}
	lit = floor(lit * 4.0 + 0.5) / 4.0;
	COLOR = vec4(dark_color.rgb, dark_color.a * (1.0 - lit));
}
"""

const SILHOUETTE_SHADER := """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.42, 0.46, 0.72, 1.0);
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(tint.rgb, c.a * tint.a);
}
"""

static var _dark_mat: ShaderMaterial
static var _sil_mat: ShaderMaterial
static var _twinkle: Texture2D


static func dark_material() -> ShaderMaterial:
	if _dark_mat == null:
		var sh := Shader.new()
		sh.code = DARK_SHADER
		_dark_mat = ShaderMaterial.new()
		_dark_mat.shader = sh
		_dark_mat.set_shader_parameter("near_r", MapData.NEAR_R)
		_dark_mat.set_shader_parameter("cone_range", MapData.CONE_RANGE)
		_dark_mat.set_shader_parameter("cone_half", MapData.CONE_HALF)
		refresh_lights()
	return _dark_mat


## 맵이 바뀌면 가로등 위치를 셰이더에 다시 넣는다
static func refresh_lights() -> void:
	if _dark_mat == null:
		return
	var arr := PackedVector3Array()
	for l: Array in MapData.lights():
		if arr.size() >= 24:
			break
		var p: Vector2 = l[0]
		arr.append(Vector3(p.x, p.y, float(l[1])))
	var count := arr.size()
	while arr.size() < 24:
		arr.append(Vector3(-9999, -9999, 0))
	_dark_mat.set_shader_parameter("lights", arr)
	_dark_mat.set_shader_parameter("light_count", count)


static func silhouette_material() -> ShaderMaterial:
	if _sil_mat == null:
		var sh := Shader.new()
		sh.code = SILHOUETTE_SHADER
		_sil_mat = ShaderMaterial.new()
		_sil_mat.shader = sh
	return _sil_mat


## 어둠 속 반짝임 5x5
static func twinkle() -> Texture2D:
	if _twinkle == null:
		var img := Image.create(5, 5, false, Image.FORMAT_RGBA8)
		var c := Color8(255, 236, 150)
		for i in 5:
			img.set_pixel(2, i, c)
			img.set_pixel(i, 2, c)
		img.set_pixel(2, 2, Color.WHITE)
		_twinkle = ImageTexture.create_from_image(img)
	return _twinkle
