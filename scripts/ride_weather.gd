extends Node3D

const Precipitation = preload("res://assets/weather/precipitation.gdshader")
const Surfaces = preload("res://scripts/ride_weather_surfaces.gd")
const DaylightSky = preload("res://assets/coast/daylight_sky.gdshader")
const OceanShader = preload("res://assets/coast/ocean.gdshader")
const ValleyMist = preload("res://assets/weather/valley_mist.gdshader")

enum Mode { SUNNY, RAIN, SNOW, LIGHT_RAIN, HEAVY_RAIN = 1 }
enum Quality { LOW, MEDIUM, HIGH }

const LABELS := ["晴", "大雨", "雪", "小雨"]
const STORM := [Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.34, 0.0)]
const SURFACE_TARGETS := [Vector2.ZERO, Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(0.42, 0.0)]
const PARTICLES := [Vector2i(380, 220), Vector2i(800, 440), Vector2i(1320, 720)]
const FALLOUT_SIZE := Vector3(23.0, 13.0, 27.0)
const ATMOSPHERE_INTERVAL := 0.05
const LIGHTNING_RAIN := 0.72
const LIGHTNING_MAIN := 0.09
const LIGHTNING_AFTER_START := 0.155
const LIGHTNING_AFTER := 0.14
const LIGHTNING_TINT := Color("#b3d5ff")
const THUNDER_RATE := 22050.0
const THUNDER_BUFFER := 0.18
const THUNDER_DURATION := 2.7
const SIERRA_MIST := [
	[Vector2(5387, 640), Vector3(144, 23, 107), 21.0, -.55],
	[Vector2(5488, 697), Vector3(190, 29, 132), 24.0, .36],
	[Vector2(5618, 727), Vector3(206, 33, 108), 24.0, -.27],
]

var mode: Mode = Mode.SUNNY
var quality: Quality = Quality.MEDIUM
var surface_state: Vector2:
	get: return _surface_state
var rainfall: float:
	get: return _storm.x
var lightning_flash: float:
	get: return _lightning_flash
var lightning_count: int:
	get: return _lightning_count
var morning_mist := 0.0
var aurora_override := -1.0
var aurora_floor := 0.0
var rainbow_override := -1.0

var _world_surfaces: Surfaces
var _camera: Camera3D
var _environment: Environment
var _sun: DirectionalLight3D
var _rain: MultiMeshInstance3D
var _snow: MultiMeshInstance3D
var _lighting_base := {}
var _last_lighting := {}
var _storm := Vector2.ZERO
var _storm_from := Vector2.ZERO
var _surface_state := Vector2.ZERO
var _surface_from := Vector2.ZERO
var _elapsed := 0.0
var _transition_seconds := 0.0
var _surface_seconds := 0.0
var _weather_time := 0.0
var _particles_warmed := false
var _atmosphere_clock := 0.0
var _last_surface := Vector2.ZERO
var _last_storm := Vector2.ZERO
var _lit_by_weather := false
var _sky_cover := 0.0
var _sky_material: ShaderMaterial
var _ocean_material: ShaderMaterial
var _daylight := 1.0
var _sky_strength := Vector2(-1.0, -1.0)
var _aurora_seconds := 0.0
var _aurora_update := 0.0
var _glitter_sun := Vector4.INF
var _rain_last_eye := Vector3.INF
var _rain_eye_motion := Vector3.ZERO
var _mist_banks: Node3D
var _mist_finish: ShaderMaterial
var _mist_density := 0.0
var _ridge_clouds: Node3D
var _cloud_finish: ShaderMaterial
var _lightning_flash := 0.0
var _lightning_count := 0
var _lightning_wait := 0.0
var _lightning_age := 0.0
var _lightning_peak := 0.0
var _sound_enabled := true
var _thunder_wait := -1.0
var _thunder_strength := 0.0
var _thunder_player: AudioStreamPlayer
var _thunder_playback: AudioStreamGeneratorPlayback
var _thunder_frames := PackedVector2Array()
var _thunder_frame := 0
var _thunder_filter := Vector2.ZERO
var _thunder_tail := 0.0
var _thunder_rng: RandomNumberGenerator

