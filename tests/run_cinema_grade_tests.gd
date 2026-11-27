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
		for count in 8:
			demo._input(key)
			var expected := posmod((count + 1) * direction, 8)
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
	check(Grade.IDS.size() == 8 and Grade.IDS[5] == "aurora" and Grade.IDS[6] == "tokyo", "极光紧邻东京湾")
	check(demo.set_cinema_style("tokyo") and not demo.set_cinema_style(8), "按 ID 选择与非法索引保护")
	var saved := Preferences.read(path)
	check(saved.get("cinema_style") == "tokyo" and is_equal_approx(saved.get("steer_deadzone", 0.), .21), "保留校准和风格")
	check(Preferences.update({"steer_deadzone": .17}, path) == OK, "模拟手柄重新校准")
	demo.cinema_grade.select(0)
	demo._load_calibration()
	check(demo.cinema_grade.index == 6 and is_equal_approx(demo.model.steer_deadzone, .17), "从磁盘恢复风格和校准")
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
	demo.set_cinema_style(Grade.CLEAN)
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
	for required in ["visor_rain", "visor_travel", "visor_wind", "visor_crossflow", "speed_blur", "flare_strength"]:
		check(uniforms.has(required), "镜头参数 %s" % required)
	_check_optics(demo.camera, front)
	_check_sky()
	_check_finishes(demo.rider)
	demo.queue_free()
	await process_frame
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("CINEMA_GRADE ", JSON.stringify({"checks":checks,"failures":failures,"toolbar":str(bounds)}))
	quit(0 if failures.is_empty() else 1)

func _check_optics(camera: Camera3D, front: Vector3) -> void:
	var grade := Grade.new()
	grade._layer = CanvasLayer.new()
	var material := ShaderMaterial.new()
	material.shader = Optics
	grade._finish = material
	grade._luts.resize(2 * Grade.CLEAN)
	for style: int in [0, 2]:
		grade.select(style)
		grade.step(camera, 0, 0, front, false, 0, 55, 0, 1)
		check(material.get_shader_parameter("flare_strength") > .001, "晴昼迎光激活鬼影")
		grade.step(camera, 0, 0, -front, false, 0, 55, 0, 1)
		check(material.get_shader_parameter("flare_strength") == 0.0, "背光关闭鬼影")
		grade.step(camera, 0, 0, (front + camera.global_basis.x * 4.0).normalized(), false, 0, 55, 0, 1)
		check(material.get_shader_parameter("flare_strength") == 0.0, "太阳在画外关闭鬼影")
		grade.step(camera, 1, 0, front, false, 0, 210, 0, 1)
		check(grade._last_flare == 0.0 and grade._blur > .5, "晴夜关闭鬼影，高速开启模糊")
		grade.step(camera, 0, .4, front, false, .4, 75, .4, .02)
		var initial := grade._rain
		check(initial > .001 and grade._blur > .001 and grade._last_flare == 0.0, "小雨关闭鬼影，75 公里开启边缘模糊")
		grade.step(camera, 0, .4, front, false, .4, 55, .4, .1)
		check(grade._rain > initial and material.get_shader_parameter("speed_blur") == 0.0, "雨滴渐入，测速段关闭模糊")
		check(grade._travel.x > 0.0 and grade._travel.y > 0.0 and grade._travel.z > 0.0, "雨滴随倾角、重力及风压移动")
		grade.step(camera, 0, .4, front, true, .4, 65, 0, .02)
		check(material.get_shader_parameter("visor_rain") == 0.0 and grade._blur == 0.0, "第三人称雨滴与低速模糊归零")
		var parked := grade._travel
		grade.step(camera, 0, .4, front, true, 1, 210, .5, 1)
		grade.step(camera, 0, 0, front, false, 0, 210, .5, 1)
		check(grade._travel == parked and grade._rain == 0.0, "第三人称暴雨和第一人称干路均停止雨滴时钟")
		grade.step(camera, 0, .08, front, false, .08, 55, 0, 1)
		check(grade._rain == 0.0, "降雨阈值关闭面镜")
		grade.step(camera, 0, .4, front, false, .4, 210, 0, 1)
		grade.set_overlay(true)
		check(not grade._layer.visible and grade._rain == 0.0 and grade._blur == 0.0, "车库和地图隐藏整层并清零")
		grade.set_overlay(false)
		grade.step(camera, 0, 0, front, false, 0, 210, 0, 1)
		check(grade._rain == 0.0 and grade._last_flare > .001, "返回晴昼恢复鬼影")
		grade.select(Grade.CLEAN)
		check(not grade._layer.visible and grade._last_flare == 0.0 and grade._blur == 0.0, "纯净 AgX 关闭整层镜头")
	grade._layer.free()

