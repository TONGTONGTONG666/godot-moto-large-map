extends Node
## One lightweight view of the rear road, shared by the two cockpit lenses.
const MIRROR_SHADER = preload("res://assets/models/rearview.gdshader")
const CAPTURE_INTERVAL := 1.0 / 15.0
const BIKE_LAYER := 1 << 17
const VERGE_DETAIL_LAYER := 1 << 16
const WEATHER_PROPERTIES := [&"background_energy_multiplier", &"ambient_light_energy", &"fog_enabled",
	&"fog_light_color", &"fog_density", &"fog_sky_affect"]

var enabled := true
var compact_scene := false
var _clock := CAPTURE_INTERVAL
var _view: SubViewport
var _camera: Camera3D
var _material: ShaderMaterial
var _glass: MeshInstance3D
var _original: Material
var _world_environment: Environment

func bind_bike(bike_model: Node3D, vehicle: Node3D) -> void:
	_glass = bike_model.imported.find_child("StreetMirrorGlass", true, false)
	_original = _glass.material_override if is_instance_valid(_glass) else null
	_mark_vehicle(vehicle)
	_clock = CAPTURE_INTERVAL

func _mark_vehicle(node: Node) -> void:
	if node is VisualInstance3D:
		node.layers = (node.layers & ~1) | BIKE_LAYER
	for child in node.get_children():
		_mark_vehicle(child)

func update_view(delta: float, active: bool, bike_transform: Transform3D) -> void:
	if not is_instance_valid(_glass) or not active or not enabled:
		if is_instance_valid(_glass) and _glass.material_override != _original:
			_glass.material_override = _original
		_clock = CAPTURE_INTERVAL
		return
	if _view == null:
		_make_view()
	if _glass.material_override != _material:
		_glass.material_override = _material
	_clock += delta
	if _clock < CAPTURE_INTERVAL:
		return
	_clock = fmod(_clock, CAPTURE_INTERVAL)
	if _world_environment != null and _camera.environment != null:
		# The mirror uses a cheaper environment, but must follow the main view's weather and clock.
		for property: StringName in WEATHER_PROPERTIES:
			var value: Variant = _world_environment.get(property)
			if _camera.environment.get(property) != value:
				_camera.environment.set(property, value)
	var rear_axis := bike_transform.basis.z
	_camera.global_position = bike_transform * Vector3(0.0, 1.25, .42)
	_camera.look_at(_camera.global_position + rear_axis - Vector3.UP * .085, Vector3.UP)
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE

func _make_view() -> void:
	_view = SubViewport.new()
	_view.name = "RearView"
	_view.size = Vector2i(256, 128)
	_view.world_3d = get_viewport().find_world_3d()
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	_view.mesh_lod_threshold = 8.0 if compact_scene else 4.0
	_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
	add_child(_view)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.near = .90
	_camera.far = 62.0 if compact_scene else 110.0
	_camera.cull_mask = ((1 << 20) - 1) & ~(BIKE_LAYER | VERGE_DETAIL_LAYER)
	_world_environment = _view.find_world_3d().environment
	if _world_environment != null:
		var environment: Environment = _world_environment.duplicate()
		environment.ssao_enabled = false
		environment.ssil_enabled = false
		environment.ssr_enabled = false
		environment.glow_enabled = false
		_camera.environment = environment
	_view.add_child(_camera)
	_camera.current = true
	_material = ShaderMaterial.new()
	_material.shader = MIRROR_SHADER
	_material.set_shader_parameter("rear_view", _view.get_texture())
