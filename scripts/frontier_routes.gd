extends RefCounted

const LEGACY_EAST := 8064.0
const LEGACY_HALF_DEPTH := 1152.0
const ALPINE_PEAKS := [
	[Vector2(8320, -1425), Vector2(185, 240), 89.0, -.33],
	[Vector2(8780, -1560), Vector2(185, 185), 113.0, .21],
	[Vector2(9050, -1485), Vector2(255, 221), 116.0, -.42],
	[Vector2(9195, -1585), Vector2(160, 167), 123.0, .27],
	[Vector2(9460, -1400), Vector2(180, 175), 91.0, .57],
	[Vector2(8900, -1050), Vector2(152, 136), 82.0, -.31],
]
const CANYON_MESAS := [
	[Vector2(8240, 1510), Vector2(170, 148), 77.0, -.14],
	[Vector2(8580, 1555), Vector2(185, 118), 88.0, .41],
	[Vector2(9040, 1510), Vector2(203, 121), 73.0, -.38],
	[Vector2(9720, 1485), Vector2(270, 175), 101.0, .13],
	[Vector2(10110, 1260), Vector2(208, 173), 77.0, -.33],
	[Vector2(8200, 910), Vector2(210, 168), 51.0, .27],
]

static func connect_frontier(routes: RefCounted) -> void:
	var nodes := {
		"snow_approach": Vector3(8245, 64, -595),
		"cape_north": Vector3(10380, 65, -840),
		"cape_east": Vector3(10590, 30, -220),
		"cape_south": Vector3(10475, 36, 230),
		"ironwood_straight": Vector3(7350, 84, 690),
		"ironwood_escarpment": Vector3(8300, 73.34, 690),
		"canyon_interchange": Vector3(9230, 58, 690),
		"canyon_east": Vector3(10560, 54, 690),
		"canyon_south": Vector3(9450, 85, 1590),
		"redrock_rim": Vector3(8860, 92, 1715),
	}
	for id: String in nodes:
		routes._node(id, nodes[id])
	routes._link("us86_snow_viaduct", "US 86 · Snowcrest Viaduct", "us_route",
		"liberty_heights_j0_4", "snow_approach", [
			Vector3(7835, 52, -497), Vector3(7990, 55, -520), Vector3(8160, 64, -563),
			Vector3(8209, 64, -580),
		], 1, true)
	routes._link("us86_cloud_switchbacks", "US 86 · Cloudridge Switchbacks", "us_route",
		"snow_approach", "snowcrest_pass_j2_0", [
			Vector3(8290, 67, -680), Vector3(8410, 74, -766), Vector3(8600, 84, -792),
			Vector3(8750, 91, -790), Vector3(8810, 96, -855), Vector3(8730, 102, -915),
			Vector3(8520, 112, -927), Vector3(8340, 118, -950), Vector3(8260, 121, -1030),
			Vector3(8265, 125, -1145), Vector3(8310, 128, -1236),
		], 1)
	routes._link("us86_snow_ridge", "US 86 · Snowcrest Skyway", "us_route",
		"snowcrest_pass_j0_2", "cape_north", [
			Vector3(8560, 128, -1505), Vector3(8540, 139, -1655), Vector3(8640, 151, -1765),
			Vector3(8870, 162, -1788), Vector3(9100, 170, -1740), Vector3(9290, 166, -1640),
			Vector3(9470, 150, -1560), Vector3(9650, 138, -1470), Vector3(9820, 119, -1390),
			Vector3(10030, 103, -1300), Vector3(10255, 82, -1140), Vector3(10360, 70, -970),
		], 1)
	routes._link("us91_snow_to_emerald", "US 91 · Timberline Descent", "us_route",
		"snowcrest_pass_j2_4", "emerald_bay_j0_2", [
			Vector3(8880, 128, -1236), Vector3(9070, 119, -1185), Vector3(9240, 104, -1080),
			Vector3(9360, 91, -975), Vector3(9480, 75, -870), Vector3(9560, 61, -750),
			Vector3(9600, 44, -605), Vector3(9615, 28, -456), Vector3(9620, 22, -366),
		], 1)
	routes._link("i86_emerald_bridge", "I-86 · Emerald Bay Bridge", "interstate",
		"liberty_heights_j2_4", "emerald_bay_j1_0", [
			Vector3(7845, 52, -321), Vector3(8065, 49, -311), Vector3(8375, 37, -270),
			Vector3(8725, 28, -231), Vector3(9080, 24, -224), Vector3(9345, 22, -224),
		], 2, true)
	routes._link("us101_cape_north", "US 101 · North Cape Road", "us_route",
		"cape_north", "cape_east", [
			Vector3(10440, 60, -734), Vector3(10545, 53, -613), Vector3(10595, 45, -455),
			Vector3(10590, 31, -316), Vector3(10590, 30, -268),
		], 1)
	routes._link("us101_cape_south", "US 101 · White Sands Coast", "us_route",
		"cape_east", "cape_south", [
			Vector3(10590, 27, -90), Vector3(10568, 28, 49), Vector3(10532, 33, 142),
			Vector3(10500, 36, 194),
		], 1)
	routes._link("us101_emerald_access", "US 101 · Emerald Waterfront", "us_route",
		"emerald_bay_j1_4", "cape_east", [
			Vector3(9910, 22, -224), Vector3(10070, 25, -255), Vector3(10290, 28, -265),
			Vector3(10490, 30, -230),
		], 1)
	routes._link("us101_to_redrock", "US 101 · East Cape Panorama", "us_route",
		"cape_south", "canyon_east", [
			Vector3(10405, 38, 303), Vector3(10370, 43, 410), Vector3(10425, 49, 528),
			Vector3(10510, 53, 600),
		], 1)
	routes._link("us91_emerald_to_rim", "US 91 · Bay to Mesa", "us_route",
		"emerald_bay_j3_2", "canyon_interchange", [
			Vector3(9620, 22, 34), Vector3(9605, 23, 165), Vector3(9510, 29, 330),
			Vector3(9400, 43, 490), Vector3(9300, 53, 572), Vector3(9248, 58, 635),
		], 1)
	routes._link("us91_canyon_access", "US 91 · Crimson Canyon Approach", "us_route",
		"canyon_interchange", "redrock_canyon_j0_2", [
			Vector3(9200, 56, 763), Vector3(9060, 51, 840), Vector3(8830, 48, 885),
			Vector3(8700, 46, 961), Vector3(8620, 46, 1035),
		], 1)
	routes._link("i61_ironwood_access", "I-61 · Ironwood Rise", "interstate",
		"ironwood_j3_2", "ironwood_straight", [
			Vector3(6816, 31, 590), Vector3(6810, 38, 685), Vector3(6810, 45, 770),
			Vector3(6880, 54, 860), Vector3(7000, 65, 899), Vector3(7125, 76, 871),
			Vector3(7220, 82, 799), Vector3(7293, 84, 711), Vector3(7334, 84, 690),
		], 2, true)
	routes._link("i61_ironwood_viaduct", "I-61 · Canyon Expressway", "interstate",
		"ironwood_straight", "ironwood_escarpment", [], 2, true)
	routes._link("i61_canyon_west", "I-61 · Canyon Expressway", "interstate",
		"ironwood_escarpment", "canyon_interchange", [], 2)
	routes._link("i61_canyon_east", "I-61 · Canyon Expressway", "interstate",
		"canyon_interchange", "canyon_east", [], 2)
	routes._link("us61_canyon_far_rim", "US 61 · Canyon Rim Drive", "us_route",
		"canyon_east", "canyon_south", [
			Vector3(10604, 59, 880), Vector3(10570, 69, 1100), Vector3(10480, 80, 1310),
			Vector3(10355, 92, 1530), Vector3(10160, 98, 1690), Vector3(9900, 93, 1740),
			Vector3(9640, 91, 1710),
		], 1)
	routes._link("us61_redrock_east", "US 61 · Painted Canyon", "us_route",
		"canyon_south", "redrock_canyon_j3_4", [
			Vector3(9401, 85, 1538), Vector3(9315, 73, 1440), Vector3(9190, 60, 1340),
			Vector3(9000, 50, 1330),
			Vector3(8875, 46, 1352),
		], 1)
	routes._link("us61_redrock_west", "US 61 · Painted Desert Loop", "us_route",
		"redrock_canyon_j2_0", "redrock_rim", [
			Vector3(8290, 46, 1264), Vector3(8130, 43, 1300), Vector3(7940, 34, 1370),
			Vector3(7830, 29, 1510), Vector3(7950, 36, 1665), Vector3(8200, 56, 1725),
			Vector3(8510, 76, 1750),
		], 1)
	routes._link("us61_redrock_rim", "US 61 · Crimson Rim", "us_route",
		"redrock_rim", "canyon_south", [
			Vector3(9160, 90, 1700), Vector3(9320, 88, 1675),
		], 1)

