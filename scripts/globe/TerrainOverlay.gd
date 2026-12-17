class_name TerrainOverlay
extends Node2D
## Projects transparent terrain illustrations beneath the port badges and ships.

const ATLAS := preload("res://assets/art/map/terrain_sprites.png")
const LOCATIONS := "res://data/baked/terrain_locations.json"
const CELL_SIZE := Vector2(160.0, 112.0)
const ATLAS_COLUMNS := 5
const SHOW_MOUNTAINS := false
const FIRST_FOREST_VARIANT := 10

var _camera: Camera3D
var _globe: GlobeView
var _camera_control: GlobeCamera
var _positions := PackedVector3Array()
var _variants := PackedInt32Array()
var _scales := PackedFloat32Array()


func setup(camera: Camera3D, globe: GlobeView, camera_control: GlobeCamera) -> void:
	_camera = camera
	_globe = globe
	_camera_control = camera_control
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(LOCATIONS))
	for row in data["placements"]:
		var variant := int(row[2])
		if not SHOW_MOUNTAINS and variant < FIRST_FOREST_VARIANT:
			continue
		_positions.append(GlobeMath.to_vec(float(row[0]), float(row[1])))
		_variants.append(variant)
		_scales.append(float(row[3]))
	_camera_control.view_changed.connect(queue_redraw)
	get_viewport().size_changed.connect(queue_redraw)
	queue_redraw()


func _draw() -> void:
	if _camera == null or _camera_control.d >= 2.65:
		return
	var camera_pos := _camera.global_position
	var facing := camera_pos.normalized()
	var globe_rotation := _globe.quaternion
	var horizon := 1.0 / _camera_control.d
	var zoom_alpha := 1.0 - smoothstep(1.75, 2.65, _camera_control.d)
	var view := get_viewport_rect().grow(52.0)
	var visible: Array[Vector3] = []
	for i in _positions.size():
		var point: Vector3 = globe_rotation * _positions[i]
		var depth := point.dot(facing)
		if depth <= horizon + 0.012:
			continue
		var pos := _camera.unproject_position(point)
		if view.has_point(pos):
			visible.append(Vector3(pos.x, pos.y, i))
	visible.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.y < b.y)
	for item in visible:
		var i := int(item.z)
		var point: Vector3 = globe_rotation * _positions[i]
		var pos := Vector2(item.x, item.y)
		var alpha := zoom_alpha * smoothstep(horizon + 0.012, horizon + 0.14, point.dot(facing))
		var width := clampf(23.0 / camera_pos.distance_to(point), 13.0, 90.0) * _scales[i]
		_draw_sprite(pos, width, _variants[i], alpha)


func _draw_sprite(pos: Vector2, width: float, variant: int, alpha: float) -> void:
	var cell := Vector2(variant % ATLAS_COLUMNS, floori(float(variant) / ATLAS_COLUMNS))
	var source := Rect2(cell * CELL_SIZE, CELL_SIZE)
	var size := CELL_SIZE * (width / CELL_SIZE.x)
	var destination := Rect2(pos - size * Vector2(0.5, 0.79), size)
	draw_texture_rect_region(ATLAS, destination, source, Color(Color.WHITE, alpha))
