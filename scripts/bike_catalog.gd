extends RefCounted
## U.S. reference trims for the twenty entries appended to the garage.
## Dimensional inputs are OEM figures. Engine and chassis tuning are game parameters.

const HONDA := "https://powersports.honda.com/motorcycle/"
const YAMAHA := "https://www.yamahamotorsports.com/models/"
const KAWASAKI := "https://www.kawasaki.com/en-us/products/ProductSpecSheetPDF/"
const SUZUKI := "https://suzukicycles.com/"

const FRONT_TIRES := {
	"road": Vector3(120, 70, 17), "light": Vector3(110, 70, 17), "adv": Vector3(90, 90, 21),
}
const REAR_TIRES := {
	"road": Vector3(180, 55, 17), "light": Vector3(160, 60, 17), "adv": Vector3(150, 70, 18),
}

static func build(rider_mass: float) -> Array[Dictionary]:
	var bikes: Array[Dictionary] = [
		_entry("honda_xr150l", "Honda XR150L", "XR150L", "dirt", "风冷单缸 / 后货架与窄轮", "#d9d8d0",
			_oem(2026, 3399, HONDA + "dual-sport/xr150l/2026/xr150l", 149, 127.9, 1359, 833, 10.6, 5),
			{"torque": 12.0, "peak": 6000.0, "redline": 8900.0, "limit": 109.0, "inertia": .077,
				"response": 8.0, "grip": 7.4, "dirt": .89, "suspension": .77, "aero_drag": .41},
			{"shell": "utility", "accent": "#a04037", "lamp": "square", "width": .245, "bars": .74,
				"rake": 27.0, "front": Vector3(90, 90, 19), "rear": Vector3(110, 90, 17), "drum": true},
			"single", Vector3(1.16, .77, .28), Vector4(5.4, 2.8, .47, .60)),
		_entry("honda_crf300l", "Honda CRF300L", "CRF300L", "dirt", "长行程双用途 / 窄车身与高挡泥板", "#b82b37",
			_oem(2025, 5749, HONDA + "dual-sport/crf300l/2025/crf300l", 286, 141.1, 1453, 881, 7.9),
			{"torque": 26.6, "peak": 6500.0, "redline": 10200.0, "limit": 139.0, "inertia": .095,
				"response": 7.45, "grip": 7.8, "dirt": .99, "suspension": .97, "aero_drag": .44},
			{"shell": "enduro", "accent": "#f0eee1", "lamp": "blade", "width": .23, "bars": .82, "rake": 27.5,
				"front": Vector3(80, 100, 21), "rear": Vector3(120, 80, 18), "gold_fork": true},
			"single", Vector3(1.01, .91, .42), Vector4(6.1, 3.7, .47, .66)),
		_entry("honda_rebel500", "Honda Rebel 500 ABS", "Rebel 500", "cruiser", "低座双缸 / 粗胎与圆灯", "#a99b7b",
			_oem(2025, 6799, HONDA + "cruiser/rebel-500/2025/rebel-500-abs", 471, 187.8, 1488, 691, 11.4),
			{"torque": 43.3, "peak": 6000.0, "redline": 8900.0, "limit": 154.0, "inertia": .159,
				"response": 4.75, "grip": 8.3, "dirt": .52, "suspension": .34, "aero_drag": .36},
			{"shell": "bobber", "accent": "#433c35", "lamp": "quad_round", "width": .325, "bars": .76, "rake": 28.0,
				"front": Vector3(130, 90, 16), "rear": Vector3(150, 80, 16)},
			"twin", Vector3(.82, .79, .36), Vector4(6.4, 3.9, .44, .48)),
		_entry("honda_cb750_hornet", "Honda CB750 Hornet", "CB750 Hornet", "street", "紧凑并列双缸 / 锐角进气罩", "#ddd6c7",
			_oem(2025, 7999, HONDA + "standard/cb750-hornet/2025/cb750-hornet", 755, 191.4, 1420, 795, 15.1),
			{"torque": 75.0, "peak": 7250.0, "redline": 10300.0, "limit": 211.0, "inertia": .090,
				"response": 7.65, "grip": 10.0, "dirt": .55, "suspension": .41, "aero_drag": .34},
			{"shell": "shrouds", "accent": "#a7313e", "lamp": "blade", "width": .35, "bars": .77,
				"rake": 25.0, "rear": REAR_TIRES.light, "dual_disc": true},
			"twin", Vector3(1.065, 1.14, .51), Vector4(7.9, 3.5, .51, .55)),
		_entry("honda_xl750_transalp", "Honda XL750 Transalp", "Transalp", "adv", "轻量探险 / 浅色拉力车身", "#e5e1dc",
			_oem(2025, 9999, HONDA + "adventure/transalp/2025/transalp", 755, 210.0, 1562, 856, 16.7),
			{"torque": 75.0, "peak": 7250.0, "redline": 10000.0, "limit": 190.0, "inertia": .122,
				"response": 5.5, "grip": 9.1, "dirt": .90, "suspension": .86, "aero_drag": .44},
			{"shell": "rally", "accent": "#38588d", "lamp": "blade", "width": .35, "bars": .84, "rake": 27.0,
				"screen": .225, "gold_fork": true, "dual_disc": true},
			"twin", Vector3(.945, .95, .43), Vector4(7.4, 3.9, .47, .65)),
		_entry("yamaha_yzf_r3", "Yamaha YZF-R3", "YZF-R3", "sport", "轻量仿赛 / 双眉灯与中央投射灯", "#2f52b9",
			_yamaha(2026, 5499, "26-yzf-r3", 321, 169.2, 1379, 780, 14.0),
			{"torque": 29.5, "peak": 9000.0, "redline": 12500.0, "limit": 177.0, "inertia": .058,
				"response": 7.35, "grip": 9.8, "dirt": .45, "suspension": .38, "aero_drag": .29},
			{"shell": "sport", "accent": "#8caadf", "lamp": "intake", "width": .325, "bars": .65, "rake": 25.0,
				"screen": .115, "front": FRONT_TIRES.light, "rear": Vector3(140, 70, 17)},
			"twin", Vector3(1.24, 1.32, .39), Vector4(7.2, 3.5, .52, .53)),
		_entry("yamaha_mt09", "Yamaha MT-09", "MT-09", "street", "CP3 三缸 / 紧凑投射灯与外露引擎", "#444e5e",
			_yamaha(2026, 10899, "26-mt-09", 890, 192.8, 1430, 826, 14.0),
			{"torque": 93.0, "peak": 7000.0, "redline": 11200.0, "limit": 230.0, "inertia": .087,
				"response": 7.18, "grip": 10.65, "dirt": .47, "suspension": .41, "aero_drag": .36},
			{"shell": "shrouds", "accent": "#39b6ba", "vented_intake": true, "lamp": "mask", "width": .39, "bars": .78,
				"rake": 24.7, "dual_disc": true, "short_pipe": true},
			"triple", Vector3(1.03, 1.10, .56), Vector4(8.4, 3.5, .50, .58)),
		_entry("yamaha_tenere700", "Yamaha Ténéré 700", "Ténéré 700", "adv", "拉力塔与四眼灯 / 21 寸前轮", "#305cc1",
			_yamaha(2026, 10999, "26-tenere-700", 689, 208.2, 1595, 874, 15.9),
			{"torque": 68.0, "peak": 6500.0, "redline": 10000.0, "limit": 181.0, "inertia": .115,
				"response": 5.35, "grip": 8.85, "dirt": .96, "suspension": .96, "aero_drag": .47},
			{"shell": "tower", "accent": "#c8d8e7", "lamp": "quad", "width": .30, "bars": .88,
				"rake": 27.0, "screen": .29, "dual_disc": true},
			"twin", Vector3(.95, .92, .57), Vector4(7.0, 4.1, .46, .67)),
		_entry("yamaha_xsr900", "Yamaha XSR900", "XSR900", "street", "复古圆灯 / 上翘尾座与 CP3 三缸", "#c1a17d",
			_yamaha(2026, 10599, "26-xsr900", 890, 192.8, 1496, 810, 14.0),
			{"torque": 93.0, "peak": 7000.0, "redline": 11000.0, "limit": 224.0, "inertia": .105,
				"response": 6.25, "grip": 10.25, "dirt": .52, "suspension": .46, "aero_drag": .38},
			{"shell": "heritage", "accent": "#5a302c", "lamp": "round", "width": .37, "bars": .79, "rake": 25.0,
				"dual_disc": true, "gold_fork": true, "short_pipe": true},
			"triple", Vector3(.94, 1.02, .38), Vector4(8.0, 3.5, .49, .56)),
		_entry("yamaha_tracer9", "Yamaha Tracer 9", "Tracer 9", "touring", "运动旅行三缸 / 高风挡与侧箱", "#903c3a",
			_yamaha(2026, 12599, "26-tracer-9", 890, 219.1, 1501, 846, 18.9),
			{"torque": 93.0, "peak": 7000.0, "redline": 10900.0, "limit": 219.0, "inertia": .138,
				"response": 5.13, "grip": 9.7, "dirt": .62, "suspension": .60, "aero_drag": .40},
			{"shell": "tour", "accent": "#c6b5a7", "lamp": "mask", "width": .405, "bars": .83, "rake": 24.4,
				"screen": .34, "cases": .26, "dual_disc": true, "short_pipe": true},
			"triple", Vector3(.875, .89, .31), Vector4(8.1, 4.0, .48, .61)),
		_entry("yamaha_tw200", "Yamaha TW200", "TW200", "dirt", "宽胎低座 / 林道低速单缸", "#829283",
			_oem(2026, 4999, YAMAHA + "26-tw200/specs", 196, 126.1, 1326, 790, 6.8, 5),
			{"torque": 15.0, "peak": 5800.0, "redline": 8300.0, "limit": 105.0, "inertia": .107,
				"response": 7.8, "grip": 7.7, "dirt": .97, "suspension": .68, "aero_drag": .42},
			{"shell": "fat_trail", "accent": "#e5d6a8", "lamp": "square", "width": .27, "bars": .75, "rake": 25.8,
				"front": Vector3(130, 80, 18), "rear": Vector3(180, 80, 14), "drum": true},
			"single", Vector3(.86, .71, .25), Vector4(5.1, 2.9, .45, .57)),
		_entry("kawasaki_ninja500", "Kawasaki Ninja 500 ABS", "Ninja 500", "sport", "中段双缸 / 窄腰与双灯", "#384957",
			_kawasaki("2026-ninja-500", 5799, 451, 171.1, 1374, 785, 14.0, Vector4(51.0, 10000, 31.7, 7500)),
			{"torque": 43.0, "peak": 7500.0, "redline": 11500.0, "limit": 191.0, "inertia": .084,
				"response": 6.92, "grip": 9.75, "dirt": .49, "suspension": .36, "aero_drag": .28},
			{"shell": "sport", "accent": "#8892a7", "lamp": "twin", "width": .355, "bars": .68, "rake": 24.5,
				"screen": .175, "front": FRONT_TIRES.light, "rear": Vector3(150, 60, 17)},
			"twin", Vector3(1.12, 1.06, .47), Vector4(7.2, 3.3, .51, .54)),
		_entry("kawasaki_zx4rr", "Kawasaki Ninja ZX-4RR ABS", "ZX-4RR", "sport", "高转小排量四缸 / 短轴距仿赛", "#70a52e",
			_kawasaki("2026-ninja-zx-4rr-abs", 9999, 399, 188.0, 1379, 800, 15.1, Vector4(56.0, 11500, 26.5, 11000)),
			{"torque": 35.9, "peak": 11000.0, "redline": 15400.0, "limit": 201.0, "inertia": .066,
				"response": 7.00, "grip": 10.55, "dirt": .42, "suspension": .25, "aero_drag": .25, "shift_duration": .19},
			{"shell": "supersport", "accent": "#202628", "lamp": "intake", "width": .37, "bars": .65, "rake": 23.5,
				"screen": .15, "rear": REAR_TIRES.light, "dual_disc": true},
			"four", Vector3(1.32, 1.48, .56), Vector4(8.3, 3.3, .53, .54)),
		_entry("kawasaki_z650rs", "Kawasaki Z650RS ABS", "Z650RS", "street", "圆灯复古街车 / 平座与细油箱", "#3f4142",
			_kawasaki("2026-z650rs-abs", 8999, 649, 187.0, 1405, 800, 12.1, Vector4(67.0, 8000, 48.5, 6700)),
			{"torque": 65.8, "peak": 6700.0, "redline": 10000.0, "limit": 198.0, "inertia": .119,
				"response": 6.5, "grip": 9.45, "dirt": .58, "suspension": .43, "aero_drag": .38},
			{"shell": "classic", "accent": "#8c815f", "lamp": "round", "width": .33, "bars": .76, "rake": 24.0,
				"rear": REAR_TIRES.light, "dual_disc": true},
			"twin", Vector3(.975, .85, .29), Vector4(7.65, 3.6, .49, .55)),
		_entry("kawasaki_vulcan_s", "Kawasaki Vulcan S ABS", "Vulcan S", "cruiser", "前伸脚踏 / 长轴低座并列双缸", "#666774",
			_kawasaki("2026-vulcan-s", 8149, 649, 226.0, 1575, 706, 14.0, Vector4(60.0, 7500, 46.5, 6600)),
			{"torque": 63.0, "peak": 6600.0, "redline": 9500.0, "limit": 171.0, "inertia": .195,
				"response": 3.98, "grip": 8.2, "dirt": .49, "suspension": .27, "aero_drag": .40},
			{"shell": "low_rake", "accent": "#aaa5a2", "lamp": "oval", "width": .39, "bars": .81, "rake": 31.0,
				"front": Vector3(120, 70, 18), "rear": REAR_TIRES.light, "short_pipe": true},
			"twin", Vector3(.76, .76, .43), Vector4(6.5, 4.05, .43, .47)),
		_entry("kawasaki_versys650", "Kawasaki Versys 650 LT ABS", "Versys 650 LT", "touring", "铺装旅行取向 / 硬箱与宽风挡", "#2d4e81",
			_kawasaki("2026-versys-650-lt-abs", 10399, 649, 228.1, 1415, 846, 20.8, Vector4(66.0, 8500, 45.0, 7000)),
			{"torque": 61.0, "peak": 7000.0, "redline": 10000.0, "limit": 180.0, "inertia": .160,
				"response": 4.85, "grip": 9.25, "dirt": .67, "suspension": .71, "aero_drag": .46},
			{"shell": "tour", "accent": "#c3c9d0", "lamp": "twin", "width": .435, "bars": .82, "rake": 25.0,
				"screen": .30, "cases": .30, "rear": REAR_TIRES.light, "dual_disc": true},
			"twin", Vector3(.895, .87, .40), Vector4(7.6, 4.0, .47, .63)),
		_entry("suzuki_gsx8r", "Suzuki GSX-8R", "GSX-8R", "sport", "低中转双缸 / 纵列投射灯与半外露车架", "#c65a2f",
			_oem(2026, 9699, SUZUKI + "street/2026/gsx-8r", 776, 205.0, 1465, 810, 14.0),
			{"torque": 78.0, "peak": 6800.0, "redline": 9900.0, "limit": 215.0, "inertia": .122,
				"response": 6.0, "grip": 10.15, "dirt": .46, "suspension": .39, "aero_drag": .27},
			{"shell": "angular", "accent": "#303137", "lamp": "stack", "width": .395, "bars": .70, "rake": 25.0,
				"screen": .135, "dual_disc": true, "short_pipe": true},
			"twin", Vector3(.98, 1.03, .62), Vector4(8.25, 3.6, .51, .56)),
		_entry("suzuki_hayabusa", "Suzuki Hayabusa", "Hayabusa", "sport", "大排量四缸 / 圆润整流罩与双尾管", "#283e83",
			_oem(2026, 19499, SUZUKI + "sportbike/2026/hayabusa", 1340, 264.0, 1480, 800, 20.0),
			{"torque": 150.0, "peak": 7000.0, "redline": 11200.0, "limit": 299.0, "inertia": .166,
				"response": 4.12, "grip": 10.9, "dirt": .37, "suspension": .30, "aero_drag": .22, "shift_duration": .20},
			{"shell": "streamlined", "accent": "#b5bdcd", "lamp": "oval", "width": .47, "bars": .69, "rake": 23.0,
				"screen": .145, "rear": Vector3(190, 50, 17), "dual_disc": true, "dual_pipe": true},
			"four", Vector3(.87, 1.03, .67), Vector4(8.5, 4.0, .51, .53)),
		_entry("suzuki_vstrom800de", "Suzuki V-Strom 800DE", "V-Strom 800DE", "adv", "长前嘴与直列双灯 / 长行程双缸", "#d6ac37",
			_oem(2026, 11799, SUZUKI + "adventure/2026/v-strom-800de", 776, 230.0, 1570, 855, 20.0),
			{"torque": 78.0, "peak": 6800.0, "redline": 9600.0, "limit": 186.0, "inertia": .151,
				"response": 4.65, "grip": 8.95, "dirt": .94, "suspension": .93, "aero_drag": .49},
			{"shell": "beak", "accent": "#2e4f66", "lamp": "stack", "width": .395, "bars": .90, "rake": 28.0,
				"screen": .185, "rear": Vector3(150, 70, 17), "dual_disc": true},
			"twin", Vector3(.90, .90, .54), Vector4(7.5, 4.0, .46, .68)),
		_entry("suzuki_dr_z4sm", "Suzuki DR-Z4SM", "DR-Z4SM", "motard", "公路辐条小轮 / 高泥板与窄座", "#c8ccd3",
			_oem(2026, 8999, SUZUKI + "supermoto/2026/dr-z4sm", 398, 154.0, 1465, 890, 8.7, 5),
			{"torque": 37.0, "peak": 6500.0, "redline": 9900.0, "limit": 153.0, "inertia": .117,
				"response": 8.6, "grip": 9.65, "dirt": .74, "suspension": .95, "aero_drag": .43},
			{"shell": "supermoto", "accent": "#36537b", "lamp": "mask", "width": .24, "bars": .85, "rake": 26.5,
				"rear": Vector3(140, 70, 17), "gold_fork": true},
			"single", Vector3(.925, .98, .57), Vector4(7.5, 3.65, .48, .65)),
	]
	for bike: Dictionary in bikes:
		bike.mass = float(bike.specs.wet_mass_kg) + rider_mass
		if bike.id == "yamaha_tw200":
			bike.msrp_url = YAMAHA + "2026-motorcycles"
	return bikes

