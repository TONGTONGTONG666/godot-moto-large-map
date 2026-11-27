extends RefCounted

const Model = preload("res://scripts/control_model.gd")
const SAVE_PATH := "user://coast-career.cfg"
const LEGACY_GARAGE := "user://coast-garage.cfg"
const CASH_LIMIT := 9_999_999
const STARTING_CASH := 1200
const TOUR_PAY := 1800
const TOUR_REWARD_ID := "island_roadbook"
const PAINT_COST := 275
const MAX_LEVEL := 2
const PAINTS := [
	{"id": "", "title": "原厂漆", "color": ""},
	{"id": "cinnabar", "title": "朱砂红", "color": "#9c2833"},
	{"id": "pacific", "title": "太平洋蓝", "color": "#1f4e91"},
	{"id": "pine", "title": "松林绿", "color": "#295949"},
	{"id": "champagne", "title": "香槟金", "color": "#c09b66"},
	{"id": "pearl", "title": "云母白", "color": "#e4e7e5"},
	{"id": "graphite", "title": "石墨灰", "color": "#353c46"},
	{"id": "violet", "title": "夜幕紫", "color": "#67458d"},
]
const LIVERIES := [
	{"id": "", "title": "原厂素色", "cost": 0},
	{"id": "twin_stripe", "title": "赛道双条纹", "cost": 180},
	{"id": "carbon", "title": "碳纤暗纹", "cost": 180},
	{"id": "neon_edge", "title": "霓虹流光拉花", "cost": 180},
]
const RIM_PAINTS := [
	{"id": "", "title": "原厂金属", "cost": 0},
	{"id": "gold", "title": "锻造暗金", "cost": 150},
	{"id": "crimson", "title": "赛道烈红", "cost": 150},
	{"id": "cyan", "title": "电光青", "cost": 150},
	{"id": "stealth", "title": "哑黑红边", "cost": 150},
]
const EXHAUST_TONES := [
	{"id": "stock", "title": "原厂平衡", "cost": 0},
	{"id": "titanium", "title": "钛合金高亢", "cost": 220},
	{"id": "deep_twin", "title": "低沉轰鸣", "cost": 220},
]
const CUSTOM_STYLES := {"custom_livery": LIVERIES, "custom_rim_paint": RIM_PAINTS, "exhaust_tone": EXHAUST_TONES}
const FINAL_DRIVE_RANGE := Vector2(.90, 1.12)
const SUSPENSION_RANGE := Vector2(.80, 1.25)
const UPGRADES := {
	"tires": {"title": "轮胎", "description": "提高压弯及纵向抓地", "cost": 650},
	"brakes": {"title": "制动", "description": "提高可用制动力，仍受轮胎抓地限制", "cost": 820},
	"engine": {"title": "引擎调校", "description": "提高油门下的扭矩，保留原挡位", "cost": 1150},
}
const STARTER_IDS := ["street", "sport", "adv", "dirt", "city", "touring", "motard", "cruiser"]

var balance := STARTING_CASH
var equipped := "street"
var trips_completed := 0
var safe_streak := 0
var save_path := ""
var _owned := {}
var _builds := {}
var _rewards := {}
var _read_failed := false

func load_career(path: String, garage_path: String = LEGACY_GARAGE) -> void:
	save_path = path
	if save_path.is_empty():
		return
	var data := ConfigFile.new()
	var status := data.load(save_path)
	if status == OK:
		balance = clampi(int(data.get_value("career", "balance", STARTING_CASH)), 0, CASH_LIMIT)
		equipped = str(data.get_value("career", "equipped", "street"))
		trips_completed = maxi(0, int(data.get_value("career", "trips_completed", 0)))
		safe_streak = maxi(0, int(data.get_value("career", "safe_streak", 0)))
		_owned = _dictionary(data.get_value("career", "owned", {}))
		_builds = _dictionary(data.get_value("career", "builds", {}))
		_rewards = _dictionary(data.get_value("career", "rewards", {}))
	elif status == ERR_FILE_NOT_FOUND:
		if not garage_path.is_empty() and data.load(garage_path) == OK:
			equipped = str(data.get_value("garage", "bike", "street"))
			if not equipped.is_empty() and equipped not in STARTER_IDS:
				_owned[equipped] = true
	else:
		_read_failed = true
		push_warning("Could not read career save: "+error_string(status))

func owns(profile: Dictionary) -> bool:
	var id := bike_id(profile)
	return id in STARTER_IDS or _owned.get(id, false) == true

func price(profile: Dictionary) -> int:
	if bike_id(profile) in STARTER_IDS:
		return 0
	return maxi(0, int(profile.get("price_usd", 0)))

func buy(profile: Dictionary) -> String:
	if owns(profile):
		return "这辆车已在车库"
	var amount := price(profile)
	if amount <= 0:
		return "这辆车的售价暂不可用"
	if balance < amount:
		return "差 $%s 可购买" % money(amount-balance)
	var before := _snapshot()
	balance -= amount
	_owned[bike_id(profile)] = true
	if not _commit(before):
		return "未能保存，购车款未扣除"
	return "已购买 %s" % profile.name