func _ready() -> void:
	process_priority = 100
	process_physics_priority = -20

func setup(world: Node3D, camera: Camera3D, environment: Environment = null,
		sun: DirectionalLight3D = null) -> void:
	if _lit_by_weather:
		_apply_atmosphere(Vector2.ZERO, false)
	if _world_surfaces != null:
		_world_surfaces.restore()
	_clear_mist()
	_camera = camera
	_environment = environment
	_sun = sun
	_lighting_base.clear()
	_last_lighting.clear()
	_sky_cover = 0.0
	_sky_material = null
	_ocean_material = null
	_glitter_sun = Vector4.INF
	_last_storm = Vector2.ZERO
	for child in world.get_children():
		if _environment == null and child is WorldEnvironment:
			_environment = child.environment
		if _sun == null and child is DirectionalLight3D:
			_sun = child
		if child is MeshInstance3D and child.material_override is ShaderMaterial:
			if child.material_override.shader == OceanShader:
				_ocean_material = child.material_override
	_world_surfaces = Surfaces.new()
	_world_surfaces.bind(world)
	if world.has_method("weather_surface_materials"):
		for material: ShaderMaterial in world.weather_surface_materials():
			register_surface_material(material)
	_world_surfaces.apply(_surface_state, _storm.x)
	_add_valley_mist(world)
	if _rain == null and DisplayServer.get_name() != "headless":
		_rain = _make_particles(false, PARTICLES[Quality.HIGH].x)
		_snow = _make_particles(true, PARTICLES[Quality.HIGH].y)
		set_quality(quality)
	_last_surface = _surface_state
	_atmosphere_clock = ATMOSPHERE_INTERVAL

func register_surface_material(material: Material) -> void:
	if _world_surfaces != null:
		_world_surfaces.register_surface_material(material)

func set_camera(camera: Camera3D) -> void:
	_camera = camera
	_rain_last_eye = Vector3.INF
	_rain_eye_motion = Vector3.ZERO

func set_weather(next_mode: Mode, seconds: float = 4.0) -> void:
	if next_mode < Mode.SUNNY or next_mode > Mode.LIGHT_RAIN:
		return
	if next_mode == mode and seconds > 0.0:
		return
	mode = next_mode
	_storm_from = _storm
	_surface_from = _surface_state
	_elapsed = 0.0
	_transition_seconds = maxf(0.0, seconds)
	var surface_lag := 2.0 if mode == Mode.SNOW else (2.3 if mode == Mode.SUNNY else 1.45)
	_surface_seconds = _transition_seconds * surface_lag
	_advance_weather(0.0)
	if mode != Mode.RAIN:
		_clear_lightning()
	_atmosphere_clock = ATMOSPHERE_INTERVAL

func set_quality(next_quality: Quality) -> void:
	if next_quality < Quality.LOW or next_quality > Quality.HIGH:
		return
	quality = next_quality
	if _rain != null:
		_rain.multimesh.visible_instance_count = PARTICLES[quality].x
		_snow.multimesh.visible_instance_count = PARTICLES[quality].y

func set_monterey_weather(wet: bool) -> void:
	aurora_override = 0.0
	set_weather(Mode.LIGHT_RAIN if wet else Mode.SUNNY, 0.0)
	if wet:
		_surface_state.x = 0.92
		_surface_from = _surface_state
	_world_surfaces.apply(_surface_state, _storm.x)

func _physics_process(delta: float) -> void:
	_advance_weather(delta)

func _advance_weather(delta: float) -> void:
	var duration := maxf(_transition_seconds, _surface_seconds)
	if delta > 0.0 and _elapsed >= duration:
		return
	_elapsed = minf(_elapsed + delta, duration)
	var storm_progress := 1.0 if _transition_seconds == 0.0 else smoothstep(0.0, _transition_seconds, _elapsed)
	var surface_progress := 1.0 if _surface_seconds == 0.0 else smoothstep(0.0, _surface_seconds, _elapsed)
	_storm = _storm_from.lerp(STORM[mode], storm_progress)
	_surface_state = _surface_from.lerp(SURFACE_TARGETS[mode], surface_progress)

