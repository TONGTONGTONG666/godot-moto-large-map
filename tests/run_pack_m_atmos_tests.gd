extends SceneTree

const Weather = preload("res://scripts/ride_weather.gd")
const Visor = preload("res://scripts/ride_visor_fx.gd")
const Tunnel = preload("res://scripts/ride_tunnel_fx.gd")
const Photo = preload("res://scripts/ride_photo_mode.gd")
const Radio = preload("res://scripts/ride_radio.gd")
const Grade = preload("res://scripts/ride_cinema_grade.gd")
const DT := 1.0 / 60.0

var _checks := 0
var _failures: Array[String] = []
var _fixture: Node3D

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_fixture = Node3D.new()
	root.add_child(_fixture)
	_check_weather()
	_check_visor()
	await _check_tunnel()
	await _check_photo()
	_check_radio()
	if OS.get_cmdline_user_args().has("--render"):
		await _check_render()
	_fixture.queue_free()
	await process_frame
	print("PACK_M_ATMOS ", JSON.stringify({"checks": _checks, "failures": _failures}))
	quit(0 if _failures.is_empty() else 1)

func _check_weather() -> void:
	var weather := Weather.new()
	var environment := Environment.new()
	var sun := DirectionalLight3D.new()
	_fixture.add_child(sun)
	_fixture.add_child(weather)
	weather.set_process(false)
	weather.set_physics_process(false)
	weather.setup(_fixture, null, environment, sun)
	weather.set_sound_enabled(false)
	weather.trigger_lightning_now()
	weather._process(100.0)
	_check(weather.lightning_count == 0 and weather.lightning_flash == 0.0,
		"晴天手动与自动闪电均关闭")
	weather.set_weather(Weather.Mode.LIGHT_RAIN, 0.0)
	weather.trigger_lightning_now()
	weather._process(100.0)
	_check(weather.lightning_count == 0 and weather.lightning_flash == 0.0, "小雨不闪电")
	weather.set_weather(Weather.Mode.HEAVY_RAIN, 1.0)
	weather._advance_weather(0.5)
	weather.trigger_lightning_now()
	_check(weather.rainfall < 0.72 and weather.lightning_count == 0, "降雨强度未达到雷暴阈值")
	weather._advance_weather(0.5)
	weather._process(DT)
	sun.light_energy = 0.18
	weather.refresh_daylight(0.0)
	var rain_energy := sun.light_energy
	var sky_energy := environment.background_energy_multiplier
	var ambient_energy := environment.ambient_light_energy
	var rain_fog := environment.fog_light_color
	weather.trigger_lightning_now(0.8)
	_check(weather.lightning_count == 1 and is_equal_approx(weather.lightning_flash, 0.8),
		"雨夜手动闪电立即触发并计数")
	_check(sun.light_energy > rain_energy and environment.background_energy_multiplier > sky_energy
		and environment.ambient_light_energy > ambient_energy and environment.fog_light_color.b > rain_fog.b,
		"主闪同时抬亮方向光、天光和冷蓝雾光")
	var strike_energy := sun.light_energy
	weather.refresh_daylight(0.0)
	weather.refresh_daylight(0.0)
	_check(is_equal_approx(sun.light_energy, strike_energy), "重复刷新昼夜灯光不会叠加闪光")
	var main_flash := weather.lightning_flash
	weather._process(0.046)
	_check(weather.lightning_flash > 0.0 and weather.lightning_flash < main_flash, "主闪衰减")
	weather._process(0.052)
	_check(weather.lightning_flash == 0.0, "双闪之间有暗间隔")
	weather._process(0.077)
	_check(weather.lightning_flash > 0.0 and weather.lightning_flash < main_flash * 0.35
		and weather.lightning_count == 1, "余闪更弱且只算一次落雷")
	weather._process(0.14)
	_check(weather.lightning_flash == 0.0 and is_equal_approx(sun.light_energy, rain_energy)
		and is_equal_approx(environment.background_energy_multiplier, sky_energy)
		and is_equal_approx(environment.ambient_light_energy, ambient_energy)
		and environment.fog_light_color.is_equal_approx(rain_fog), "闪光结束后精确恢复雨夜灯光")
	weather.set_sound_enabled(true)
	var since_strike := 0.315
	while weather.lightning_count == 1 and since_strike < 16.1:
		weather._process(DT)
		since_strike += DT
	_check(weather.lightning_count == 2 and since_strike >= 7.0 - DT and since_strike <= 16.0 + DT,
		"暴雨自动落雷间隔为 7–16 秒")
	if DisplayServer.get_name() == "headless":
		_check(weather._thunder_player == null and weather._thunder_wait < 0.0, "无头模式不创建滚雷播放器")
	else:
		var delay := weather._thunder_wait
		_check(delay >= 0.3 and delay <= 1.8 and weather._thunder_player == null, "滚雷依据距离延迟")
		weather._process(delay - 0.01)
		_check(weather._thunder_player == null, "到达声学延迟前保持安静")
		weather._process(0.02)
		_check(weather._thunder_player.playing and weather._thunder_frame > 0,
			"滚雷播放器开始消耗合成缓冲")
		weather.set_sound_enabled(false)
		_check(not weather._thunder_player.playing and weather._thunder_playback == null, "静音立即停止滚雷")
	weather.trigger_lightning_now()
	weather.set_weather(Weather.Mode.SUNNY, 1.0)
	_check(weather.lightning_flash == 0.0, "切换晴天立即取消手动闪光")
	weather.free()
	sun.free()

