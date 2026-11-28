extends RefCounted

const Weather = preload("res://scripts/ride_weather.gd")
const DaylightSky = preload("res://assets/coast/daylight_sky.gdshader")
const LampVolume = preload("res://assets/weather/lamp_volume_cone.gdshader")
const StormPanorama = preload("res://assets/surfaces/kloofendal_overcast_puresky_2k.hdr")
const FORECAST := [
	[Weather.Mode.SUNNY, 175.0],
	[Weather.Mode.LIGHT_RAIN, 30.0], [Weather.Mode.HEAVY_RAIN, 49.0], [Weather.Mode.LIGHT_RAIN, 24.0],
	[Weather.Mode.SUNNY, 185.0], [Weather.Mode.SNOW, 107.0], [Weather.Mode.SUNNY, 155.0],
]
const MANUAL_MODES := [Weather.Mode.SUNNY, Weather.Mode.LIGHT_RAIN, Weather.Mode.HEAVY_RAIN, Weather.Mode.SNOW]
const MANUAL_TRANSITION := 5.0
const HOURS_PER_DAY := 24.0
const HOUR_SPEED := .009
const LIGHTING_INTERVAL := .35
const HEADLAMP_ENERGY := 6.5
const HEADLAMP_MOUNT := Transform3D(Basis(Vector3.RIGHT, -3.6 * PI / 180.0), Vector3(0.0, .92, -.73))
const COCKPIT_FILL_MOUNT := Vector3(0.0, 1.66, -.79)
const MONTEREY_HOURS := [11.5, 17.75, 21.5]
const MONTEREY_SUN := [Vector2(-58.0, -142.0), Vector2(-8.0, 73.0), Vector2(-26.0, 105.0)]
const MONTEREY_KEY := [Color("#fff5e9"), Color("#ffb675"), Color("#7d9dcc")]
const MONTEREY_FOG := [Color("#b0c4d1"), Color("#db9d73"), Color("#23394e")]

var hour := 15.6
var automatic := true
var running := true
var night_level: float = 0.0
var street_lamps := false
var _forecast_index := 0
var _forecast_time := 0.0
var _lighting_time := 0.0
var _world: Node3D
var _weather: Weather
var _bike: Node3D
var _traffic: Node
var _lamp: SpotLight3D
var _lamp_beam: MeshInstance3D
var _lamp_air: ShaderMaterial
var _cockpit_fill: OmniLight3D
var _sky: ShaderMaterial
var _sky_phase := Vector2(-1.0, -1.0)
var _environment: Environment
var _sun: DirectionalLight3D
var _cinema_bias := Vector3.ZERO
var _sunlit_materials: Array[ShaderMaterial] = []
var _last_sunlight := -1.0
var _monterey_light := -1