func _process(delta: float) -> void:
	if mode == Mode.RAIN and _storm.x >= LIGHTNING_RAIN:
		_step_lightning(delta)
	if _world_surfaces == null:
		return
	_atmosphere_clock += delta
	if _atmosphere_clock >= ATMOSPHERE_INTERVAL:
		_atmosphere_clock = 0.0
		var changed := _surface_state != _last_surface or _storm != _last_storm
		if changed:
			_world_surfaces.apply(_surface_state, _storm.x)
			_last_surface = _surface_state
		if _storm != _last_storm:
			_apply_atmosphere(_storm)
		_update_sky_effects()
		if changed:
			_update_ocean()
		_update_valley_mist()
	if _sky_material != null and _sky_strength.x > 0.0:
		_aurora_seconds = fmod(_aurora_seconds + delta * 0.09, TAU)
		_aurora_update += delta
		if _aurora_update >= 0.25:
			_aurora_update = 0.0
			_sky_material.set_shader_parameter(&"aurora_phase", _aurora_seconds)
	_update_precipitation(delta)

func trigger_lightning_now(intensity := 1.0) -> void:
	if mode != Mode.RAIN or _storm.x < LIGHTNING_RAIN or intensity <= 0.0:
		return
	_lightning_count += 1
	_lightning_age = 0.0
	_lightning_peak = minf(intensity, 1.0)
	_lightning_wait = randf_range(7.0, 16.0)
	_set_lightning_flash(_lightning_peak)
	if _sound_enabled and DisplayServer.get_name() != "headless":
		_thunder_wait = randf_range(0.3, 1.8)
		_thunder_strength = _lightning_peak * lerpf(1.0, 0.42, (_thunder_wait - 0.3) / 1.5)

func set_sound_enabled(enabled: bool) -> void:
	_sound_enabled = enabled
	if not enabled:
		_cancel_thunder()

func _set_lightning_flash(value: float) -> void:
	if value == _lightning_flash:
		return
	_lightning_flash = value
	if _world_surfaces != null:
		_apply_atmosphere(_storm, true, false)

func _step_lightning(delta: float) -> void:
	if _thunder_wait >= 0.0 or _thunder_playback != null:
		_step_thunder(delta)
	if _lightning_peak > 0.0:
		_lightning_age += delta
		var brightness := 0.0
		if _lightning_age < LIGHTNING_MAIN:
			brightness = 1.0 - smoothstep(0.0, LIGHTNING_MAIN, _lightning_age)
		elif _lightning_age >= LIGHTNING_AFTER_START:
			var after_age := _lightning_age - LIGHTNING_AFTER_START
			brightness = 0.29 * smoothstep(0.0, 0.015, after_age) \
				* (1.0 - smoothstep(0.015, LIGHTNING_AFTER, after_age))
			if after_age >= LIGHTNING_AFTER:
				_lightning_peak = 0.0
		_set_lightning_flash(_lightning_peak * brightness)
	if _lightning_wait <= 0.0:
		_lightning_wait = randf_range(7.0, 16.0)
	_lightning_wait -= delta
	if _lightning_wait <= 0.0:
		trigger_lightning_now(randf_range(0.58, 1.0))

func _clear_lightning() -> void:
	_lightning_wait = 0.0
	_lightning_peak = 0.0
	_set_lightning_flash(0.0)
	_cancel_thunder()

func _cancel_thunder() -> void:
	_thunder_wait = -1.0
	if _thunder_player != null and _thunder_player.playing:
		_thunder_player.stop()
	_thunder_playback = null