static func _oem(year: int, msrp: int, source: String, cc: int, wet_kg: float, wheelbase_mm: int,
		seat_mm: int, tank_l: float, gears: int = 6) -> Dictionary:
	return {
		"model_year": year, "market": "US", "price_usd": msrp, "source_url": source,
		"displacement_cc": cc, "wet_mass_kg": wet_kg, "wheelbase_mm": wheelbase_mm,
		"seat_height_mm": seat_mm, "tank_l": tank_l, "transmission": "%d-speed manual" % gears,
	}

static func _yamaha(year: int, msrp: int, slug: String, cc: int, wet_kg: float, wheelbase_mm: int,
		seat_mm: int, tank_l: float, gears: int = 6) -> Dictionary:
	var spec := _oem(year, msrp, YAMAHA + slug + "/specs", cc, wet_kg, wheelbase_mm, seat_mm, tank_l, gears)
	spec.msrp_url = YAMAHA + slug
	return spec

static func _kawasaki(slug: String, msrp: int, cc: int, wet_kg: float, wheelbase_mm: int,
		seat_mm: int, tank_l: float, output: Vector4) -> Dictionary:
	var spec := _oem(2026, msrp, KAWASAKI + slug, cc, wet_kg, wheelbase_mm, seat_mm, tank_l)
	spec.merge({"power_kw": output.x * .7457, "power_rpm": roundi(output.y),
		"torque_nm": output.z * 1.355818, "torque_rpm": roundi(output.w)})
	return spec

