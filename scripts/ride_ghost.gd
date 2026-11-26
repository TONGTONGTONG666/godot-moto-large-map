extends Node3D

const BikeVisual = preload("res://scripts/detailed_bike.gd")
const SHADER = preload("res://scripts/ride_ghost.gdshader")

var _visual: Node3D
var _material: ShaderMaterial
var _last_time := 0.0

func setup(profile: Dictionary) -> void:
	_visual = BikeVisual.new()
	_visual.profile = profile
	add_child(_visual)
	_visual.display_label.hide()
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	for mesh: MeshInstance3D in _visual.find_children("*", "MeshInstance3D", true, false):
		mesh.material_override = _material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	hide()

func show_frame(frame: Dictionary, clock: float, bike_position: Vector3, camera_position: Vector3) -> void:
	global_transform = frame.pose
	_visual.animate(frame.speed/3.6, frame.steering, 0.0, 0, clampf(clock-_last_time, 0.0, .1))
	_last_time = clock
	var opacity := smoothstep(2.5, 5.0, camera_position.distance_to(global_position))
	opacity *= smoothstep(1.8, 4.5, bike_position.distance_to(global_position))
	_material.set_shader_parameter("opacity", opacity)
	visible = opacity > .02
