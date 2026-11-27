extends Node3D

const COOLDOWN := .35
const FLAME_SECONDS := .09
const SECOND_PULSE_DELAY := .105
const PARTICLE_LIMIT := 96
const AUDIO_RATE := 24000.0
const AUDIO_SECONDS := .105
const FLAME_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;

uniform float pulse = 0.0;

void fragment() {
	vec3 blue = vec3(0.12, 0.36, 1.0);
	vec3 orange = vec3(1.0, 0.32, 0.045);
	vec3 flame = mix(blue, orange, smoothstep(0.30, 0.84, 1.0 - UV.y));
	ALBEDO = flame * 0.42 * pulse;
	EMISSION = flame * 2.0 * pulse;
}
"""

class Particle:
	var position := Vector3.ZERO
	var velocity := Vector3.ZERO
	var age := 0.0
	var lifetime := 0.0
	var size := 0.0
	var strength := 0.0
	var spray := false

var backfire_timer: float:
	get: return _cooldown
var backfire_count: int:
	get: return _backfire_count
var smoke_intensity: float:
	get: return _smoke_intensity
var spray_intensity: float:
	get: return _spray_intensity
var active_flame_energy: float:
	get: return _flame_energy

var _bike: Node3D
var _exhaust_offset := Vector3.ZERO
var _rear_offset := Vector3.ZERO
var _mount: Node3D
var _flame: MeshInstance3D
var _flame_material: ShaderMaterial
var _light: OmniLight3D
var _cloud: MultiMeshInstance3D
var _particles: Array[Particle] = []
var _particle_count := 0
var _smoke_credit := 0.0
var _spray_credit := 0.0
var _previous_rear := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
var _sound_enabled := true
var _audio: AudioStreamPlayer3D
var _audio_left := 0.0
var _cooldown := 0.0
var _backfire_count := 0
var _smoke_intensity := 0.0
var _spray_intensity := 0.0
var _flame_energy := 0.0
var _flame_left := 0.0
var _pulse_intensity := 0.0
var _second_delay := -1.0
var _burst_intensity := 0.0
var _previous_throttle := 0.0
var _previous_gear := -1

func setup(bike_node: Node3D, exhaust_local_offset := Vector3(0.22, 0.44, 0.92),
		rear_tire_offset := Vector3(0.0, 0.16, 0.72)) -> void:
	_bike = bike_node
	_exhaust_offset = exhaust_local_offset
	_rear_offset = rear_tire_offset
	if _mount == null:
		_build_visuals()
	_previous_rear = _sync_emitters().origin
	_particle_count = 0
	_smoke_credit = 0.0
	_spray_credit = 0.0
	_smoke_intensity = 0.0
	_spray_intensity = 0.0
	_backfire_count = 0
	_cooldown = 0.0
	_flame_left = 0.0
	_second_delay = -1.0
	_previous_gear = -1
	_previous_throttle = 0.0
	_audio_left = 0.0
	if _audio != null:
		_audio.stop()
	_update_flame()
	_draw_particles()

func set_sound_enabled(enabled: bool) -> void:
	_sound_enabled = enabled
	if not enabled and _audio != null:
		_audio.stop()
		_audio_left = 0.0

func step(delta: float, state: Dictionary) -> void:
	if _mount == null or delta <= 0.0 or not is_finite(delta):
		return
	var rear := _sync_emitters()
	_cooldown = maxf(0.0, _cooldown - delta)
	_flame_left = maxf(0.0, _flame_left - delta)
	if _audio_left > 0.0:
		_audio_left = maxf(0.0, _audio_left - delta)
		if _audio_left == 0.0:
			_audio.stop()

	var speed := float(state.get("speed_kph", 0.0))
	var throttle := float(state.get("throttle", 0.0))
	var gear := int(state.get("gear", 0))
	var max_rpm := float(state.get("max_rpm", 0.0))
	var rpm_ratio := float(state.get("rpm", 0.0)) / max_rpm if max_rpm > 0.0 else 0.0
	var reverse := bool(state.get("in_reverse", false))
	if _second_delay >= 0.0:
		_second_delay -= delta
		if _second_delay <= 0.0:
			_fire_pulse(_burst_intensity * .72, -_second_delay)
			_second_delay = -1.0
	var lifted := rpm_ratio >= .58 and _previous_throttle > .45 and throttle < .12
	var downshifted := speed >= 70.0 and gear > 0 and gear < _previous_gear
	if not reverse and _cooldown <= .000001 and (lifted or downshifted):
		var load := maxf(rpm_ratio, clampf(speed / 125.0, 0.0, 1.0) if downshifted else 0.0)
		trigger_backfire(lerpf(.6, 1.0, smoothstep(.58, .95, load)))
	_previous_throttle = throttle
	_previous_gear = gear
	_update_flame()

	_advance_particles(delta)
	var slip := absf(float(state.get("slip_ratio", 0.0)))
	var wetness := clampf(float(state.get("wetness", 0.0)), 0.0, 1.0)
	var rolling := bool(state.get("on_ground", false)) and not reverse and is_instance_valid(_bike)
	var smoke := 0.0
	var spray := 0.0
	if rolling and wetness < .35 and speed > 18.0 and slip >= .22:
		smoke = lerpf(.32, 1.0, smoothstep(.22, .65, slip))
	if rolling and wetness >= .25 and speed > 35.0:
		spray = clampf((speed - 35.0) / 90.0, 0.0, 1.0) * lerpf(.65, 1.0, (wetness - .25) / .75)
	_smoke_intensity = move_toward(_smoke_intensity, smoke, delta * 3.5)
	_spray_intensity = move_toward(_spray_intensity, spray, delta * 3.5)
	_smoke_credit = _emit_particles(delta, _smoke_credit, _smoke_intensity, smoke > 0.0, rear, speed, false)
	_spray_credit = _emit_particles(delta, _spray_credit, _spray_intensity, spray > 0.0, rear, speed, true)
	_previous_rear = rear.origin
	_draw_particles()

## 强制触发一次回火序列，并重新开始自动触发冷却。
func trigger_backfire(intensity := 1.0) -> void:
	if not is_finite(intensity) or intensity <= 0.0:
		return
	if _mount == null:
		_build_visuals()
	_sync_emitters()
	_burst_intensity = minf(1.0, intensity)
	_cooldown = COOLDOWN
	_second_delay = SECOND_PULSE_DELAY if _burst_intensity >= .8 else -1.0
	_fire_pulse(_burst_intensity, 0.0)
	_update_flame()

func _build_visuals() -> void:
	_mount = Node3D.new()
	_mount.name = "ExhaustMount"
	_mount.top_level = true
	add_child(_mount)

	var shape := SphereMesh.new()
	shape.radial_segments = 8
	shape.rings = 4
	var shader := Shader.new()
	shader.code = FLAME_SHADER
	_flame_material = ShaderMaterial.new()
	_flame_material.shader = shader
	_flame = MeshInstance3D.new()
	_flame.mesh = shape
	_flame.material_override = _flame_material
	_flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flame.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_flame.rotation.x = PI * .5
	_flame.hide()
	_mount.add_child(_flame)

	_light = OmniLight3D.new()
	_light.light_color = Color(.47, .53, 1.0)
	_light.omni_range = 2.4
	_light.position.z = .12
	_light.hide()
	_mount.add_child(_light)

	var falloff := Gradient.new()
	falloff.offsets = PackedFloat32Array([0.0, .42, 1.0])
	falloff.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, .62), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.width = 32
	texture.height = 32
	texture.gradient = falloff
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(.5, .5)
	texture.fill_to = Vector2(1.0, .5)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_texture = texture
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.billboard_keep_scale = true

	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = material
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = quad
	mesh.instance_count = PARTICLE_LIMIT
	mesh.visible_instance_count = 0
	_cloud = MultiMeshInstance3D.new()
	_cloud.name = "RearTireParticles"
	_cloud.multimesh = mesh
	_cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cloud.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	_cloud.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_cloud.top_level = true
	_cloud.hide()
	add_child(_cloud)
	_cloud.transform = Transform3D.IDENTITY
	_particles.resize(PARTICLE_LIMIT)
	for index in PARTICLE_LIMIT:
		_particles[index] = Particle.new()

func _sync_emitters() -> Transform3D:
	var pose := transform
	if is_instance_valid(_bike):
		pose = _bike.global_transform if _bike.is_inside_tree() else _bike.transform
	elif is_inside_tree():
		pose = global_transform
	_mount.transform = Transform3D(pose.basis.orthonormalized(), pose * _exhaust_offset)
	return Transform3D(pose.basis.orthonormalized(), pose * _rear_offset)

func _fire_pulse(intensity: float, age: float) -> void:
	_backfire_count += 1
	_pulse_intensity = intensity
	_flame_left = maxf(0.0, FLAME_SECONDS - age)
	if age < .045 and _sound_enabled and is_inside_tree() and DisplayServer.get_name() != "headless":
		_play_pop(intensity)

func _update_flame() -> void:
	_flame_energy = _pulse_intensity * pow(_flame_left / FLAME_SECONDS, 1.5)
	_flame.visible = _flame_energy > 0.0
	_light.visible = _flame.visible
	if _flame.visible:
		var length := lerpf(.10, .57, _flame_energy)
		var width := lerpf(.037, .135, _flame_energy)
		_flame.position.z = length * .47
		_flame.scale = Vector3(width, length, width)
		_flame_material.set_shader_parameter("pulse", _flame_energy)
		_light.light_energy = _flame_energy * 1.45
	else:
		_light.light_energy = 0.0

func _play_pop(intensity: float) -> void:
	if _audio == null:
		var stream := AudioStreamGenerator.new()
		stream.mix_rate = AUDIO_RATE
		stream.buffer_length = .15
		_audio = AudioStreamPlayer3D.new()
		_audio.stream = stream
		_audio.unit_size = 4.0
		_audio.max_distance = 32.0
		_audio.volume_db = -15.0
		_mount.add_child(_audio)

	_audio.play()
	var playback := _audio.get_stream_playback() as AudioStreamGeneratorPlayback
	if playback == null:
		return
	var frames := mini(roundi(AUDIO_RATE * AUDIO_SECONDS), playback.get_frames_available())
	var samples := PackedVector2Array()
	samples.resize(frames)
	var band := 0.0
	for index in frames:
		var time := float(index) / AUDIO_RATE
		var noise := _rng.randf_range(-1.0, 1.0)
		band = lerpf(band, noise, .24)
		var thump := sin(TAU * time * (106.0 - 420.0 * time)) * exp(-time * 39.0)
		var crack := (.72 * noise + .28 * band) * exp(-time * 95.0)
		var envelope := smoothstep(0.0, .0008, time) * (1.0 - smoothstep(.065, AUDIO_SECONDS, time))
		var sample := (.43 * thump + .72 * crack) * envelope * intensity
		samples[index] = Vector2(sample, sample)
	playback.push_buffer(samples)
	_audio_left = AUDIO_SECONDS + .035

func _advance_particles(delta: float) -> void:
	var index := 0
	while index < _particle_count:
		var particle := _particles[index]
		particle.age += delta
		if particle.age >= particle.lifetime:
			_particle_count -= 1
			_particles[index] = _particles[_particle_count]
			_particles[_particle_count] = particle
			continue
		particle.position += particle.velocity * delta
		particle.velocity *= exp(-delta * (2.4 if particle.spray else 1.15))
		particle.velocity.y += delta * (-1.3 if particle.spray else .22)
		index += 1

func _emit_particles(delta: float, credit: float, intensity: float, emitting: bool,
		rear: Transform3D, speed: float, spray: bool) -> float:
	if not emitting:
		return 0.0
	credit += delta * intensity * (83.0 if spray else 68.0)
	var demand := floori(credit)
	var count := mini(demand, PARTICLE_LIMIT - _particle_count)
	var back := rear.basis.z.slide(Vector3.UP).normalized()
	var across := Vector3.UP.cross(back)
	var start := _previous_rear if _previous_rear.distance_squared_to(rear.origin) < 64.0 else rear.origin
	for index in count:
		var particle := _particles[_particle_count]
		_particle_count += 1
		particle.spray = spray
		particle.age = 0.0
		particle.lifetime = _rng.randf_range(.24, .55) if spray else _rng.randf_range(.65, 1.2)
		particle.size = _rng.randf_range(.15, .28) if spray else _rng.randf_range(.21, .34)
		particle.strength = intensity
		particle.position = start.lerp(rear.origin, (index + 1.0) / count) \
			+ across * _rng.randf_range(-.13, .13)
		var trail_speed := _rng.randf_range(2.2, 4.6) + speed * .032 if spray else _rng.randf_range(.7, 2.6)
		particle.velocity = back * trail_speed + across * _rng.randf_range(-1.2, 1.2) \
			+ Vector3.UP * _rng.randf_range(.38, 1.1)
	return credit - demand

func _draw_particles() -> void:
	var mesh := _cloud.multimesh
	mesh.visible_instance_count = _particle_count
	_cloud.visible = _particle_count > 0
	for index in _particle_count:
		var particle := _particles[index]
		var progress := particle.age / particle.lifetime
		var size := particle.size * (1.0 + progress * (2.0 if particle.spray else 3.4))
		var scale := Vector3(size * (1.65 if particle.spray else 1.0), size, size)
		var tint := Color(.76, .87, .95, .4) if particle.spray else Color(.86, .85, .82, .34)
		tint.a *= (1.0 - progress) * lerpf(.48, 1.0, particle.strength)
		mesh.set_instance_transform(index, Transform3D(Basis.from_scale(scale), particle.position))
		mesh.set_instance_color(index, tint)