func setup(world: Node3D, weather: Weather, bike: Node3D, bike_layer: int = 0) -> void:
	_world = world
	_weather = weather
	_sunlit_materials.clear()
	_last_sunlight = -1.0
	if weather._world_surfaces != null:
		var surfaces := weather._world_surfaces
		for material: ShaderMaterial in surfaces._bound_materials + surfaces._manual_materials:
			if material.shader != null and material.shader.code.contains("uniform float coast_sunlight"):
				_sunlit_materials.append(material)
	_bike = bike
	_traffic = world.get("town_traffic") if "town_traffic" in world else null
	_environment = null
	_sun = null
	_sky = null
	_sky_phase = Vector2(-1.0, -1.0)
	for child: Node in world.get_children():
		if child is WorldEnvironment:
			_environment = child.environment
			if _environment == null or _environment.sky == null:
				continue
			var sky := _environment.sky
			var panorama := sky.sky_material as PanoramaSkyMaterial
			if panorama != null:
				_sky = ShaderMaterial.new()
				_sky.shader = DaylightSky
				_sky.set_shader_parameter("panorama", panorama.panorama)
				sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
				sky.radiance_size = Sky.RADIANCE_SIZE_128
				sky.sky_material = _sky
			elif sky.sky_material is ShaderMaterial and sky.sky_material.shader == DaylightSky:
				_sky = sky.sky_material
			if _sky != null:
				_sky.set_shader_parameter("storm_panorama", StormPanorama)
		elif child is DirectionalLight3D:
			_sun = child
	if not is_instance_valid(_lamp):
		_lamp = SpotLight3D.new()
		_lamp.name = "RideHeadlamp"
		_lamp.light_color = Color("#f0eee1")
		_lamp.light_energy = 0.0
		_lamp.spot_range = 92.0
		_lamp.spot_angle = 29.5
		_lamp.spot_angle_attenuation = 1.63
		_lamp.spot_attenuation = .69
		_lamp.shadow_enabled = false
		_lamp.hide()
		bike.add_child(_lamp)
		if DisplayServer.get_name() != "headless":
			_mount_headlamp_beam()
	elif _lamp.get_parent() != bike:
		_lamp.reparent(bike, false)
	if bike_layer != 0 and DisplayServer.get_name() != "headless":
		if not is_instance_valid(_cockpit_fill):
			_cockpit_fill = OmniLight3D.new()
			_cockpit_fill.name = "CockpitSkyFill"
			_cockpit_fill.light_color = Color("#bacbde")
			_cockpit_fill.light_specular = .12
			_cockpit_fill.omni_range = 1.58
			_cockpit_fill.omni_attenuation = 1.42
			_cockpit_fill.light_energy = 0.0
			_cockpit_fill.hide()
			bike.add_child(_cockpit_fill)
		elif _cockpit_fill.get_parent() != bike:
			_cockpit_fill.reparent(bike, false)
		_cockpit_fill.light_cull_mask = bike_layer
	aim_headlamp(Transform3D.IDENTITY)
	set_hour(hour)

func _mount_headlamp_beam() -> void:
	var cone := CylinderMesh.new()
	cone.height = 1.0
	cone.top_radius = .022
	cone.bottom_radius = 1.0
	cone.radial_segments = 24
	cone.cap_top = false
	cone.cap_bottom = false
	_lamp_air = ShaderMaterial.new()
	_lamp_air.shader = LampVolume
	_lamp_air.render_priority = 1
	_lamp_beam = MeshInstance3D.new()
	_lamp_beam.name = "RideHeadlampBeam"
	_lamp_beam.mesh = cone
	_lamp_beam.material_override = _lamp_air
	_lamp_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 聚光灯沿本地负 Z 轴照射，锥尖略微离开灯罩。
	_lamp_beam.transform = Transform3D(Basis(Vector3.RIGHT, PI * .5)
		.scaled_local(Vector3(5.6, 22.0, 5.6)), Vector3(0, 0, -11.35))
	_lamp_beam.hide()
	_lamp.add_child(_lamp_beam)

func aim_headlamp(chassis: Transform3D) -> void:
	if is_instance_valid(_lamp):
		_lamp.transform = chassis * HEADLAMP_MOUNT
	if is_instance_valid(_cockpit_fill):
		_cockpit_fill.position = chassis * COCKPIT_FILL_MOUNT

func step(delta: float) -> void:
	if not running or _monterey_light >= 0:
		return
	_forecast_time += delta
	while _forecast_time >= float(FORECAST[_forecast_index][1]):
		_forecast_time -= float(FORECAST[_forecast_index][1])
		_forecast_index = (_forecast_index+1)%FORECAST.size()
		if automatic:
			_weather.set_weather(FORECAST[_forecast_index][0], 12.0)
	hour = fposmod(hour + delta * HOUR_SPEED, HOURS_PER_DAY)
	var harbor := _harbor_blend()
	var solar := _update_local_lighting(harbor)
	_lighting_time += delta
	if _lighting_time >= LIGHTING_INTERVAL:
		_lighting_time = fposmod(_lighting_time, LIGHTING_INTERVAL)
		_light_day(solar, harbor)

func set_hour(value: float) -> void:
	hour = fposmod(value, HOURS_PER_DAY)
	var harbor := _harbor_blend()
	_light_day(_update_local_lighting(harbor), harbor)