func equip(profile: Dictionary) -> bool:
	if not owns(profile):
		return false
	if equipped == bike_id(profile):
		return true
	var before := _snapshot()
	equipped = bike_id(profile)
	return _commit(before)

func paint_id(profile: Dictionary) -> String:
	return str(_build(profile).get("paint", ""))

func paint(profile: Dictionary, id: String) -> String:
	var choice := _paint_choice(id)
	if choice.is_empty() or not owns(profile):
		return "请选择已拥有的车辆及有效漆色"
	if id == paint_id(profile):
		return "车辆已经使用这个漆色"
	if balance < PAINT_COST:
		return "喷漆需要 $%s" % money(PAINT_COST)
	var before := _snapshot()
	var update := _build(profile).duplicate()
	update.paint = id
	_builds[bike_id(profile)] = update
	balance -= PAINT_COST
	if not _commit(before):
		return "未能保存，喷漆款未扣除"
	return "已喷涂 · %s" % choice.title

func upgrade_level(profile: Dictionary, key: String) -> int:
	return clampi(int(_build(profile).get(key, 0)), 0, MAX_LEVEL)

func upgrade_cost(profile: Dictionary, key: String) -> int:
	if not UPGRADES.has(key) or upgrade_level(profile, key) >= MAX_LEVEL:
		return 0
	return int(UPGRADES[key].cost)*int(1+upgrade_level(profile, key))

func upgrade(profile: Dictionary, key: String) -> String:
	if not UPGRADES.has(key) or not owns(profile):
		return "请选择已拥有的车辆及有效改装项"
	var amount := upgrade_cost(profile, key)
	if amount == 0:
		return "这项改装已满级"
	if balance < amount:
		return "这项改装需要 $%s" % money(amount)
	var before := _snapshot()
	var update := _build(profile).duplicate()
	update[key] = upgrade_level(profile, key)+1
	_builds[bike_id(profile)] = update
	balance -= amount
	if not _commit(before):
		return "未能保存，改装款未扣除"
	return "%s已升级 · %d / %d" % [UPGRADES[key].title, update[key], MAX_LEVEL]

func custom_style_id(profile: Dictionary, slot: String) -> String:
	var options: Array = CUSTOM_STYLES.get(slot, [])
	if options.is_empty():
		return ""
	var stored: Variant = _build(profile).get(slot)
	for option: Dictionary in options:
		if stored is String and option.id == stored:
			return stored
	return options[0].id

func set_custom_style(profile: Dictionary, slot: String, value: String) -> String:
	var options: Array = CUSTOM_STYLES.get(slot, [])
	if not owns(profile):
		return "请选择已拥有的车辆"
	for option: Dictionary in options:
		if option.id != value:
			continue
		if value == custom_style_id(profile, slot):
			return "车辆已经使用此风格"
		if balance < int(option.cost):
			return "这项改装需要 $%s" % money(option.cost)
		var before := _snapshot()
		var update := _build(profile).duplicate()
		update[slot] = value
		_builds[bike_id(profile)] = update
		balance -= int(option.cost)
		if not _commit(before):
			return "未能保存，改装款未扣除"
		return "已应用 · %s" % option.title
	return "请选择有效的改装风格"

func tune_values(profile: Dictionary) -> Dictionary:
	var build := _build(profile)
	return {
		"final_drive_scale": _tune_value(build.get("final_drive_scale"), FINAL_DRIVE_RANGE),
		"suspension_stiff": _tune_value(build.get("suspension_stiff"), SUSPENSION_RANGE),
	}

func set_tune(profile: Dictionary, final_drive_scale: float, suspension_stiff: float) -> String:
	if not owns(profile):
		return "请选择已拥有的车辆"
	if not is_finite(final_drive_scale) or not is_finite(suspension_stiff):
		return "请输入有效的调校数值"
	var final_scale := _tune_value(final_drive_scale, FINAL_DRIVE_RANGE)
	var stiffness := _tune_value(suspension_stiff, SUSPENSION_RANGE)
	var current := tune_values(profile)
	if is_equal_approx(final_scale, current.final_drive_scale) and is_equal_approx(stiffness, current.suspension_stiff):
		return "车辆已经使用此调校"
	var before := _snapshot()
	var update := _build(profile).duplicate()
	update.final_drive_scale = final_scale
	update.suspension_stiff = stiffness
	_builds[bike_id(profile)] = update
	if not _commit(before):
		return "未能保存，调校已恢复"
	return "已保存调校 · 齿比 ×%.2f / 悬挂 ×%.2f" % [final_scale, stiffness]

static func _tune_value(value: Variant, limits: Vector2) -> float:
	if (value is float or value is int) and is_finite(float(value)):
		return clampf(float(value), snappedf(limits.x, .01), snappedf(limits.y, .01))
	return 1.0

static func tuned_suspension(compliance: float, stiffness: float) -> float:
	return clampf(compliance - (stiffness - 1.0) * .80, 0.0, 1.0) if stiffness != 1.0 else compliance