func _check_visor() -> void:
	var visor := Visor.new()
	_fixture.add_child(visor)
	var shader: Shader = load("res://assets/weather/visor_raindrops.gdshader")
	_check(shader != null and shader.code.count("texture(scene,") == 1, "雨滴着色器加载成功且仅采样一次屏幕")
	_check(visor.layer == 18 and not visor.visible, "护目镜层默认隐藏")
	visor.step(0.5, true, 1.0, 0.0, false)
	_check(visor.visible and visor.active_rain == 1.0, "第一人称暴雨显示雨滴")
	var last := -1.0
	var increasing := true
	for speed in [0.0, 45.0, 90.0, 135.0, 180.0]:
		visor.step(DT, true, 1.0, speed, false)
		increasing = increasing and visor.streak_level > last
		last = visor.streak_level
	_check(increasing and last == 1.0, "车速升高时拉丝强度单调递增")
	visor.step(0.2, true, 1.0, 70.0, true)
	_check(visor.visible and visor.active_rain > 0.0 and visor.active_rain < 1.0, "入洞后水珠渐干")
	visor.step(2.0, true, 1.0, 70.0, true)
	_check(not visor.visible and visor.active_rain == 0.0, "遮蔽下完全干燥后关闭渲染")
	visor.step(1.0, true, 1.0, 70.0, false)
	visor.step(DT, false, 1.0, 70.0, false)
	_check(not visor.visible and visor.active_rain == 0.0 and visor.streak_level == 0.0, "第三人称立即关层")
	visor.step(1.0, true, 1.0, 70.0, false)
	visor.step(DT, true, 0.079, 70.0, false)
	_check(not visor.visible and visor.active_rain == 0.0, "低于降雨阈值立即关层")
	visor.set_enabled(false)
	visor.step(1.0, true, 1.0, 70.0, false)
	_check(not visor.visible, "主控禁用期间持续隐藏")
	visor.free()