func _step_thunder(delta: float) -> void:
	if _thunder_wait >= 0.0:
		_thunder_wait -= delta
		if _thunder_wait <= 0.0:
			_thunder_wait = -1.0
			_start_thunder()
	if _thunder_playback == null:
		return
	var remaining := int(THUNDER_DURATION * THUNDER_RATE) - _thunder_frame
	if remaining <= 0:
		_thunder_tail -= delta
		if _thunder_tail <= 0.0:
			_thunder_player.stop()
			_thunder_playback = null
		return
	var frames := mini(remaining, _thunder_playback.get_frames_available())
	if frames <= 0:
		return
	_thunder_frames.resize(frames)
	for index in frames:
		_thunder_frames[index] = _thunder_sample(float(_thunder_frame) / THUNDER_RATE)
		_thunder_frame += 1
	_thunder_playback.push_buffer(_thunder_frames)

func _start_thunder() -> void:
	if _thunder_player == null:
		var generator := AudioStreamGenerator.new()
		generator.mix_rate = THUNDER_RATE
		generator.buffer_length = THUNDER_BUFFER
		_thunder_player = AudioStreamPlayer.new()
		_thunder_player.name = "StormThunder"
		_thunder_player.stream = generator
		_thunder_player.volume_db = -9.0
		add_child(_thunder_player)
		_thunder_rng = RandomNumberGenerator.new()
	_thunder_frame = 0
	_thunder_filter = Vector2.ZERO
	_thunder_tail = THUNDER_BUFFER
	_thunder_player.play()
	_thunder_playback = _thunder_player.get_stream_playback() as AudioStreamGeneratorPlayback

func _thunder_sample(seconds: float) -> Vector2:
	_thunder_filter.x = lerpf(_thunder_filter.x, _thunder_rng.randf_range(-1.0, 1.0), 0.077)
	_thunder_filter.y = lerpf(_thunder_filter.y, _thunder_filter.x, 0.034)
	var attack := smoothstep(0.0, 0.045, seconds)
	var echo := 0.50 + 0.50 * pow(sin(seconds * 8.7 + sin(seconds * 4.3)), 2.0)
	var envelope := attack * exp(-seconds * 1.35) * echo \
		* (1.0 - smoothstep(1.8, THUNDER_DURATION, seconds))
	var rumble := (_thunder_filter.y * 2.8 + _thunder_filter.x * 0.32) \
		* envelope * _thunder_strength
	var stereo := _thunder_filter.x * envelope * _thunder_strength * 0.13
	return Vector2(rumble - stereo, rumble + stereo).clamp(Vector2(-0.85, -0.85), Vector2(0.85, 0.85))

func _add_valley_mist(world: Node3D) -> void:
	if _environment == null or DisplayServer.get_name() == "headless" \
			or RenderingServer.get_current_rendering_method() != "forward_plus" \
			or "is_monterey" in world or not "regional" in world or world.regional == null:
		return
	_mist_finish = ShaderMaterial.new()
	_mist_finish.shader = ValleyMist
	_mist_banks = Node3D.new()
	_mist_banks.name = "SierraValleyMist"
	add_child(_mist_banks)
	for bank: Array in SIERRA_MIST:
		var at: Vector2 = bank[0]
		var volume := FogVolume.new()
		volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		volume.size = bank[1]
		volume.rotation.y = bank[3]
		volume.material = _mist_finish
		_mist_banks.add_child(volume)
		volume.global_position = Vector3(at.x, world.height_at(at.x, at.y) + float(bank[2]), at.y)
	_mist_banks.hide()
	_cloud_finish = ShaderMaterial.new()
	_cloud_finish.shader = preload("res://assets/weather/hillside_cloud.gdshader")
	_ridge_clouds = Node3D.new()
	add_child(_ridge_clouds)
	for patch: Array in [[Vector2(4618,-161),Vector2(137,19),-1.13,7.0],
			[Vector2(4691,-276),Vector2(183,23),-1.0,9.0],
			[Vector2(5488,697),Vector2(204,26),.25,33.0]]:
		var at: Vector2 = patch[0]
		var panel := QuadMesh.new()
		panel.size = patch[1]
		var bank := MeshInstance3D.new()
		bank.mesh = panel
		bank.material_override = _cloud_finish
		bank.position = Vector3(at.x,world.height_at(at.x,at.y)+float(patch[3]),at.y)
		bank.rotation.y = patch[2]
		bank.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bank.visibility_range_end = 560
		_ridge_clouds.add_child(bank)
	_ridge_clouds.hide()