static func legacy_edge(at: Vector2) -> float:
	return maxf(at.x - LEGACY_EAST, absf(at.y) - LEGACY_HALF_DEPTH)

static func height(at: Vector2) -> float:
	var west := 8185.0 - 485.0 * smoothstep(1040.0, 1400.0, absf(at.y))
	var east := 10716.0 + 39.0 * sin(at.y * .005)
	var north := -1874.0 + 28.0 * sin(at.x * .008)
	var south := 1845.0 + 23.0 * cos(at.x * .006)
	var coast := minf(minf(at.x - west, east - at.x), minf(at.y - north, south - at.y))
	var bay := ((at - Vector2(8540, -235)) / Vector2(657, 380)).length()
	coast = minf(coast, (bay - 1.0) * 380.0)
	if coast < -25.0:
		return -10.0
	var grain := sin(at.x * .021 + at.y * .018) * cos(at.y * .029) * 3.3
	var snow := 75.0 * exp(-((at - Vector2(8790, -1420)) / Vector2(820, 690)).length_squared())
	var canyon := 32.0 * exp(-((at - Vector2(9340, 1530)) / Vector2(1050, 460)).length_squared())
	var relief := _relief(at, ALPINE_PEAKS, false) + _relief(at, CANYON_MESAS, true)
	return lerpf(-10.0, 21.0 + snow + canyon + relief + grain, smoothstep(-25.0, 85.0, coast))

static func _relief(at: Vector2, features: Array, terraces: bool) -> float:
	var height := 0.0
	for feature: Array in features:
		var offset: Vector2 = (at - Vector2(feature[0])).rotated(-float(feature[3])) / Vector2(feature[1])
		var shape := maxf(0.0, 1.0 - offset.length_squared())
		var crest := shape * shape
		if terraces:
			crest = .26 * crest + .24 * smoothstep(.2, .42, shape) + .50 * smoothstep(.49, .77, shape)
		height += float(feature[2]) * crest
	return height