func _check_sky() -> void:
	var grade := Grade.new()
	for parameter: String in ["aurora_boost", "aurora_strength"]:
		var shader := Shader.new()
		shader.code = "shader_type sky;\nuniform float %s : hint_range(0, 2) = 0.3;\nvoid sky(){ COLOR = vec3(%s); }" % [parameter, parameter]
		var sky := ShaderMaterial.new()
		sky.shader = shader
		var baseline := .3
		if parameter == "aurora_boost":
			baseline = .37
			sky.set_shader_parameter(parameter, baseline)
		var original: Variant = sky.get_shader_parameter(parameter)
		grade.bind_sky(sky)
		grade.select(Grade.AURORA)
		grade.step_sky(.1)
		var partial: Variant = sky.get_shader_parameter(parameter)
		check(partial is float and partial > 0.0 and partial < 2.0, "天空极光渐入")
		grade.step_sky(1)
		check(is_equal_approx(sky.get_shader_parameter(parameter), 2.0), "天空极光达到范围上限")
		grade.select(Grade.CLEAN)
		grade.step_sky(.1)
		check(sky.get_shader_parameter(parameter) < 2.0 and sky.get_shader_parameter(parameter) > baseline, "纯净 AgX 平滑恢复天空")
		grade.step_sky(1)
		check(sky.get_shader_parameter(parameter) == original, "还原材质初值或继承的着色器默认值")
	grade.bind_sky(null)
	var coast := ShaderMaterial.new()
	coast.shader = preload("res://assets/coast/daylight_sky.gdshader")
	coast.set_shader_parameter("aurora_strength", .47)
	grade.bind_sky(coast)
	grade.select(Grade.AURORA)
	grade.step_sky(1)
	check(grade._sky_parameter == &"aurora_boost" and is_equal_approx(coast.get_shader_parameter("aurora_boost"), 1.5)
		and is_equal_approx(coast.get_shader_parameter("aurora_strength"), .47), "海岸极光增强独立于天气强度")

func _check_finishes(rider: Node3D) -> void:
	var garment := preload("res://assets/models/rider_jacket_fabric.gdshader")
	check(not garment.get_shader_uniform_list().is_empty()
		and not preload("res://assets/models/street_650_cockpit_finish.gdshader").get_shader_uniform_list().is_empty(),
		"面料与座舱着色器可解析")
	for part: MeshInstance3D in [rider._sleeves[0].get_node("Sleeve"), rider._sleeves[1].get_node("Sleeve"),
			rider.find_child("Jacket", true, false)]:
		var shell := part.get_active_material(0) as ShaderMaterial
		check(shell != null and shell.shader == garment and shell.get_shader_parameter("sleeve") == (part.name == &"Sleeve"),
			"实车夹克面料绑定 " + str(part.get_path()))
	var finishes := preload("res://scripts/bike_materials.gd")
	var factory := StandardMaterial3D.new()
	finishes.paint(factory, "street", false)
	var custom := factory.duplicate() as StandardMaterial3D
	custom.albedo_color = Color.DARK_RED
	check(factory.clearcoat_enabled and factory.normal_texture != null and factory.metallic_texture != null
		and factory.metallic_texture == custom.metallic_texture and factory.albedo_color != custom.albedo_color,
		"换色保留清漆和共享微粒纹理")