func _update_valley_mist() -> void:
	if _mist_finish == null or not is_instance_valid(_camera) or not _camera.is_inside_tree():
		return
	var eye := _camera.global_position
	var cloud := maxf(morning_mist*.62, maxf(_sky_cover,_storm.x))
	_ridge_clouds.visible = cloud > .015
	if _ridge_clouds.visible:
		_cloud_finish.set_shader_parameter("density",cloud*.52)
	var distance := Vector2(eye.x, eye.z).distance_to(Vector2(5472.0, 700.0))
	var rain_cloud := smoothstep(.08, .55, _storm.x)
	var amount := (.032 * rain_cloud + .015 * _storm.y) * (1.0 - smoothstep(360.0, 555.0, distance))
	if quality == Quality.LOW:
		amount = 0.0
	if is_equal_approx(amount, _mist_density):
		return
	_mist_density = amount
	_mist_finish.set_shader_parameter("weather_density", amount)
	var active := amount > .0001
	if active != _mist_banks.visible:
		_mist_banks.visible = active
		if active:
			_environment.volumetric_fog_length = 505.0
			_environment.volumetric_fog_density = 0.0
			_environment.volumetric_fog_ambient_inject = .65
			_environment.volumetric_fog_sky_affect = 0.0
		_environment.volumetric_fog_enabled = active

func _clear_mist() -> void:
	if _mist_banks == null:
		return
	if _environment != null and _mist_banks.visible:
		_environment.volumetric_fog_enabled = false
	_mist_banks.queue_free()
	_ridge_clouds.queue_free()
	_mist_banks = null
	_mist_finish = null
	_mist_density = 0.0

func _update_precipitation(delta: float) -> void:
	if _rain == null:
		return
	if not is_instance_valid(_camera) or not _camera.is_inside_tree():
		_rain.hide()
		_snow.hide()
		return
	if _storm == Vector2.ZERO and _particles_warmed:
		_rain.hide()
		_snow.hide()
		_rain_last_eye = Vector3.INF
		_rain_eye_motion = Vector3.ZERO
		return
	_weather_time += delta
	var anchor := _camera.get_global_transform_interpolated().origin
	var velocity := Vector3.ZERO
	if delta > 0.0 and _rain_last_eye.distance_squared_to(anchor) < 64.0:
		velocity = ((anchor - _rain_last_eye) / delta).limit_length(95.0)
	_rain_last_eye = anchor
	_rain_eye_motion = _rain_eye_motion.lerp(velocity, 1.0 - exp(-delta * 9.0))
	_rain.material_override.set_shader_parameter("eye_motion", _rain_eye_motion)
	_show_particles(_rain, anchor, _storm.x)
	_show_particles(_snow, anchor, _storm.y)
	if not _particles_warmed and not RenderingServer.frame_post_draw.is_connected(_finish_particle_warmup):
		RenderingServer.frame_post_draw.connect(_finish_particle_warmup, CONNECT_ONE_SHOT)

func _finish_particle_warmup() -> void:
	_particles_warmed = true

func _make_particles(is_snow: bool, count: int) -> MultiMeshInstance3D:
	var flakes := MultiMeshInstance3D.new()
	flakes.name = "SnowFlakes" if is_snow else "RainStreaks"
	flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flakes.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	flakes.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = QuadMesh.new()
	multimesh.instance_count = count
	multimesh.custom_aabb = AABB(-FALLOUT_SIZE * 0.5 - Vector3.ONE, FALLOUT_SIZE + Vector3.ONE * 2.0)
	var random := RandomNumberGenerator.new()
	random.seed = 315969 if is_snow else 271787
	for index in count:
		multimesh.set_instance_transform(index, Transform3D.IDENTITY)
		multimesh.set_instance_custom_data(index, Color(random.randf(), random.randf(),
			random.randf(), random.randf()))
	flakes.multimesh = multimesh
	var material := ShaderMaterial.new()
	material.shader = Precipitation
	material.set_shader_parameter("snow", is_snow)
	material.set_shader_parameter("intensity", 0.0)
	material.set_shader_parameter("fall_volume", FALLOUT_SIZE)
	flakes.material_override = material
	flakes.hide()
	add_child(flakes)
	flakes.top_level = true
	return flakes