func _check_tunnel() -> void:
	var tunnel := Tunnel.new()
	_fixture.add_child(tunnel)
	var bridge := StaticBody3D.new()
	var deck := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(8.0, 1.0, 8.0)
	deck.shape = box
	bridge.add_child(deck)
	bridge.position = Vector3.UP * 6.0
	_fixture.add_child(bridge)
	await physics_frame
	await physics_frame
	var world := _fixture.get_world_3d()
	var open := Vector3(22.0, 0.0, 0.0)
	var velocity := Vector3(20.0, 0.0, 0.0)
	var entry := tunnel.step(DT, world, Vector3.ZERO, velocity)
	_check(entry.under_cover and entry.cover_factor > 0.0 and entry.cover_factor < 1.0
		and is_equal_approx(entry.exposure_kick, -0.18), "射线命中桥面并平滑入洞")
	var throttled := tunnel.step(DT, world, open, velocity)
	var still_throttled := tunnel.step(DT * 2.0, world, open, velocity)
	_check(throttled.under_cover and still_throttled.under_cover, "遮蔽射线按 15 Hz 节流")
	var inside := tunnel.step(1.0, world, Vector3.ZERO, velocity)
	_check(inside.cover_factor == 1.0 and is_equal_approx(inside.reverb_wet, 0.48)
		and absf(inside.exposure_kick) < 0.01, "桥下混响稳定且曝光适应回落")
	var outside := tunnel.step(0.1, world, open, velocity)
	_check(not outside.under_cover and outside.cover_factor > 0.0 and outside.cover_factor < 1.0
		and outside.reverb_wet > 0.0 and is_equal_approx(outside.exposure_kick, 0.24), "出洞混响平滑回落并短暂提亮")
	var settled := tunnel.step(2.0, world, open, velocity)
	_check(settled.cover_factor == 0.0 and settled.reverb_wet == 0.0
		and settled.exposure_kick < 0.001, "开阔地恢复干声和基础曝光")
	_check(not tunnel.bind_reverb(&"MissingPackMBus"), "缺少混响总线时安全降级")
	if DisplayServer.get_name() != "headless":
		_check_reverb_bus(tunnel, world)
	bridge.free()
	tunnel.free()

func _check_reverb_bus(tunnel: Tunnel, world: World3D) -> void:
	AudioServer.add_bus()
	var bus := AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, &"PackMTestSFX")
	var reverb := AudioEffectReverb.new()
	reverb.wet = 0.27
	AudioServer.add_bus_effect(bus, reverb)
	_check(tunnel.bind_reverb(&"PackMTestSFX"), "绑定现有混响效果")
	tunnel.step(1.0, world, Vector3.ZERO, Vector3.ZERO)
	_check(is_equal_approx(reverb.wet, 0.48), "遮蔽量调制音频总线湿声")
	tunnel.bind_reverb(&"MissingPackMBus")
	_check(is_equal_approx(reverb.wet, 0.27), "解绑恢复总线原混响")
	AudioServer.remove_bus(bus)

