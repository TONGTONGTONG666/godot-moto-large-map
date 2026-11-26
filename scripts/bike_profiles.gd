extends RefCounted

const RIDER_MASS_KG := 75.0
const Catalog = preload("res://scripts/bike_catalog.gd")
const ORIGINAL_ROAD_TESTS := {
	"street": {"zero_to_100_s": 7.04, "brake_100_to_0_m": 40.5, "loose_brake_100_to_0_m": 48.8},
	"sport": {"zero_to_100_s": 4.48, "brake_100_to_0_m": 36.7, "loose_brake_100_to_0_m": 54.0},
	"adv": {"zero_to_100_s": 5.73, "brake_100_to_0_m": 44.4, "loose_brake_100_to_0_m": 44.3},
	"dirt": {"zero_to_100_s": 7.91, "brake_100_to_0_m": 47.0, "loose_brake_100_to_0_m": 40.4},
	"city": {"zero_to_100_s": 11.76, "brake_100_to_0_m": 41.7, "loose_brake_100_to_0_m": 47.1},
	"touring": {"zero_to_100_s": 5.06, "brake_100_to_0_m": 41.0, "loose_brake_100_to_0_m": 48.1},
	"motard": {"zero_to_100_s": 5.47, "brake_100_to_0_m": 38.3, "loose_brake_100_to_0_m": 44.9},
	"cruiser": {"zero_to_100_s": 5.86, "brake_100_to_0_m": 46.9, "loose_brake_100_to_0_m": 51.9},
}