static func _entry(id: String, title: String, short_name: String, kind: String, detail: String, paint: String,
		specs: Dictionary, tune: Dictionary, visual: Dictionary, family: String, audio: Vector3,
		chassis: Vector4) -> Dictionary:
	# Audio fields are pitch, shift in blend RPM, and rev layer presence.
	var profile := tune.duplicate()
	var terrain := kind in ["adv", "dirt"]
	visual.front = visual.get("front", FRONT_TIRES.adv if terrain else FRONT_TIRES.road)
	visual.rear = visual.get("rear", REAR_TIRES.adv if terrain else REAR_TIRES.road)
	var seat := float(specs.seat_height_mm) * .001
	var rear_radius := tire_radius(visual.rear)
	var top_gear := float(profile.limit) / 3.6 * 1.075
	profile.merge({
		"id": id, "model": id, "asset_id": kind, "name": title, "short_name": short_name, "kind": kind,
		"detail": detail, "color": paint, "factory_color": paint, "specs": specs, "visual": visual,
		"price_usd": specs.price_usd, "price_model_year": specs.model_year,
		"msrp_url": specs.get("msrp_url", specs.source_url),
		"wheelbase": float(specs.wheelbase_mm) * .001, "rolling_radius": rear_radius * .98,
		"rider_drop": .84 - seat, "eye_height": seat + (.57 if kind == "sport" else .67),
		"sound": family, "pitch": audio.x, "audio_character": Vector2(audio.y, audio.z),
		"chassis": {"front_brake": chassis.x, "rear_brake": chassis.y,
			"front_weight": chassis.z, "cg_height": chassis.w},
		"final": float(profile.redline) * TAU / 60.0 * rear_radius * .98 / top_gear,
		"shift_duration": .24,
	})
	# These are game ratios. The shared shifter has six forward positions.
	var first := 2.8 if kind == "sport" else (3.55 if kind == "dirt" else 3.12)
	profile.ratios = [0.0, first, lerpf(first, 1.0, .38), lerpf(first, 1.0, .62),
		lerpf(first, 1.0, .79), lerpf(first, 1.0, .91), 1.0]
	var peak: float = profile.peak
	var torque: float = profile.torque
	var bottom := .33 if family == "four" else (.62 if family == "single" or kind == "cruiser" else .48)
	var curve: Array[Vector2] = [Vector2(1400.0, torque * bottom),
		Vector2(peak * .61, torque * lerpf(bottom, 1.0, .74)), Vector2(peak, torque)]
	var at_redline := torque * .75
	if specs.has("power_kw") and float(specs.power_rpm) > peak:
		var power_rpm := float(specs.power_rpm)
		var torque_at_power := float(specs.power_kw) * 9549.3 / power_rpm
		curve.append(Vector2(power_rpm, torque_at_power))
		at_redline = minf(at_redline, torque_at_power * (2.0 - float(profile.redline) / power_rpm))
	curve.append(Vector2(profile.redline, at_redline))
	profile.torque_curve = curve
	return profile

static func tire_radius(size: Vector3) -> float:
	# Width (mm), aspect (%), and wheel diameter (in).
	return size.z * .0127 + size.x * size.y * .00001