func set_mode(name: String, seconds: float = MANUAL_TRANSITION) -> void:
	_monterey_light = -1
	var selection := name.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	var target: int = FORECAST[_forecast_index][0]
	automatic = selection == "auto"
	match selection:
		"sun", "sunny", "ray": target = Weather.Mode.SUNNY
		"light_rain", "lightrain", "小雨": target = Weather.Mode.LIGHT_RAIN
		"rain", "heavy_rain", "heavyrain", "大雨": target = Weather.Mode.HEAVY_RAIN
		"snow": target = Weather.Mode.SNOW
	_weather.set_weather(target, seconds)

func cycle() -> void:
	if _monterey_light >= 0:
		return
	var next := 0 if automatic else MANUAL_MODES.find(_weather.mode) + 1
	if next == MANUAL_MODES.size():
		set_mode("auto")
	else:
		automatic = false
		_weather.set_weather(MANUAL_MODES[next], MANUAL_TRANSITION)

func label() -> String:
	return ("自动 · " if automatic else "固定 · ") + Weather.LABELS[_weather.mode]

func clock_text() -> String:
	return "%02d:%02d" % [floori(hour), floori(hour * 60.0) % 60]

func sun_direction() -> Vector3:
	return _sun.global_basis.z if is_instance_valid(_sun) else Vector3.ZERO

func cloud_cover() -> float:
	return maxf(_weather.rainfall, _weather.surface_state.y)

func set_cinema_bias(bias: Vector3) -> void:
	_cinema_bias = bias
	if is_instance_valid(_world):
		set_hour(hour)

func set_monterey_light(preset: int) -> void:
	_monterey_light = preset
	automatic = false
	_weather.set_monterey_weather(preset == 2)
	set_hour(MONTEREY_HOURS[preset])
	_world.refresh_reflections()

func _harbor_blend() -> float:
	if not is_instance_valid(_bike):
		return 0.0
	var at := _bike.global_position
	return smoothstep(4310.0, 4415.0, at.x) * (1.0 - smoothstep(5110.0, 5310.0, at.x)) \
		* (1.0 - smoothstep(355.0, 535.0, absf(at.z + 145.0)))

func _update_local_lighting(harbor: float) -> float:
	if is_instance_valid(_weather):
		_weather.morning_mist = smoothstep(4.8,6.1,hour)*(1.0-smoothstep(6.6,9.1,hour))
	var since_dawn := fposmod(hour - 6.0, HOURS_PER_DAY)
	var solar := sin(since_dawn * TAU / HOURS_PER_DAY)
	night_level = 1.0 - smoothstep(-.22, .115, solar)
	street_lamps = night_level > 0.0
	if is_instance_valid(_lamp):
		_lamp.light_energy = (HEADLAMP_ENERGY + harbor * .75) * night_level
		_lamp.visible = street_lamps
	if is_instance_valid(_lamp_beam):
		var fog := 0.0
		if _environment != null and _environment.fog_enabled:
			fog = smoothstep(.00062, .00255, _environment.fog_density)
		var precipitation := maxf(_weather.rainfall, _weather._storm.y * .84)
		var air := clampf(maxf(precipitation, fog) + _weather.morning_mist * .56, 0.0, 1.0)
		_lamp_beam.visible = night_level > .02
		_lamp_air.set_shader_parameter(&"night_level", night_level * lerpf(.15, .43, air))
		_lamp_air.set_shader_parameter(&"weather_surface_state", Vector2(air, 0.0))
	if is_instance_valid(_cockpit_fill):
		_cockpit_fill.light_energy = .38 * night_level
		_cockpit_fill.visible = street_lamps
	return solar