const ORIGINAL: Array[Dictionary] = [
	{"name": "STREET 650 · 街车", "kind": "street", "detail": "均衡双缸 / 轻快转向", "color": "#ef8651", "mass": 235.0, "torque": 65.0, "peak": 7200.0, "redline": 10500.0, "final": 4.68, "inertia": 0.19, "limit": 205.0, "response": 6.5, "wheelbase": 1.43, "grip": 9.0, "dirt": 0.60, "suspension": 0.35, "sound": "twin", "pitch": 1.0},
	{"name": "APEX 1000 · 仿赛", "kind": "sport", "detail": "高速四缸 / 长挡位", "color": "#d64c50", "mass": 265.0, "torque": 112.0, "peak": 10000.0, "redline": 13500.0, "final": 3.85, "inertia": 0.21, "limit": 290.0, "response": 4.5, "wheelbase": 1.45, "grip": 10.3, "dirt": 0.42, "suspension": 0.20, "sound": "four", "pitch": 1.12},
	{"name": "ROAM 900 · ADV", "kind": "adv", "detail": "低扭双缸 / 长途与土路", "color": "#e5d8aa", "mass": 285.0, "torque": 90.0, "peak": 6200.0, "redline": 9500.0, "final": 4.9, "inertia": 0.23, "limit": 195.0, "response": 4.4, "wheelbase": 1.56, "grip": 8.2, "dirt": 0.85, "suspension": 0.75, "sound": "twin", "pitch": 0.88},
	{"name": "TRAIL 450 · 越野", "kind": "dirt", "detail": "轻量单缸 / 山路通过", "color": "#56b6b2", "mass": 190.0, "torque": 46.0, "peak": 6400.0, "redline": 10000.0, "final": 5.8, "inertia": 0.14, "limit": 145.0, "response": 7.2, "wheelbase": 1.48, "grip": 7.5, "dirt": 1.0, "suspension": 1.0, "sound": "single", "pitch": 1.0},
	{"name": "CITY 300 · 轻街", "kind": "city", "detail": "低速温和 / 窄弯好转向", "color": "#287f78", "mass": 186.0, "torque": 33.0, "peak": 6700.0, "redline": 10500.0, "final": 5.35, "inertia": 0.12, "limit": 151.0, "response": 7.9, "wheelbase": 1.37, "grip": 8.6, "dirt": 0.62, "suspension": 0.46, "sound": "twin", "pitch": 1.17, "ratios": [0.0, 2.95, 2.13, 1.68, 1.37, 1.17, 1.01], "eye_height": 1.48, "rider_drop": .032},
	{"name": "VISTA 1200 · 巡旅", "kind": "touring", "detail": "宽挡巡航 / 平稳压弯", "color": "#304f72", "mass": 327.0, "torque": 116.0, "peak": 5600.0, "redline": 9000.0, "final": 4.18, "inertia": 0.28, "limit": 228.0, "response": 3.6, "wheelbase": 1.57, "grip": 9.0, "dirt": 0.69, "suspension": 0.70, "sound": "twin", "pitch": 0.78, "tire_radius": .345, "ratios": [0.0, 2.65, 1.86, 1.47, 1.24, 1.05, .89], "eye_height": 1.66, "rider_drop": -.06},
	{"name": "MOTARD 690 · 滑胎", "kind": "motard", "detail": "中段爆发 / 短弯换向", "color": "#7c4e9c", "mass": 206.0, "torque": 68.0, "peak": 6600.0, "redline": 10200.0, "final": 5.1, "inertia": 0.15, "limit": 177.0, "response": 8.5, "wheelbase": 1.48, "grip": 9.5, "dirt": 0.76, "suspension": 0.88, "sound": "single", "pitch": 0.89, "ratios": [0.0, 2.82, 2.08, 1.65, 1.35, 1.18, 1.03], "eye_height": 1.57, "rider_drop": -.025},
	{"name": "QUAY 1100 · 巡航", "kind": "cruiser", "detail": "低转推力 / 长轴低坐姿", "color": "#722e39", "mass": 306.0, "torque": 104.0, "peak": 4300.0, "redline": 7600.0, "final": 4.24, "inertia": 0.31, "limit": 188.0, "response": 3.25, "wheelbase": 1.61, "grip": 7.8, "dirt": 0.53, "suspension": 0.39, "sound": "twin", "pitch": 0.66, "ratios": [0.0, 2.56, 1.81, 1.41, 1.16, 1.00, .87], "eye_height": 1.36, "rider_drop": .174},
	{
		"id": "bmw_s1000rr", "model": "bmw_s1000rr", "kind": "sport", "asset_id": "sport",
		"price_usd": 18995, "price_model_year": 2025,
		"msrp_url": "https://www.press.bmwgroup.com/usa/article/detail/T0446330EN_US/bmw-motorrad-usa-2025-model-year-update?language=en_US",
		"name": "BMW S 1000 RR", "detail": "高转直列四缸 / 公路仿赛", "color": "#b6c9db",
		"mass": 197.0 + RIDER_MASS_KG, "torque": 113.0, "peak": 11000.0,
		"redline": 15100.0, "final": 1.652 * 2.706, "inertia": .09, "limit": 303.0,
		"ratios": [0.0, 2.647, 2.091, 1.727, 1.500, 1.360, 1.261],
		"torque_curve": [
			Vector2(1400.0, 45.0), Vector2(3400.0, 71.0), Vector2(5700.0, 98.0),
			Vector2(8500.0, 105.0), Vector2(11000.0, 113.0), Vector2(13750.0, 106.95),
			Vector2(15100.0, 93.0),
		],
		"rolling_radius": .315, "aero_drag": .24, "shift_duration": .18,
		"response": 5.1, "wheelbase": 1.456, "grip": 11.35, "dirt": .38, "suspension": .20,
		"sound": "four", "pitch": 1.13,
		"chassis": {"front_brake": 8.6, "rear_brake": 3.3, "front_weight": .52, "cg_height": .54},
		"specs": {
			"model_year": 2025, "market": "India", "displacement_cc": 999,
			"power_kw": 154.0, "power_rpm": 13750, "torque_nm": 113.0, "torque_rpm": 11000,
			"wet_mass_kg": 197.0, "wheelbase_mm": 1456, "seat_height_mm": 832, "tank_l": 16.5,
			"transmission": "6-speed manual",
			"source_url": "https://www.press.bmwgroup.com/india/article/attachment/T0447561EN/626917",
		},
		"road_test": {"zero_to_100_s": 3.63, "brake_100_to_0_m": 36.8, "loose_brake_100_to_0_m": 56.7},
	},
	{
		"id": "yamaha_mt07", "model": "yamaha_mt07", "kind": "street", "asset_id": "street",
		"price_usd": 8599, "price_model_year": 2025, "msrp_url": "https://www.yamahamotorsports.com/models/25-mt-07",
		"name": "Yamaha MT-07", "detail": "CP2 双缸 / 轻量街车", "color": "#445bdc",
		"mass": 183.0 + RIDER_MASS_KG, "torque": 68.0, "peak": 6500.0,
		"redline": 10000.0, "final": 1.925 * 2.6875, "inertia": .07, "limit": 210.0,
		"ratios": [0.0, 2.846, 2.125, 1.632, 1.300, 1.091, .964],
		"torque_curve": [
			Vector2(1400.0, 40.0), Vector2(3500.0, 60.0), Vector2(6500.0, 68.0),
			Vector2(8750.0, 58.93), Vector2(10000.0, 47.0),
		],
		"rolling_radius": .307, "aero_drag": .29, "shift_duration": .23,
		"response": 7.7, "wheelbase": 1.395, "grip": 10.1, "dirt": .57, "suspension": .39,
		"sound": "twin", "pitch": 1.04,
		"chassis": {"front_brake": 7.9, "rear_brake": 3.8, "front_weight": .49, "cg_height": .58},
		"specs": {
			"model_year": 2025, "market": "Europe", "displacement_cc": 689,
			"power_kw": 54.0, "power_rpm": 8750, "torque_nm": 68.0, "torque_rpm": 6500,
			"wet_mass_kg": 183.0, "wheelbase_mm": 1395, "seat_height_mm": 805, "tank_l": 14.0,
			"transmission": "6-speed manual",
			"source_url": "https://cdn2.yamaha-motor.eu/prod/product-assets/2025/MT07A/Factsheets/2025-MT07A_en.pdf",
		},
		"road_test": {"zero_to_100_s": 4.32, "brake_100_to_0_m": 39.8, "loose_brake_100_to_0_m": 50.7},
	},
	{
		"id": "honda_crf1100l", "model": "honda_crf1100l", "kind": "adv", "asset_id": "adv",
		"price_usd": 14799, "price_model_year": 2025,
		"msrp_url": "https://powersports.honda.com/motorcycle/adventure/africa-twin/2025/africa-twin",
		"name": "Honda Africa Twin CRF1100L", "detail": "手动挡双缸 / 长行程探险", "color": "#d13e41",
		"mass": 231.0 + RIDER_MASS_KG, "torque": 112.0, "peak": 5500.0,
		"redline": 8500.0, "final": 1.717 * 2.625, "inertia": .15, "limit": 205.0,
		"ratios": [0.0, 2.866, 1.888, 1.480, 1.230, 1.064, .972],
		"torque_curve": [
			Vector2(1400.0, 70.0), Vector2(3000.0, 95.0), Vector2(5500.0, 112.0),
			Vector2(7500.0, 95.49), Vector2(8500.0, 74.0),
		],
		"rolling_radius": .330, "aero_drag": .47, "shift_duration": .24,
		"response": 4.2, "wheelbase": 1.575, "grip": 9.35, "dirt": .94, "suspension": .89,
		"eye_height": 1.62, "sound": "twin", "pitch": .86,
		"chassis": {"front_brake": 7.4, "rear_brake": 4.0, "front_weight": .46, "cg_height": .66},
		"specs": {
			"model_year": 2025, "market": "Europe", "displacement_cc": 1084,
			"power_kw": 75.0, "power_rpm": 7500, "torque_nm": 112.0, "torque_rpm": 5500,
			"wet_mass_kg": 231.0, "wheelbase_mm": 1575, "seat_height_mm": 870, "seat_height_low_mm": 850,
			"tank_l": 18.8, "transmission": "6-speed manual",
			"source_url": "https://hondanews.eu/eu/en/motorcycles/media/pressreleases/483984/25ym-honda-crf1100l-africa-twin",
		},
		"road_test": {"zero_to_100_s": 4.61, "brake_100_to_0_m": 40.8, "loose_brake_100_to_0_m": 42.3},
	},
]

static var ALL: Array[Dictionary] = _catalog()

static func _catalog() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for original: Dictionary in ORIGINAL:
		var profile := original.duplicate(true)
		profile.id = profile.get("id", profile.kind)
		profile.price_usd = profile.get("price_usd", 0)
		result.append(profile)
	result.append_array(Catalog.build(RIDER_MASS_KG))
	return result

static func by_id(id: String) -> Dictionary:
	for profile: Dictionary in ALL:
		if profile.id == id:
			return profile
	return {}

static func road_test_for(profile: Dictionary) -> Dictionary:
	return profile.get("road_test", ORIGINAL_ROAD_TESTS.get(profile.get("id", profile.get("kind", "")), {}))