func _check_photo() -> void:
	var camera := Camera3D.new()
	_fixture.add_child(camera)
	camera.global_transform = Transform3D(Basis.from_euler(Vector3(-0.12, 0.31, 0.04)), Vector3(2.0, 5.0, 9.0))
	camera.fov = 72.0
	var original := camera.global_transform
	var interpolation := camera.physics_interpolation_mode
	var grade := Grade.new()
	grade.select(Grade.AURORA)
	var photo := Photo.new()
	_fixture.add_child(photo)
	photo.setup(camera, grade, root)
	_check(photo.toggle(Vector3.ZERO, original) and photo.is_active() and paused and photo.visible
		and photo.layer == 40, "照片模式进入后暂停场景并显示取景")
	_check(_key(photo, KEY_W), "消费运镜按键")
	await process_frame
	await process_frame
	photo.step(0.25)
	_key(photo, KEY_W, false)
	_check(camera.global_position.distance_to(original.origin) > 0.5, "暂停时仍可向前自由运镜")
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(55.0, -23.0)
	var before_drag := camera.global_basis
	photo.handle_input(right)
	photo.handle_input(drag)
	right.pressed = false
	photo.handle_input(right)
	_check(not camera.global_basis.is_equal_approx(before_drag), "按住右键拖拽旋转镜头")
	var height := camera.global_position.y
	_key(photo, KEY_E)
	photo.step(0.1)
	_key(photo, KEY_E, false)
	_check(camera.global_position.y > height, "自由镜头沿世界竖直方向升高")
	for index in 32:
		_key(photo, KEY_EQUAL)
	_check(camera.fov == 22.0, "照片焦距下限")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	photo.handle_input(wheel)
	_check(camera.fov > 22.0, "滚轮改变焦距")
	for index in 32:
		_key(photo, KEY_MINUS)
		_key(photo, KEY_X)
	_check(camera.fov == 95.0, "照片焦距上限")
	_check(is_equal_approx(rad_to_deg(camera.global_basis.get_euler(EULER_ORDER_YXZ).z), 25.0), "照片滚转上限")
	for index in 32:
		_key(photo, KEY_Z)
	_check(is_equal_approx(rad_to_deg(camera.global_basis.get_euler(EULER_ORDER_YXZ).z), -25.0), "照片滚转下限")
	_key(photo, KEY_H)
	_check(photo.is_active() and not photo._guides.visible, "隐藏取景界面后保持运镜")
	_key(photo, KEY_H)
	_check(photo._guides.visible and "焦距" in photo._details.text, "重新显示取景框与相机参数")
	_key(photo, KEY_F)
	_check(grade.index == Grade.AURORA + 1, "切换胶片风格")
	_check(_key(photo, KEY_ESCAPE) and not photo.is_active() and not paused
		and camera.global_transform.is_equal_approx(original) and camera.fov == 72.0
		and camera.physics_interpolation_mode == interpolation and grade.index == Grade.AURORA,
		"退出后完整恢复相机、胶片风格和暂停状态")
	paused = true
	photo.toggle(Vector3.ZERO, original.translated(Vector3.UP))
	_key(photo, KEY_P)
	_check(paused and camera.global_transform.is_equal_approx(original), "原本暂停时退出仍保持暂停")
	paused = false
	photo.free()
	camera.free()

func _check_radio() -> void:
	var radio := Radio.new()
	_fixture.add_child(radio)
	_check(radio.get_channel_info().index == 0, "电台默认关闭")
	var order: Array[int] = []
	var names: Array[String] = []
	for index in 4:
		var channel := radio.cycle_channel()
		order.append(channel.index)
		names.append(channel.name)
	_check(order == [1, 2, 3, 0] and names == Radio.CHANNEL_NAMES.slice(1) + [Radio.CHANNEL_NAMES[0]], "电台四态循环顺序")
	radio.set_channel(2)
	radio.set_muted(true)
	_check(radio.get_channel_info().muted and radio.get_channel_info().index == 2 and radio._playback == null,
		"静音保留已选频道并停止播放")
	radio.set_muted(false)
	radio.set_volume_db(-29.0)
	_check(not radio.get_channel_info().muted and radio.get_channel_info().volume_db == -29.0, "电台恢复播放和设置音量")
	var idle := radio.get_channel_info()
	radio.step(0.75, 80.0)
	var cruising := radio.get_channel_info()
	radio.step(1.0, 170.0)
	var fast := radio.get_channel_info()
	_check(idle.bpm < cruising.bpm and cruising.bpm < fast.bpm
		and idle.activity < cruising.activity and cruising.activity < fast.activity,
		"速度渐增时律动和活力平滑提升")
	for channel in [1, 2, 3]:
		radio.set_channel(channel)
		var beats := float(radio.get_channel_info().bpm) / (60.0 * Radio.MIX_RATE)
		var peak := 0.0
		var finite := true
		for bar in 4:
			radio._beat_clock = bar * 4.0 + 3.82
			for index in 4096:
				var sample := radio._synthesize_frame(beats)
				finite = finite and sample.is_finite()
				peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
		_check(finite and peak > 0.04 and peak < 0.8, "频道 %d 合成有声、有限且无削波" % channel)
	radio.set_channel(0)
	_check(radio._synthesize_frame(0.0) == Vector2.ZERO and radio._playback == null, "关闭频道没有音频样本")
	radio.free()

