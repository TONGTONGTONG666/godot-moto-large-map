extends SceneTree

const Economy = preload("res://scripts/ride_economy.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const Visual = preload("res://scripts/detailed_bike.gd")
const Garage = preload("res://scripts/ride_garage.gd")
const EngineSound = preload("res://scripts/ride_engine_audio.gd")
const Feedback = preload("res://scripts/feedback_model.gd")
const Model = preload("res://scripts/control_model.gd")
const FULL_THROTTLE := {"clutch": 0.0, "throttle": 1.0, "front": 0.0, "rear": 0.0}

var _checks := 0
var _failures := PackedStringArray()
var _metrics := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_check_career()
	_check_drivetrain()
	_check_visuals()
	_check_audio()
	_check_vibration()
	await _check_garage_input()
	print("PACK_N_GARAGE ", JSON.stringify({"checks": _checks, "failures": _failures, "metrics": _metrics}))
	quit(0 if _failures.is_empty() else 1)

func _check_career() -> void:
	var directory := "res://.runtime/tmp"
	DirAccess.make_dir_recursive_absolute(directory)
	var save := "%s/pack-n-career-%d.cfg" % [directory, OS.get_process_id()]
	var legacy := "%s/pack-n-legacy-%d.cfg" % [directory, OS.get_process_id()]
	var street := Profiles.ALL[0]
	var other := Profiles.ALL[1]
	var paid := Profiles.ALL[8]
	var wallet := Economy.new()
	for base: Dictionary in Profiles.ALL:
		var effective := wallet.effective_profile(base)
		for field: String in Economy.CUSTOM_STYLES:
			_check(effective[field] == Economy.CUSTOM_STYLES[field][0].id, "%s 缺失字段使用原厂风格" % base.name)
			effective.erase(field)
		_check(effective.final_drive_scale == 1.0 and effective.suspension_stiff == 1.0,
			"%s 缺失字段使用原厂调校" % base.name)
		effective.erase("final_drive_scale")
		effective.erase("suspension_stiff")
		var expected := base.duplicate(true)
		expected.tire_upgrade = 0.0
		_check(expected == effective, "%s 原厂配置与旧版输出逐项相等" % base.name)

	var old := ConfigFile.new()
	old.set_value("garage", "bike", Economy.bike_id(paid))
	_check(old.save(legacy) == OK, "写入旧车库档样本")
	wallet.load_career(save, legacy)
	_check(wallet.owns(paid) and wallet.equipped == Economy.bike_id(paid)
		and wallet.custom_style_id(paid, "exhaust_tone") == "stock", "旧车库档能迁移车辆并使用原厂声浪")
	old.clear()
	old.set_value("career", "balance", 2000)
	old.set_value("career", "builds", {"street": {"paint": "pacific", "tires": 1, "engine": 1},
		"sport": {"exhaust_tone": "未知值", "final_drive_scale": NAN, "suspension_stiff": "无效"}})
	_check(old.save(save) == OK, "写入旧生涯档样本")
	wallet = Economy.new()
	wallet.load_career(save, "")
	var expected := street.duplicate(true)
	expected.color = "#1f4e91"
	expected.custom_paint = "#1f4e91"
	expected.grip = float(street.grip) * 1.065
	expected.tire_upgrade = 1.0
	expected.torque = float(street.torque) * 1.075
	expected.merge({"custom_livery": "", "custom_rim_paint": "", "exhaust_tone": "stock",
		"final_drive_scale": 1.0, "suspension_stiff": 1.0})
	_check(wallet.effective_profile(street) == expected, "旧涂装与升级的物理数值完全兼容")
	_check(wallet.custom_style_id(other, "exhaust_tone") == "stock" and
		wallet.tune_values(other) == wallet.tune_values(street), "无效字段回退为原厂值")
	_check(wallet.set_custom_style(paid, "custom_livery", "carbon").contains("已拥有")
		and wallet.set_tune(paid, .90, .80).contains("已拥有"), "未拥有车辆不能深改")
	_check(wallet.set_custom_style(street, "轮胎", "carbon").contains("有效")
		and wallet.set_custom_style(street, "custom_livery", "无效").contains("有效"),
		"无效槽位和风格不扣款")
	_check(wallet.set_tune(street, NAN, INF).contains("有效") and wallet.balance == 2000, "非法调校不写档")

	for pair: Array in [["custom_livery", "twin_stripe", "carbon", 180],
			["custom_rim_paint", "gold", "stealth", 150], ["exhaust_tone", "deep_twin", "titanium", 220]]:
		var balance := wallet.balance
		var slot: String = pair[0]
		_check(wallet.set_custom_style(street, slot, pair[1]).begins_with("已应用")
			and wallet.custom_style_id(street, slot) == pair[1] and wallet.balance == balance - pair[3],
			"可以购买 %s 且仅扣除标价" % pair[1])
		_check(wallet.set_custom_style(street, slot, pair[1]).contains("已经")
			and wallet.balance == balance - pair[3], "重复提交 %s 不扣款" % pair[1])
		_check(wallet.set_custom_style(street, slot, pair[2]).begins_with("已应用")
			and wallet.balance == balance - 2 * pair[3], "可切换到 %s" % pair[2])

	var balance := wallet.balance
	_check(wallet.set_tune(street, 5.0, .1).begins_with("已保存") and wallet.balance == balance,
		"免费保存调校并限幅")
	var reloaded := Economy.new()
	reloaded.load_career(save, "")
	_check(reloaded.balance == 900 and reloaded.balance == wallet.balance and reloaded.paint_id(street) == "pacific",
		"重载保留旧漆和正确余额")
	var spec := reloaded.effective_profile(street)
	_check(spec.custom_livery == "carbon" and spec.custom_rim_paint == "stealth" and spec.exhaust_tone == "titanium",
		"三种风格持久化并透传至车辆配置")
	_check(spec.final_drive_scale == 1.12 and spec.suspension_stiff == .80
		and is_equal_approx(spec.final, street.final * 1.12) and spec.suspension > street.suspension,
		"调校重载后影响传动比和悬挂顺应度")
	_check(reloaded.custom_style_id(other, "custom_livery") == "", "车库改装按车辆隔离")
	for slot: String in Economy.CUSTOM_STYLES:
		_check(reloaded.set_custom_style(street, slot, Economy.CUSTOM_STYLES[slot][0].id).begins_with("已应用")
			and reloaded.balance == balance, "恢复原厂风格免费")
	_check(reloaded.set_tune(street, 1.0, 1.0).begins_with("已保存")
		and reloaded.effective_profile(street) == expected, "恢复原厂调校后物理数值无偏差")
	reloaded.balance = 179
	_check(reloaded.set_custom_style(street, "custom_livery", "carbon").contains("180")
		and reloaded.balance == 179 and reloaded.custom_style_id(street, "custom_livery") == "",
		"余额不足时保留原厂拉花")
	for path: String in [save, legacy]:
		DirAccess.remove_absolute(path)

func _check_drivetrain() -> void:
	var wallet := Economy.new()
	wallet.redeem("951753")
	var speeds := {}
	for id: String in ["bmw_s1000rr", "kawasaki_zx4rr"]:
		var bike := Profiles.by_id(id)
		wallet.buy(bike)
		var results: Array[Vector2] = []
		for tuning: Array in [[.90, .80], [1.0, 1.0], [1.12, 1.25]]:
			wallet.set_tune(bike, tuning[0], tuning[1])
			var effective := wallet.effective_profile(bike)
			var model := Model.new()
			model.configure(effective)
			var sprint := _drive(model, 1, 27.0, 30)
			var top := _drive(model, model.gear_ratios.size() - 1, float(bike.limit) * .74, 3500)
			results.append(Vector2(sprint, top))
			_check(effective.suspension >= 0.0 and effective.suspension <= 1.0, "悬挂顺应度限幅")
		_check(results[2].x > results[1].x and results[1].x > results[0].x, "%s 高齿比增强一挡低速加速" % id)
		_check(results[0].y >= results[1].y and results[1].y > results[2].y, "%s 低齿比拉长最高挡实际尾速" % id)
		if id == "kawasaki_zx4rr":
			_check(results[0].y > results[1].y + 1.0, "ZX-4RR 的低齿比尾速高于原厂")
		_check(Economy.tuned_suspension(bike.suspension, .80) > bike.suspension
			and Economy.tuned_suspension(bike.suspension, 1.25) < bike.suspension, "调软增加顺应度、调硬增强支撑")
		speeds[id] = results.map(func(sample: Vector2) -> Array: return [snappedf(sample.x, .01), snappedf(sample.y, .01)])
	_metrics["齿比低、中、高各组的一挡及最高挡速度"] = speeds

static func _drive(model: Model, gear: int, initial_speed: float, steps: int) -> float:
	model.gear = gear
	model.speed_kph = initial_speed
	model.rpm = model.linked_rpm(gear)
	for step: int in steps:
		model.step_drivetrain(.01, FULL_THROTTLE)
	return model.speed_kph

func _check_visuals() -> void:
	for profile: Dictionary in Profiles.ALL:
		var id := Economy.bike_id(profile)
		var bike := Visual.new()
		bike.profile = profile.merged({"custom_livery": "carbon", "custom_rim_paint": "stealth"})
		root.add_child(bike)
		bike.install_ride_cockpit()
		_check(not bike._paint_slots.is_empty() and not bike._rim_slots.is_empty(), "%s 已找到车漆与轮毂材质" % id)
		if bike._paint_slots.is_empty() or bike._rim_slots.is_empty():
			bike.free()
			continue
		var body: Array = bike._paint_slots[0]
		_check(_finish(body) is ShaderMaterial and _finish(body).get_shader_parameter("pattern") == 2,
			"%s 初次加载即可应用配置中的拉花" % id)
		bike.set_paint("#466dab")
		for livery: Dictionary in Economy.LIVERIES:
			bike.apply_custom_style({"custom_livery": livery.id})
			var finish := _finish(body)
			if livery.id.is_empty():
				_check(finish is StandardMaterial3D and finish.albedo_color.is_equal_approx(Color("#466dab")),
					"%s 恢复无拉花时保留喷漆" % id)
			else:
				_check(finish is ShaderMaterial and finish.get_shader_parameter("pattern") == Visual.LIVERY_PATTERNS[livery.id]
					and finish.get_shader_parameter("paint").is_equal_approx(Color("#466dab")),
					"%s 应用 %s 并保留底漆" % [id, livery.title])
		var roles := {}
		for option: Dictionary in Economy.RIM_PAINTS:
			if option.id.is_empty():
				continue
			bike.apply_custom_style({"custom_rim_paint": option.id})
			for slot: Array in bike._rim_slots:
				var material := _finish(slot)
				roles[slot[3]] = true
				var colors: Array = Visual.RIM_STYLES[option.id]
				if slot[3] == Visual.RimPart.RIM_WITH_EDGE:
					_check(material is ShaderMaterial and material.get_shader_parameter("paint").is_equal_approx(colors[0])
						and material.get_shader_parameter("rim_edge").is_equal_approx(colors[1]),
						"%s 应用 %s 对应的轮毂和程序化轮缘" % [id, option.title])
				else:
					_check(material is ShaderMaterial and material.get_shader_parameter("tint").is_equal_approx(colors[slot[3]]),
						"%s 应用 %s 对应的部件配色" % [id, option.title])
		_check(roles.has(Visual.RimPart.RIM_WITH_EDGE) or (roles.has(Visual.RimPart.RIM)
			and roles.has(Visual.RimPart.EDGE)), "%s 有轮毂和轮缘两级配色" % id)
		_check(roles.has(Visual.RimPart.CONTRAST), "%s 有制动或车架撞色" % id)
		bike.apply_custom_style({})
		for slot: Array in bike._rim_slots:
			var mesh: MeshInstance3D = slot[0]
			var restored := mesh.material_override if slot[1] < 0 else mesh.get_surface_override_material(slot[1])
			_check(restored == slot[2], "%s 恢复部件原厂材质引用" % id)
		bike.free()

static func _finish(slot: Array) -> Material:
	var mesh: MeshInstance3D = slot[0]
	return mesh.material_override if slot[1] < 0 else mesh.get_active_material(slot[1])

func _check_audio() -> void:
	for id: String in ["street", "bmw_s1000rr", "honda_xr150l"]:
		var profile := Profiles.by_id(id)
		var mixes := {}
		for tone: String in ["", "stock", "titanium", "deep_twin", "无效"]:
			var sound := EngineSound.new()
			root.add_child(sound)
			var spec := profile.duplicate()
			if not tone.is_empty():
				spec.exhaust_tone = tone
			sound.configure(spec)
			for step: int in 100:
				sound.update_engine(profile.redline * .71, .8, .02)
			var drive_db: float = sound._drive.volume_db if sound._drive != null else 0.0
			var mix := Vector3(sound.volume_db, sound.high.volume_db, drive_db)
			_check(mix.is_finite() and is_finite(sound.pitch_scale) and is_finite(sound.high.pitch_scale),
				"%s 的 %s 声浪参数有限" % [id, tone])
			mixes[tone] = mix
			sound.free()
		_check(mixes[""].is_equal_approx(mixes.stock) and mixes["无效"].is_equal_approx(mixes.stock),
			"%s 缺失和未知声浪使用原厂混音" % id)
		_check(mixes.titanium.y > mixes.stock.y + 3.0 and mixes.deep_twin.y < mixes.stock.y - 3.0
			and mixes.titanium.x < mixes.stock.x - 2.0 and mixes.deep_twin.x > mixes.stock.x + 3.0,
			"%s 钛合金强化高频，低沉声浪强化低频" % id)
		if id != "street":
			_check(mixes.deep_twin.z > mixes.stock.z + 4.0, "%s 强化负载下的低频脉冲" % id)

func _check_vibration() -> void:
	_check(Feedback.rich_strength({}) == Vector2.ZERO, "静止无事时马达静默")
	var engine := Feedback.rich_strength({"rpm_ratio": 1.0, "throttle": 1.0})
	_check(engine.x > 2.0 * Feedback.rich_strength({"rpm_ratio": .85, "throttle": 1.0}).x
		and engine.x > Feedback.rich_strength({"rpm_ratio": 1.0}).x, "红线共振随油门渐强")
	var shift := Feedback.rich_strength({"shift_pulse": 1.0})
	_check(shift.y > .4 and shift.y > shift.x, "换挡以强马达突出冲击")
	var gravel := {"gravel": 1.0, "speed_kph": 70.0, "distance_m": 40.0}
	var grains := Feedback.rich_strength(gravel)
	_check(grains.x > 0.0 and grains.y == 0.0
		and not is_equal_approx(grains.x, Feedback.rich_strength(gravel.merged({"distance_m": 40.021}, true)).x)
		and Feedback.rich_strength(gravel.merged({"speed_kph": 0.0}, true)) == Vector2.ZERO,
		"碎石颗粒跟随行驶距离，停车无反馈")
	var dry_slip := Feedback.rich_strength({"rear_slip": .35})
	var wet_slip := Feedback.rich_strength({"rear_slip": .35, "wetness": 1.0})
	_check(wet_slip.x > dry_slip.x and dry_slip.x > 0.0 and wet_slip.y == 0.0, "湿地打滑增强高频")
	_check(Feedback.rich_strength({"lateral_use": .95}).x > Feedback.rich_strength({"lateral_use": .80}).x,
		"横向抓地接近极限时渐进预警")
	var abs_peak := Feedback.rich_strength({"abs_active": true, "time_sec": 0.0})
	_check(abs_peak.x > .20 and abs_peak.is_equal_approx(Feedback.rich_strength({"abs_active": true,
		"time_sec": 1.0 / 14.0})) and Feedback.rich_strength({"abs_active": true, "time_sec": 1.0 / 28.0}).length() < .001,
		"ABS 每秒十四次脉动")
	var pop := Feedback.rich_strength({"backfire_energy": 1.0})
	var scrape := Feedback.rich_strength({"impact_strength": 1.0})
	var landing := Feedback.rich_strength({"landing_impact": 1.0})
	_check(pop.x > 0.0 and pop.y > 0.0 and pop.y < shift.y, "回火是独立小冲击")
	_check(landing.y > scrape.y and scrape.y > shift.y, "护栏与硬着陆分别产生重低频")
	var maximum := Feedback.rich_strength({"rpm_ratio": 1.0, "throttle": 1.0, "shift_pulse": 1.0,
		"gravel": 1.0, "speed_kph": 200.0, "distance_m": 2.0, "rear_slip": 1.0, "wetness": 1.0,
		"lateral_use": 1.0, "abs_active": true, "backfire_energy": 1.0, "impact_strength": 1.0, "landing_impact": 1.0})
	_check(maximum.x > .7 and maximum.x <= .85 and maximum.y > .85 and maximum.y <= .95, "叠加后软限幅")
	_check(Feedback.rich_strength({"rpm_ratio": NAN, "throttle": INF, "shift_pulse": "1",
		"speed_kph": -INF, "wetness": null, "rear_slip": {}, "gravel": 1.0, "distance_m": NAN,
		"abs_active": true, "time_sec": INF}).is_finite(),
		"异常输入不会产生 NaN")
	_check(Feedback.strength(900.0, 0, 0, 0, 0, 0, 1) == Vector2(.08, .04)
		and Feedback.strength(11000.0, 1, 1, 1, .5, .1, 1, 1, 1, 1) == Vector2(.35, .45)
		and Feedback.strength(900.0, 0, 0, 0, 0, .25, .5) == Vector2(.04, .17), "旧版接口值完全兼容")

func _check_garage_input() -> void:
	var garage := Garage.new()
	var wallet := Economy.new()
	garage.economy = wallet
	var previews: Array[Dictionary] = []
	var throttles: Array[float] = []
	var signals: Array[Array] = []
	garage.preview_profile_changed.connect(func(spec: Dictionary) -> void: previews.append(spec))
	garage.preview_throttle_changed.connect(func(value: float) -> void: throttles.append(value))
	var save_style := func(index: int, slot: String, value: String) -> void:
		signals.append([index, slot, value])
		garage.refresh_economy(wallet.set_custom_style(Profiles.ALL[index], slot, value))
	var save_tune := func(index: int, final_scale: float, stiffness: float) -> void:
		signals.append([index, final_scale, stiffness])
		garage.refresh_economy(wallet.set_tune(Profiles.ALL[index], final_scale, stiffness))
	garage.requested_custom_style.connect(save_style)
	garage.requested_tune.connect(save_tune)
	root.add_child(garage)
	garage.open_garage(0)
	await process_frame
	await process_frame
	_check(garage._preview != null, "新车库使用现有 3D 展台")
	_garage_key(garage, KEY_Y)
	_garage_pad(garage, JOY_BUTTON_LEFT_SHOULDER)
	_check(garage._view == Garage.View.UPGRADE, "左肩键仍能从喷漆进入改装")
	_garage_key(garage, KEY_E)
	_check(garage._view == Garage.View.PAINT, "E 键仍能从改装返回喷漆")
	_garage_key(garage, KEY_Q)
	_check(garage._view == Garage.View.UPGRADE, "旧喷漆到改装流程兼容")
	var tune_tab: Button = garage._metrics.get_child(0).get_child(2)
	tune_tab.pressed.emit()
	_check(garage._view == Garage.View.TUNE and garage._choices.size() == 5, "点击页签进入深改调校")
	_garage_pad(garage, JOY_BUTTON_DPAD_RIGHT)
	_check(garage._preview != null and garage._preview._livery_pattern == 1
		and wallet.custom_style_id(Profiles.ALL[0], "custom_livery") == "", "预览即时更新且未扣款")
	_garage_pad(garage, JOY_BUTTON_A)
	_check(signals == [[0, "custom_livery", "twin_stripe"]] and wallet.balance == 1020,
		"确认后按绝对车型索引发送改装信号")
	_garage_key(garage, KEY_DOWN)
	garage._tune_nudges[3].pressed.emit()
	_check(garage._preview != null and garage._preview._rim_style == "gold", "鼠标可切换轮毂预览")
	_garage_key(garage, KEY_DOWN)
	_garage_key(garage, KEY_RIGHT)
	_garage_key(garage, KEY_SPACE)
	_garage_key(garage, KEY_SPACE, false)
	_check(previews.back().exhaust_tone == "titanium" and throttles == [1.0, 0.0],
		"试听使用未保存的声浪预览与现有油门信号")
	_garage_key(garage, KEY_DOWN)
	_garage_key(garage, KEY_LEFT)
	_garage_key(garage, KEY_DOWN)
	_garage_pad(garage, JOY_BUTTON_DPAD_RIGHT)
	_check(garage._tune_summary.text.contains("压弯支撑更强")
		and garage._tune_summary.text.contains("最高挡") and garage._tune_summary.text.contains("推重比"),
		"调节时显示红线速度、推重和支撑")
	_garage_key(garage, KEY_ENTER)
	_check(signals.size() == 2 and signals.back() == [0, .99, 1.05] and wallet.balance == 1020,
		"免费保存两项调校并发送完整信号")
	_garage_pad(garage, JOY_BUTTON_LEFT_SHOULDER)
	_check(garage._view == Garage.View.UPGRADE and previews.back().exhaust_tone == "stock"
		and garage._preview != null and garage._preview._rim_style == "", "返回改装页恢复未确认的样式")
	_garage_pad(garage, JOY_BUTTON_LEFT_STICK)
	_check(garage._view == Garage.View.TUNE, "按下左摇杆进入深改调校")
	_garage_key(garage, KEY_T)
	_check(garage._view == Garage.View.UPGRADE, "T 返回进入深改前的页签")
	_garage_key(garage, KEY_T)
	_check(garage._view == Garage.View.TUNE, "T 进入深改调校")
	garage.requested_custom_style.disconnect(save_style)
	_garage_key(garage, KEY_LEFT)
	_garage_key(garage, KEY_ENTER)
	_check(garage._view == Garage.View.TUNE and wallet.custom_style_id(Profiles.ALL[0], "custom_livery") == ""
		and wallet.balance == 1020, "主控信号尚未接线时车库仍可免费恢复原厂")
	garage.queue_free()
	await process_frame

static func _garage_key(garage: Garage, key: Key, pressed := true) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = pressed
	garage.handle_input(event)

static func _garage_pad(garage: Garage, button: JoyButton) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = true
	garage.handle_input(event)

func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr(label)