func _show_particles(particles: MultiMeshInstance3D, anchor: Vector3, intensity: float) -> void:
	particles.visible = not _particles_warmed or intensity > 0.0
	if particles.visible:
		particles.global_position = anchor
		particles.material_override.set_shader_parameter("intensity", intensity)
		particles.material_override.set_shader_parameter("weather_time", _weather_time)

func _update_sky_effects() -> void:
	if _sky_material == null:
		return
	var darkness := 1.0 - smoothstep(0.0, 0.32, _daylight)
	var aurora := aurora_override if aurora_override >= 0.0 else maxf(darkness * lerpf(0.78, 0.28, maxf(_storm.x, _storm.y)), aurora_floor)
	var rainbow := rainbow_override
	if rainbow < 0.0:
		rainbow = 0.0
		if mode == Mode.SUNNY:
			rainbow = 0.80 * smoothstep(0.35, 0.53, _daylight) * smoothstep(0.25, 0.275, _surface_state.x) \
				* (1.0 - smoothstep(0.012, 0.085, _storm.x)) * (1.0 - _storm.y)
	var strength := Vector2(snappedf(clampf(aurora, 0.0, 1.5), 0.005), snappedf(clampf(rainbow, 0.0, 1.0), 0.005))
	if strength.x != _sky_strength.x:
		_sky_material.set_shader_parameter(&"aurora_strength", strength.x)
	if strength.y != _sky_strength.y:
		_sky_material.set_shader_parameter(&"rainbow_strength", strength.y)
		if strength.y > 0.0 and _sky_strength.y <= 0.0 and is_instance_valid(_sun):
			_sky_material.set_shader_parameter(&"sun_direction", _sun.global_basis.z)
	_sky_strength = strength

func _update_ocean() -> void:
	if _ocean_material == null or not is_instance_valid(_sun):
		return
	var direction := _sun.global_basis.z
	var strength := smoothstep(0.19, 0.54, _daylight) * (1.0 - smoothstep(0.53, 0.81, direction.y)) \
		* (1.0 - smoothstep(0.0, 0.42, maxf(_storm.x, _storm.y)))
	var glitter := Vector4(direction.x, direction.y, direction.z, strength) if strength > 0.0 else Vector4.ZERO
	if glitter != _glitter_sun:
		_ocean_material.set_shader_parameter(&"glitter_sun", glitter)
		_glitter_sun = glitter

func refresh_daylight(day: float = 1.0) -> void:
	if _sky_material == null and _environment != null and _environment.sky != null:
		var material := _environment.sky.sky_material as ShaderMaterial
		if material != null and material.shader == DaylightSky:
			_sky_material = material
			_sky_strength = Vector2(-1.0, -1.0)
	if _ocean_material != null and (_glitter_sun == Vector4.INF or day != _daylight):
		_ocean_material.set_shader_parameter(&"night_reflection", 1.0 - day)
	_daylight = day
	_update_sky_effects()
	if _sky_material != null and _sky_strength.y > 0.0 and is_instance_valid(_sun):
		_sky_material.set_shader_parameter(&"sun_direction", _sun.global_basis.z)
	_update_ocean()
	if _lightning_flash == 0.0:
		for property: StringName in [&"light_energy", &"light_color", &"ambient_light_energy",
				&"fog_light_color", &"fog_density", &"adjustment_saturation", &"adjustment_contrast"]:
			_last_lighting.erase(property)
	if _storm != Vector2.ZERO or _lit_by_weather:
		_apply_atmosphere(_storm)

