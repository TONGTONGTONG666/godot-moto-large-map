extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Grade = preload("res://scripts/ride_cinema_grade.gd")
const Preferences = preload("res://scripts/ride_preferences.gd")
const Optics = preload("res://scripts/cinema_optics.gdshader")
var checks := 0
var failures := PackedStringArray()

func _initialize() -> void:
	call_deferred("_run")

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		push_error(label)

func _run() -> void:
	root.size = Vector2i(1280, 800)
	var path := "res://.runtime/cinema-probe-%d.json" % OS.get_process_id()
	check(Preferences.update({"steer_deadzone": .21}, path) == OK, "写入独立校准样本")
	var demo := Demo.instantiate()
	demo.preferences_path = path
	root.add_child(demo)
	await process_frame
	await process_frame
	check(demo.cinema_grade.index == 0, "旧偏好默认 IMAX")
	var key := InputEventKey.new()
	key.keycode = KEY_F7
	key.pressed = true
	for direction: int in [1,-1]:
		key.shift_pressed = direction < 0
		for count in 7:
			demo._input(key)
			var expected := posmod((count + 1) * direction, 7)
			check(demo.cinema_grade.index == expected and demo.notice_text.ends_with(Grade.NAMES[expected]),
				"F7 循环与提示 %d / %d" % [direction, expected])
	var buttons: HBoxContainer = demo.hud.buttons
	var bounds := buttons.get_global_rect()
	check(bounds.position.x > 394 and bounds.end.x <= demo.hud.size.x - 20, "1280×800 快捷栏左右边界")
	var previous_right := bounds.position.x
	var has_style := false
	for button: Button in buttons.get_children():
		var rect := button.get_global_rect()
		check(rect.position.x >= previous_right and rect.size.x >= button.get_minimum_size().x, "按钮完整 · " + button.text)
		previous_right = rect.end.x
		has_style = has_style or button.text == "F7 风格"
	check(has_style, "快捷栏显示 F7 风格")
	check(demo.set_cinema_style("tokyo") and not demo.set_cinema_style(7), "按 ID 选择与非法索引保护")
	var saved := Preferences.read(path)
	check(saved.get("cinema_style") == "tokyo" and is_equal_approx(saved.get("steer_deadzone", 0.), .21), "保留校准和风格")
	check(Preferences.update({"steer_deadzone": .17}, path) == OK, "模拟手柄重新校准")
	demo.cinema_grade.select(0)
	demo._load_calibration()
	check(demo.cinema_grade.index == 5 and is_equal_approx(demo.model.steer_deadzone, .17), "从磁盘恢复风格和校准")
	var clock = demo.weather_clock
	clock.set_hour(12)
	clock.set_mode("sunny", 0)
	check(is_zero_approx(Grade.lut_mix(clock.night_level, clock.cloud_cover())), "晴昼日间 LUT")
	demo.cycle_weather()
	check(not clock.automatic and demo.weather.mode == demo.weather.Mode.LIGHT_RAIN, "F2 天气循环仍独立")
	clock.set_mode("rain", 0)
	check(is_equal_approx(Grade.lut_mix(clock.night_level, clock.cloud_cover()), .16), "雨昼轻混夜色")
	clock.set_hour(18.2)
	var dusk := Grade.lut_mix(clock.night_level, clock.cloud_cover())
	check(dusk > .16 and dusk < 1.0, "黄昏连续混色")
	clock.set_hour(0)
	check(is_equal_approx(Grade.lut_mix(clock.night_level, clock.cloud_cover()), 1.0), "雨夜夜间 LUT")
	demo.set_cinema_style(6)
	var environment: Environment = clock._environment
	var pure_glow := environment.glow_intensity
	var pure_fog := environment.fog_light_color
	demo.set_cinema_style(2)
	check(clock.hour == 0 and demo.weather.mode == demo.weather.Mode.HEAVY_RAIN and not clock.automatic, "切档保持雨夜")
	demo.set_cinema_style("agx")
	check(is_equal_approx(pure_glow, environment.glow_intensity) and pure_fog.is_equal_approx(environment.fog_light_color), "AgX 还原天气基线")
	clock.set_mode("snow", 0)
	clock.set_hour(23.999)
	clock.running = true
	clock.step(1.0)
	check(clock.hour < .01 and is_equal_approx(clock.cloud_cover(), 1.), "雪夜跨过午夜")
	var front: Vector3 = -demo.camera.get_camera_transform().basis.z
	var shaft := Grade.project_sun(demo.camera, front, 1)
	check(Vector2(shaft.x, shaft.y).distance_to(Vector2(.5,.5)) < .005 and shaft.z > .99, "光源在镜头正前方")
	check(Grade.project_sun(demo.camera, -front, 1).z == 0 and Grade.project_sun(demo.camera, front, 0).z == 0,
		"背光源与夜间关闭光束")
	check(demo.cinema_grade._layer == null and demo.cinema_grade._luts.is_empty(), "无头跳过画布与 LUT")
	var uniforms := PackedStringArray()
	for uniform in Optics.get_shader_uniform_list():
		uniforms.append(uniform.name)
	check(uniforms.has("day_lut") and uniforms.has("anamorphic_strength"), "读取着色器参数")
	demo.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("CINEMA_GRADE ", JSON.stringify({"checks":checks,"failures":failures,"toolbar":str(bounds)}))
	quit(0 if failures.is_empty() else 1)