func effective_profile(profile: Dictionary) -> Dictionary:
	var result := profile.duplicate(true)
	var color := _paint_choice(paint_id(profile))
	if not color.is_empty() and not str(color.color).is_empty():
		result.color = color.color
		result.custom_paint = color.color
	var tires := float(upgrade_level(profile, "tires"))
	result.grip = float(result.grip)*(1.0 + tires*.065)
	result.tire_upgrade = tires
	var brakes := float(upgrade_level(profile, "brakes"))
	if brakes > 0.0:
		var brakes_spec: Dictionary = result.get("chassis", {})
		brakes_spec.front_brake = float(brakes_spec.get("front_brake", Model.FRONT_BRAKE))*(1.0+brakes*.12)
		brakes_spec.rear_brake = float(brakes_spec.get("rear_brake", Model.REAR_BRAKE))*(1.0+brakes*.12)
		result.chassis = brakes_spec
	var engine := 1.0+float(upgrade_level(profile, "engine"))*.075
	result.torque = float(result.torque)*engine
	if engine > 1.0 and result.has("torque_curve"):
		var torque_curve: Array[Vector2] = []
		for sample: Vector2 in result.torque_curve:
			torque_curve.append(Vector2(sample.x, sample.y*engine))
		result.torque_curve = torque_curve
	for slot: String in CUSTOM_STYLES:
		result[slot] = custom_style_id(profile, slot)
	var tune := tune_values(profile)
	result.merge(tune, true)
	if tune.final_drive_scale != 1.0 and result.has("final"):
		result.final = float(result.final) * tune.final_drive_scale
	if tune.suspension_stiff != 1.0 and result.has("suspension"):
		result.suspension = tuned_suspension(result.suspension, tune.suspension_stiff)
	return result

func has_reward(id: String) -> bool:
	return _rewards.get(id, false) == true

func claim_roadbook() -> bool:
	if has_reward(TOUR_REWARD_ID):
		return false
	var before := _snapshot()
	_rewards[TOUR_REWARD_ID] = true
	balance = mini(CASH_LIMIT, balance+TOUR_PAY)
	return _commit(before)

func finish_trip(sequence: int, pay: int) -> bool:
	return _finish_trip(sequence, pay, null)

func finish_passenger_trip(sequence: int, pay: int, clean: bool) -> bool:
	return _finish_trip(sequence, pay, clean)

func break_safe_streak() -> bool:
	if safe_streak == 0:
		return true
	var before := _snapshot()
	safe_streak = 0
	return _commit(before)

func _finish_trip(sequence: int, pay: int, clean: Variant) -> bool:
	if sequence != trips_completed or pay <= 0:
		return false
	var before := _snapshot()
	trips_completed += 1
	if clean != null:
		safe_streak = safe_streak + 1 if clean else 0
	balance = mini(CASH_LIMIT, balance+pay)
	return _commit(before)

func redeem(code: String) -> String:
	if code.strip_edges() != "951753":
		return "兑换码无效"
	var before := _snapshot()
	balance = CASH_LIMIT
	if not _commit(before):
		return "未能保存，余额未更改"
	return "测试钱包已设为 $%s" % money(CASH_LIMIT)

static func bike_id(profile: Dictionary) -> String:
	return str(profile.get("id", profile.get("kind", "")))

static func money(amount: int) -> String:
	var digits := str(amount)
	var cursor := digits.length()-3
	while cursor > 0:
		digits = digits.insert(cursor, ",")
		cursor -= 3
	return digits

func _build(profile: Dictionary) -> Dictionary:
	return _dictionary(_builds.get(bike_id(profile), {}))

func _paint_choice(id: String) -> Dictionary:
	for option: Dictionary in PAINTS:
		if option.id == id:
			return option
	return {}

static func _dictionary(value: Variant) -> Dictionary:
	return value if value is Dictionary else {}

func _snapshot() -> Dictionary:
	return {"balance": balance, "equipped": equipped, "trips_completed": trips_completed, "safe_streak": safe_streak,
		"owned": _owned.duplicate(), "builds": _builds.duplicate(true), "rewards": _rewards.duplicate()}

func _commit(before: Dictionary) -> bool:
	if save_path.is_empty():
		return true
	var status := ERR_FILE_CORRUPT if _read_failed else _write()
	if status == OK:
		return true
	balance = before.balance
	equipped = before.equipped
	trips_completed = before.trips_completed
	safe_streak = before.safe_streak
	_owned = before.owned
	_builds = before.builds
	_rewards = before.rewards
	push_warning("Could not save career: "+error_string(status))
	return false

func _write() -> Error:
	var data := ConfigFile.new()
	for key: String in ["balance", "equipped", "trips_completed", "safe_streak"]:
		data.set_value("career", key, get(key))
	data.set_value("career", "owned", _owned)
	data.set_value("career", "builds", _builds)
	data.set_value("career", "rewards", _rewards)
	var temporary := save_path+".%d.tmp" % OS.get_process_id()
	var status := data.save(temporary)
	if status == OK:
		status = DirAccess.rename_absolute(temporary, save_path)
	if status != OK and FileAccess.file_exists(temporary):
		DirAccess.remove_absolute(temporary)
	return status