func _base_property(target: Object, property: StringName) -> Variant:
	var current: Variant = target.get(property)
	if not _last_lighting.has(property) or current != _last_lighting[property]:
		_lighting_base[property] = current
	return _lighting_base[property]

func _write_property(target: Object, property: StringName, value: Variant) -> void:
	if target.get(property) != value:
		target.set(property, value)
	_last_lighting[property] = target.get(property)

func _apply_atmosphere(storm: Vector2, allow_lightning := true, record_storm := true) -> void:
	if record_storm:
		_last_storm = storm
	var cover := clampf(storm.x + storm.y, 0.0, 1.0)
	var lightning_energy := _lightning_flash if allow_lightning else 0.0
	# 小雨先压低云层亮度，随后路面逐渐变湿。
	var rain_clouds := 1.0 - pow(1.0 - storm.x, 2.7)
	var cold := Color("#829eae").lerp(Color("#b9c8d5"), storm.y)
	if _environment != null:
		# 量化云量变化，稳定天气下不重复刷新天空辐射贴图。
		var sky_material := _environment.sky.sky_material as ShaderMaterial if _environment.sky != null else null
		var next_cover := snappedf(lerpf(rain_clouds * .96, .76, storm.y), .010)
		if sky_material != null and sky_material.shader == DaylightSky and next_cover != _sky_cover:
			sky_material.set_shader_parameter("overcast", next_cover)
			_sky_cover = next_cover
		var fog: Color = _base_property(_environment, &"fog_light_color")
		var lightness := clampf(fog.get_luminance() / 0.76, 0.10, 1.0)
		var storm_fog := Color(cold.r * lightness, cold.g * lightness, cold.b * lightness, fog.a)
		var density: float = _base_property(_environment, &"fog_density")
		var sky_fog: float = _base_property(_environment, &"fog_sky_affect")
		var sky_energy: float = _base_property(_environment, &"background_energy_multiplier")
		var ambient: float = _base_property(_environment, &"ambient_light_energy")
		var saturation: float = _base_property(_environment, &"adjustment_saturation")
		var contrast: float = _base_property(_environment, &"adjustment_contrast")
		var fog_enabled: bool = _base_property(_environment, &"fog_enabled")
		_write_property(_environment, &"fog_enabled", fog_enabled or cover > 0.0)
		_write_property(_environment, &"fog_density", density + rain_clouds * .00056 + storm.y * .00169)
		_write_property(_environment, &"fog_sky_affect", lerpf(sky_fog, 0.39, storm.x * .47 + storm.y * .82))
		_write_property(_environment, &"fog_light_color",
			fog.lerp(storm_fog, cover * .62).lerp(LIGHTNING_TINT, lightning_energy * .46))
		_write_property(_environment, &"background_energy_multiplier",
			sky_energy * (1.0 - 0.16 * storm.x - 0.09 * storm.y) + lightning_energy * 3.25)
		_write_property(_environment, &"ambient_light_energy",
			ambient * (1.0 + .12 * rain_clouds) + lightning_energy * .78)
		_write_property(_environment, &"adjustment_saturation", saturation * (1.0 - .05 * rain_clouds))
		_write_property(_environment, &"adjustment_contrast", contrast + .012 * rain_clouds)
	if is_instance_valid(_sun):
		var energy: float = _base_property(_sun, &"light_energy")
		var tint: Color = _base_property(_sun, &"light_color")
		_write_property(_sun, &"light_energy",
			energy * (1.0 - lerpf(.83 * rain_clouds, .56, storm.y)) + lightning_energy * 2.15)
		_write_property(_sun, &"light_color",
			tint.lerp(cold, rain_clouds * .78 + storm.y * .22).lerp(LIGHTNING_TINT, lightning_energy))
	_lit_by_weather = cover > 0.0

func _exit_tree() -> void:
	if _lit_by_weather:
		_apply_atmosphere(Vector2.ZERO, false)
	_clear_mist()
	if _world_surfaces != null:
		_world_surfaces.restore()
