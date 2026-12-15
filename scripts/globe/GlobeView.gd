class_name GlobeView
extends MeshInstance3D
## The globe sphere (R = 1) with globe.gdshader. The SDF texture size comes from Settings globe.sdf ("4k" / "2k").

## "_etc2" = the same SDF imported VRAM-compressed (ETC2 on Android), for the M1 device comparison (design.md §2.1).
const SDF_PATHS := {"4k": "res://data/baked/land_sdf_4k.png", "2k": "res://data/baked/land_sdf_2k.png",
	"4k_etc2": "res://data/baked/land_sdf_4k_etc2.png", "2k_etc2": "res://data/baked/land_sdf_2k_etc2.png"}
const SHADER := preload("res://shaders/globe.gdshader")

var material: ShaderMaterial


func _ready() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	sphere.radial_segments = 128
	sphere.rings = 64
	mesh = sphere
	material = ShaderMaterial.new()
	material.shader = SHADER
	set_sdf(str(Settings.data["globe"]["sdf"]))
	material_override = material


func set_sdf(size_key: String) -> void:
	var path: String = SDF_PATHS.get(size_key, SDF_PATHS["4k"])
	var tex: Texture2D = load(path)
	material.set_shader_parameter("land_sdf", tex)
	material.set_shader_parameter("tex_width", float(tex.get_width()) if tex != null else 4096.0)