func _light_day(solar: float, harbor: float) -> void:
	var sunlight := smoothstep(-.04, .23, solar) * (1.0 - smoothstep(.06, .91, cloud_cover()))
	if sunlight != _last_sunlight:
		for material in _sunlit_materials:
			material.set_shader_parameter(&"coast_sunlight", sunlight)
		_last_sunlight = sunlight
	if is_instance_valid(_world) and _world.has_method("set_night_level"):
		_world.set_night_level(night_level)
	if is_instance_valid(_traffic) and _traffic.has_method("set_night_level"):
		_traffic.call("set_night_level", night_level)
	var day := smoothstep(-.25, .62, solar)
	var horizon := smoothstep(-.21, .07, solar)*(1.0-smoothstep(.18, .63, solar))
	var low_day := day * (1.0 - smoothstep(.48, .94, solar))
	var tint := Color(1.0 + _cinema_bias.z, 1.0, 1.0 - _cinema_bias.z)
	if is_instance_valid(_sun):
		var since_dawn := fposmod(hour - 6.0,HOURS_PER_DAY)
		var azimuth := -232.2 + minf(since_dawn, 12.0) * 9.7 + maxf(0.0, since_dawn - 12.0) * 20.3
		var pitch := -3.0 - maxf(0.0, solar) * 53.0 - maxf(0.0, -solar) * 21.0
		_sun.rotation_degrees = Vector3(pitch, azimuth, 0.0)
		var daylight_key := Color("#fff4e5").lerp(Color("#ffe3bb"), low_day)
		_sun.light_color = Color("#a3bfce").lerp(daylight_key, day).lerp(Color("#ffc387"), horizon * .91) * tint
		_sun.light_energy = lerpf(.18, lerpf(1.47, 1.57, harbor), day) + horizon * .25
		if _world.has_method("set_sea_sun_direction"):
			_world.set_sea_sun_direction(_sun.global_basis.z)
	if _environment != null:
		var daylight_fill := lerpf(.44, .41, harbor)
		_environment.ambient_light_energy = lerpf(.56 + harbor * .06, daylight_fill, day)
		_environment.adjustment_enabled = DisplayServer.get_name() != "headless"
		_environment.adjustment_contrast = lerpf(1.015, 1.045 + .015 * harbor, day)
		_environment.adjustment_saturation = lerpf(.97, 1.035, day) + horizon * .018
		_environment.adjustment_brightness = lerpf(1.018, 1.0, day) + _cinema_bias.x
		if _environment.glow_enabled:
			_environment.glow_hdr_threshold = lerpf(1.48, .92, night_level)
			_environment.glow_intensity = lerpf(.10, .16, night_level) + _cinema_bias.y
		var night_fog := Color("#203a48").lerp(Color("#294751"), harbor)
		_environment.fog_light_color = night_fog.lerp(Color("#adc4d1"), day).lerp(Color("#dfb495"), horizon * .83) * tint
		_environment.fog_density = lerpf(.00072, lerpf(.00040, .00048, harbor), day) + horizon * .00020
	if _sky != null:
		if _monterey_light >= 0:
			day = [1.0, 0.61, 0.0][_monterey_light]
			horizon = [0.0, 0.93, 0.0][_monterey_light]
			_sky.set_shader_parameter("monterey_clear_air", [0.85, 0.22, 0.0][_monterey_light])
		if day != _sky_phase.x:
			_sky.set_shader_parameter("daylight", day)
		if horizon != _sky_phase.y:
			_sky.set_shader_parameter("twilight", horizon)
		if _monterey_light >= 0:
			_apply_monterey_light()
		if (horizon > 0.0 or _monterey_light >= 0) and is_instance_valid(_sun):
			_sky.set_shader_parameter("sun_direction", _sun.global_basis.z)
		_sky_phase = Vector2(day, horizon)
	if is_instance_valid(_weather):
		_weather.refresh_daylight(day)

func _apply_monterey_light() -> void:
	var preset := _monterey_light
	var aiming: Vector2 = MONTEREY_SUN[preset]
	_sun.rotation_degrees = Vector3(aiming.x, aiming.y, 0.0)
	_sun.light_color = MONTEREY_KEY[preset]
	_sun.light_energy = [2.0, 2.15, 0.17][preset]
	_sun.shadow_enabled = preset != 2
	_environment.tonemap_exposure = [1.03, 1.08, 1.05][preset]
	_environment.ambient_light_energy = [0.52, 0.42, 0.39][preset]
	_environment.fog_light_color = MONTEREY_FOG[preset]
	_environment.fog_density = [0.00024, 0.00125, 0.00073][preset]
	_environment.fog_sky_affect = [0.06, 0.18, 0.25][preset]
	_environment.ssr_enabled = preset == 2
	_world.set_sea_sun_direction(_sun.global_basis.z)
