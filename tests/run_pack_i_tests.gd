extends SceneTree

const Demo = preload("res://ride_demo.tscn")
const Economy = preload("res://scripts/ride_economy.gd")
const Jobs = preload("res://scripts/ride_passenger_jobs.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const Events = preload("res://scripts/ride_events.gd")
const OUTPUT := "res://.runtime/qa-pack-i/"

var demo: Node3D
var failures: Array[String] = []
var checks := 0
var metrics := {}
var windowed := false

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	windowed = DisplayServer.get_name() != "headless"
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	demo = Demo.instantiate()
	demo.testing = true
	root.add_child(demo)
	demo.ride_event.selection = Events.TOUR
	demo.weather_clock.set_mode("sun", 0.0)
	demo.weather_clock.set_hour(14.0)
	await wait_ticks(20)
	var source: Dictionary = demo.passenger_jobs.terminals[0]
	await _contracts(source)
	_persistence()
	await _garage(source)
	print("PACK_I ", JSON.stringify({"checks":checks, "metrics":metrics,"failures":failures}))
	demo.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _contracts(source: Dictionary) -> void:
	var jobs: Jobs = demo.passenger_jobs
	await park(source)
	var at: Vector3 = source.at
	check(not jobs.cycle_offer(at, 3.0) and not jobs.cycle_offer(at, 0, false)
		and not jobs.cycle_offer(at+Vector3.RIGHT*6), "离开车位、行驶或离地时不能换单")
	demo.activate_or_interact()
	check(jobs.trip.get("contract") == "standard", "默认首单保留旧契约")
	var standard := settle()
	check(standard.bonus == roundi(standard.base*.15) and standard.contract_bonus == 0
		and standard.streak_bonus == 0 and standard.streak == 1, "旧版 15% 首单奖励与首次安全计数")

	await park(source)
	press_key(KEY_F9)
	await wait_ticks(3)
	check("平稳专车" in jobs.prompt(at,0.0).detail, "F9 切换到平稳专车")
	await capture("station")
	demo.activate_or_interact()
	check(jobs.trip.get("contract") == "comfort" and not jobs.cycle_offer(at), "接单后冻结契约")
	jobs.sample_comfort(.2,-5.0,deg_to_rad(10.0))
	var comfortable := settle()
	check(comfortable.contract_bonus == roundi(comfortable.base*.25)
		and comfortable.streak_bonus == roundi(comfortable.base*.05), "平稳小费与二连胜奖励分开计入")
	for braking: bool in [true,false]:
		await accept(source,1)
		jobs.sample_comfort(.19, -6.2 if braking else 0.0, 0.0 if braking else deg_to_rad(25.0))
		check(jobs.contract_status().contains("急刹" if braking else "甩尾"), "平顺判定显示实际原因")
		var rough := settle()
		check(rough.contract_bonus == 0 and rough.bonus > 0, "驾驶不平顺只取消舒适小费")

	await accept(source,2)
	var time_limit: int = jobs.trip.time_limit
	var before := jobs.contract_status()
	jobs.update(10.0,at,true,42,50,"",false)
	check(before.begins_with("剩余 %d 秒" % time_limit) and jobs.contract_status().begins_with("剩余 %d 秒" % (time_limit-10)),
		"里程限时从接单开始实时倒计时")
	await capture("express")
	var express := settle()
	check(express.contract_bonus == roundi(express.base*.35) and express.streak_bonus == roundi(express.base*.20),
		"限时内零碰撞获得急送奖，五连胜达到封顶")
	await accept(source,2)
	jobs.update(jobs.trip.time_limit + .1,at,true,0,0,"",false)
	check(jobs.contract_status().contains("已超时"), "超时即时显示")
	var late := settle()
	check(late.contract_bonus == 0 and late.streak_bonus == roundi(late.base*.20), "超时无急送奖金，连胜继续并保持封顶")
	await accept(source,2)
	jobs.update(.1,at,true,10,50,"护栏擦碰",false)
	check(jobs.contract_status().contains("碰撞"), "发生碰撞及时显示急送失格")
	check(demo.economy.safe_streak == 0, "违章当下重置连胜，无需等到送达结算")
	var collision := settle()
	check(collision.contract_bonus == 0 and collision.bonus == 0 and demo.economy.safe_streak == 0,
		"碰撞同时取消急送和安全奖并清零连胜")

	await accept(source,3)
	jobs.update_conditions(Vector2(1,0),false,Profiles.ALL[2])
	jobs.update(.1,at,true,0,0,"",false)
	check(jobs.contract_status() == "路况津贴 +25% · 适配 +10%", "雨天 ADV 津贴可见")
	var rain := settle()
	check(rain.contract_bonus == roundi(rain.base*.25) and rain.adaptation == roundi(rain.base*.10), "雨天 25% 加 ADV 10%")
	await accept(source,3)
	jobs.update_conditions(Vector2(0,1),false,{"kind":"street","tire_upgrade":1})
	jobs.update(.1,at,true,0,0,"",false)
	var snow := settle()
	check(snow.contract_bonus == roundi(snow.base*.30) and snow.adaptation == roundi(snow.base*.10), "雪天 30% 加改装轮胎 10%")
	await accept(source,3)
	jobs.update_conditions(Vector2.ZERO,true,Profiles.ALL[0])
	jobs.update(.1,at,true,0,0,"",false)
	var night := settle()
	check(night.contract_bonus == roundi(night.base*.20) and night.adaptation == 0, "普通街车夜间只领 20% 津贴")
	await accept(source,3)
	jobs.trip.features = "城内街网 / 山路多弯"
	jobs.update_conditions(Vector2.ZERO,false,Profiles.ALL[2])
	jobs.update(.1,at,true,0,0,"",true)
	var mountain := settle()
	check(mountain.contract_bonus == roundi(mountain.base*.20) and mountain.adaptation > 0
		and mountain.streak_bonus == 0, "山路生效，闯红灯仍清零安全连胜")
	await accept(source,3)
	jobs.trip.features = "城内街网"
	jobs.update_conditions(Vector2.ZERO,false,Profiles.ALL[2])
	jobs.update(.1,at,true,0,0,"",false)
	var dry := settle()
	check(dry.contract_bonus == 0 and dry.adaptation == 0, "晴天平路没有路况或适配津贴")
	metrics.contracts = {"standard":standard, "comfort":comfortable, "express":express,
		"rain":rain, "snow":snow, "night":night, "mountain":mountain,"express_seconds":time_limit}

func accept(source: Dictionary, choices: int) -> void:
	await park(source)
	for index in choices:
		check(demo.cycle_passenger_offer(), "停稳时可切换契约")
	demo.activate_or_interact()
	check(demo.passenger_jobs.trip.get("contract") == Jobs.CONTRACTS[choices], "接单使用当前契约")

func settle() -> Dictionary:
	var jobs: Jobs = demo.passenger_jobs
	var sequence: int = demo.economy.trips_completed
	var target: Vector3 = jobs.trip.destination.at
	jobs.interact(target,0.0,true)
	demo._sync_passenger()
	check(demo.economy.trips_completed == sequence+1 and jobs.trip.is_empty(), "到站只入账一次")
	return jobs.receipt.duplicate()

func _persistence() -> void:
	var path := OUTPUT + "career-%d.cfg" % OS.get_process_id()
	var old := ConfigFile.new()
	old.set_value("career","trips_completed",8)
	old.set_value("career","balance",1400)
	check(old.save(path) == OK,"写入旧格式测试存档")
	var wallet := Economy.new()
	wallet.load_career(path,"")
	check(wallet.safe_streak == 0 and wallet.trips_completed == 8,"旧存档无连胜字段时读取为零")
	check(wallet.finish_passenger_trip(8,200,true) and not wallet.finish_passenger_trip(8,200,true)
		and wallet.finish_passenger_trip(9,250,true),"连胜和收入原子提交，重复回执不入账")
	var reload := Economy.new()
	reload.load_career(path,"")
	check(reload.safe_streak == 2 and reload.balance == 1850 and reload.trips_completed == 10,"重载后保留连胜与余额")
	check(reload.finish_trip(10,100) and reload.safe_streak == 2,"旧接口调用保留原有行为")
	check(reload.finish_passenger_trip(11,100,false),"违规订单结算")
	wallet.load_career(path,"")
	check(wallet.safe_streak == 0 and wallet.trips_completed == 12,"违规归零写入存档")
	DirAccess.remove_absolute(path)
	var failing := Economy.new()
	failing.load_career(OUTPUT+"不存在的目录/存档.cfg","")
	check(not failing.finish_passenger_trip(0,200,true) and failing.safe_streak == 0
		and failing.balance == Economy.STARTING_CASH and failing.trips_completed == 0, "写入失败时同步回滚余额与连胜")

func _garage(source: Dictionary) -> void:
	await park(source)
	check(demo.open_garage(), "停稳后可进车库")
	var balance: int = demo.economy.balance
	demo.economy.balance = 0
	demo._buy_bike(8)
	check(demo.workshop_change.is_empty(), "买车失败时没有试车标记")
	demo.economy.balance = balance
	demo._upgrade_bike(0,"tires")
	check(demo.workshop_change.get("index",-1) == 0 and demo.garage._test_route.visible, "轮胎成功升级后提供试车按钮")
	demo.close_overlay()
	check(not demo.rerun_offer.is_empty(), "出库保留一键试车")
	await capture("workshop-exit")
	await wait_ticks(3)
	press_key(KEY_F11)
	await wait_ticks(3)
	check(demo.navigation.active(), "出库 F11 一键开始公路导航")
	if not demo.navigation.active():
		return
	var destination: Dictionary = demo.navigation.destination.duplicate()
	metrics.upgrade_route = destination.title
	await park({"at":destination.at,"yaw":0.0})
	check(demo.rerun_offer.get("arrived",false), "导航抵达后允许启动同一计时段")
	demo.activate_event()
	check(demo.ride_event.active and demo.ride_event.selection == destination.event_index
		and demo.workshop_change.is_empty(), "开始试跑后消费改装标记并沿用原计时")
	demo.ride_event.cancel()
	await park(source)
	demo.economy.redeem("951753")
	check(demo.open_garage(), "可再次打开车库")
	demo._buy_bike(8)
	check(demo.workshop_change.get("index",-1) == 8 and demo.garage._test_route.visible, "新购车辆提供试车入口")
	await capture("workshop-garage")
	press_key(KEY_F11)
	check(demo.bike_index == 8 and not demo.garage.visible and demo.navigation.active(), "车库内试车按钮换上已购车辆并导航")

func park(station: Dictionary) -> void:
	demo._place_bike(station.at+Vector3.UP*.12, station.yaw)
	await wait_ticks(42)

func wait_ticks(count: int) -> void:
	for tick in count:
		await physics_frame

func press_key(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.pressed = true
	demo._input(key)

func capture(label: String) -> void:
	if not windowed:
		return
	var hud = demo.hud
	for frame in 3:
		demo._update_hud()
		await process_frame
		await RenderingServer.frame_post_draw
	var bounds: Vector2 = hud.size
	var passenger: Rect2 = hud._passenger_layout(bounds.x,bounds.y) if not hud.passenger_job.is_empty() else Rect2()
	var card: Rect2 = hud._career_layout(bounds.y,passenger) if not hud.career_card.is_empty() else Rect2()
	check(root.size == Vector2i(1280,800) and not card.intersects(passenger), "1280×800 契约与生涯卡布局净距")
	check(root.get_texture().get_image().save_png(OUTPUT+label+".png") == OK,"窗口实拍 "+label)
	if label == "express":
		var live: Dictionary = hud.passenger_job
		hud.passenger_job = live.duplicate()
		hud.passenger_job.title = "送往 Liberty Heights · Federal Intercity Passenger Terminal and Overnight Transfer Platform / " \
			+ "Eastbound Mountain Service and Harbor District Transfer Concourse"
		passenger = hud._passenger_layout(bounds.x,bounds.y)
		card = hud._career_layout(bounds.y,passenger)
		check(hud._passenger_rows[0].get_line_count() > 1 and passenger.end.x <= bounds.x - hud.GAUGE_OFFSET \
			and not card.intersects(passenger),
			"超长站名完整换行并避开仪表区")
		hud.passenger_job = live

func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures.append(message)
		push_error(message)