func _check_render() -> void:
	if DisplayServer.get_name() == "headless":
		_check(false, "图形验收需要真实渲染器")
		return
	var backdrop := ColorRect.new()
	backdrop.color = Color("#263a4f")
	root.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var visor := Visor.new()
	_fixture.add_child(visor)
	await RenderingServer.frame_post_draw
	var dry := root.get_texture().get_image()
	visor.step(0.8, true, 1.0, 150.0, false)
	await RenderingServer.frame_post_draw
	var wet := root.get_texture().get_image()
	var dimensions := dry.get_size()
	var changed_pixels := 0
	for x in range(4, dimensions.x - 4, 4):
		for y in range(4, dimensions.y - 4, 4):
			if dry.get_pixel(x, y) != wet.get_pixel(x, y):
				changed_pixels += 1
	_check(changed_pixels > 40 and dry.get_pixelv(dimensions / 2) == wet.get_pixelv(dimensions / 2),
		"实机雨滴改变画面边缘并保留中心读路视野")
	visor.free()
	if OS.get_cmdline_user_args().has("--profile-visor"):
		await _profile_visor()
	var camera := Camera3D.new()
	_fixture.add_child(camera)
	var grade := Grade.new()
	grade.select(Grade.CLEAN)
	var photo := Photo.new()
	_fixture.add_child(photo)
	var destination := "res://.runtime/tmp/pack-m-photo-%d.png" % OS.get_process_id()
	photo.setup(camera, grade, root, destination.get_base_dir())
	photo.toggle(Vector3.ZERO, camera.global_transform)
	await RenderingServer.frame_post_draw
	var guides := root.get_texture().get_image()
	_check(guides.get_data() != dry.get_data(), "实机可见三分线取景框与参数条")
	var detail_rect := photo._details.get_global_rect()
	var view := root.get_visible_rect()
	_check(view.encloses(detail_rect) and detail_rect.get_center().y > view.get_center().y,
		"焦距与滤镜参数条完整位于画面下部")
	await process_frame
	var saved := photo.capture_photo(destination)
	var image := Image.load_from_file(saved) if not saved.is_empty() else null
	_check(image != null and image.get_size() == dimensions and image.get_data() == dry.get_data()
		and photo._guides.visible, "保存原生分辨率 PNG，截图干净并还原取景界面")
	if not saved.is_empty():
		DirAccess.remove_absolute(saved)
	photo.toggle(Vector3.ZERO, camera.global_transform)
	photo.free()
	camera.free()
	backdrop.free()

func _profile_visor() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1920, 1080)
	viewport.disable_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var backdrop := ColorRect.new()
	backdrop.color = Color("#263a4f")
	viewport.add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var visor := Visor.new()
	viewport.add_child(visor)
	var viewport_rid := viewport.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport_rid, true)
	var timings: Array[float] = []
	for enabled in [false, true, false, true, false]:
		visor.set_enabled(enabled)
		visor.step(1.0, true, 1.0, 150.0, false)
		var samples: Array[float] = []
		for index in 44:
			await RenderingServer.frame_post_draw
			if index >= 12:
				samples.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid))
		samples.sort()
		timings.append(samples[samples.size() / 2])
	var overhead := (timings[1] + timings[3]) * 0.5 - (timings[0] + timings[2] + timings[4]) / 3.0
	print("PACK_M_VISOR_GPU ", JSON.stringify({
		"gpu": RenderingServer.get_video_adapter_name(),
		"resolution": str(viewport.size),
		"viewport_median_ms": timings,
		"overhead_ms": overhead,
	}))
	if "RTX 4060" in RenderingServer.get_video_adapter_name():
		_check(overhead < 0.25, "RTX 4060 上 1080p 护目镜开销低于 0.25 毫秒")
	viewport.queue_free()

func _key(photo: Photo, key: Key, pressed := true) -> bool:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	return photo.handle_input(event)

func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		push_error(message)
