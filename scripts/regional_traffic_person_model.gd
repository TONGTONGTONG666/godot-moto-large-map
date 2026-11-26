extends RefCounted
## Wardrobe meshes share a bind pose. The traffic controller supplies the foot placement.

enum { PELVIS, CHEST, HEAD, LEFT_HIP, LEFT_KNEE, LEFT_FOOT, RIGHT_HIP, RIGHT_KNEE, RIGHT_FOOT,
	LEFT_SHOULDER, LEFT_ELBOW, RIGHT_SHOULDER, RIGHT_ELBOW }

const HIP_HEIGHT := .878
const THIGH := .420
const SHIN := .392
const SHOULDER_HEIGHT := 1.323
const UPPER_ARM := .249
const BONES := [
	[&"Pelvis", -1, Vector3(0, HIP_HEIGHT, 0)],
	[&"Chest", PELVIS, Vector3(0, 1.064, 0)],
	[&"Head", CHEST, Vector3(0, 1.463, 0)],
	[&"LeftHip", PELVIS, Vector3(-.090, HIP_HEIGHT, 0)],
	[&"LeftKnee", LEFT_HIP, Vector3(-.090, HIP_HEIGHT - THIGH, 0)],
	[&"LeftFoot", LEFT_KNEE, Vector3(-.090, HIP_HEIGHT - THIGH - SHIN, 0)],
	[&"RightHip", PELVIS, Vector3(.090, HIP_HEIGHT, 0)],
	[&"RightKnee", RIGHT_HIP, Vector3(.090, HIP_HEIGHT - THIGH, 0)],
	[&"RightFoot", RIGHT_KNEE, Vector3(.090, HIP_HEIGHT - THIGH - SHIN, 0)],
	[&"LeftShoulder", CHEST, Vector3(-.194, SHOULDER_HEIGHT, 0)],
	[&"LeftElbow", LEFT_SHOULDER, Vector3(-.194, SHOULDER_HEIGHT - UPPER_ARM, 0)],
	[&"RightShoulder", CHEST, Vector3(.194, SHOULDER_HEIGHT, 0)],
	[&"RightElbow", RIGHT_SHOULDER, Vector3(.194, SHOULDER_HEIGHT - UPPER_ARM, 0)],
]
const JACKETS := ["#726555", "#54666b", "#78645c", "#5a6051", "#5a6267", "#6a6158", "#55615a", "#6a6761"]
const TROUSERS := ["#495663", "#4e4c45", "#42474e", "#666359", "#434744", "#545b60"]
const COMPLEXIONS := ["#ba8d73", "#875f4d", "#cba082", "#996d55", "#a97c64"]
const HAIR := ["#3e352e", "#322b27", "#54473a", "#39332e", "#6c6254"]
const FACE := [
	Vector4(1.470, .029, .044, -.013), Vector4(1.482, .049, .055, -.017),
	Vector4(1.503, .065, .070, -.009), Vector4(1.524, .075, .076, -.005),
	Vector4(1.544, .083, .083, .002), Vector4(1.560, .086, .086, .005),
	Vector4(1.576, .086, .085, .007), Vector4(1.594, .083, .088, .009),
	Vector4(1.623, .081, .085, .011), Vector4(1.654, .071, .074, .013),
	Vector4(1.677, .051, .055, .012), Vector4(1.692, .020, .023, .010),
]

class SewnMesh:
	var surface := SurfaceTool.new()

	func _init() -> void:
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)

	func point(at: Vector3, normal: Vector3, tint: Color, upper: int, lower: int, blend: float) -> void:
		surface.set_normal(normal)
		surface.set_color(tint.srgb_to_linear())
		surface.set_bones(PackedInt32Array([upper, lower, 0, 0]))
		surface.set_weights(PackedFloat32Array([blend, 1.0 - blend, 0, 0]))
		surface.add_vertex(at)

	func triangle(a: Vector3, b: Vector3, c: Vector3, outward: Vector3, tint: Color, bone: int) -> void:
		var normal := (c - a).cross(b - a).normalized()
		var flipped := normal.dot(outward) < 0
		point(a, outward, tint, bone, bone, 1.0)
		point(c if flipped else b, outward, tint, bone, bone, 1.0)
		point(b if flipped else c, outward, tint, bone, bone, 1.0)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3, tint: Color, bone: int) -> void:
		triangle(a, b, c, outward, tint, bone)
		triangle(a, c, d, outward, tint, bone)

	func tube(rings: Array[Vector4], x: float, tint: Color, upper: int, lower: int,
			blend_at: Vector2, sides := 12, hem := Color.WHITE, hem_bands := 0, face := false,
			shoulder_shift := 0.0) -> void:
		var vertices := PackedVector3Array()
		var normals := PackedVector3Array()
		var blend_from := lerpf(rings.front().x, rings.back().x, .63)
		for ring: Vector4 in rings:
			var center := x + shoulder_shift * smoothstep(blend_from, rings.back().x, ring.x)
			for side in range(sides):
				var angle := side * TAU / sides
				var z := ring.w + ring.z * cos(angle)
				if face:
					z -= _nose(ring.x, angle)
				vertices.append(Vector3(center + ring.y * sin(angle), ring.x, z))
		var last := vertices.size() - sides
		for i in range(vertices.size()):
			var offset := i % sides
			var start := i - offset
			var before := vertices[start + posmod(offset - 1, sides)]
			var after := vertices[start + (offset + 1) % sides]
			var low := vertices[maxi(offset, i - sides)]
			var high := vertices[mini(last + offset, i + sides)]
			normals.append((after - before).cross(high - low).normalized())
		for band in range(rings.size() - 1):
			var material_color := hem if band < hem_bands else tint
			var low := band * sides
			var high := low + sides
			for side in range(sides):
				var next := (side + 1) % sides
				for i: int in [low + side, high + side, low + next, low + next, high + side, high + next]:
					var at := vertices[i]
					var grain := .034 + sin(at.y * 47.0 + side * .91) * .020
					var color := material_color.darkened(grain)
					var weight := smoothstep(blend_at.x, blend_at.y, at.y) if upper != lower else 1.0
					point(at, normals[i], color, upper, lower, weight)
		for end in [0, rings.size() - 1]:
			var ring := rings[end]
			var normal := Vector3.DOWN if end == 0 else Vector3.UP
			var tint_at := hem if end == 0 and hem_bands > 0 else tint
			var weight := smoothstep(blend_at.x, blend_at.y, ring.x) if upper != lower else 1.0
			var center := x if end == 0 else x + shoulder_shift
			for side in range(sides):
				var next := (side + 1) % sides
				point(Vector3(center, ring.x, ring.w), normal, tint_at, upper, lower, weight)
				point(vertices[end * sides + (side if end == 0 else next)], normal, tint_at, upper, lower, weight)
				point(vertices[end * sides + (next if end == 0 else side)], normal, tint_at, upper, lower, weight)

	func bake(finish: Material) -> ArrayMesh:
		surface.set_material(finish)
		surface.index()
		return surface.commit()

	static func _nose(y: float, angle: float) -> float:
		var bridge := maxf(0.0, 1.0 - absf(y - 1.550) / .037)
		var forward := maxf(0.0, -cos(angle))
		return .024 * bridge * pow(forward, 42.0)

var mesh: ArrayMesh
var _work := SewnMesh.new()
var _style: int
var _coat: Color
var _trousers: Color
var _skin: Color
var _hair: Color
var _width: float
var _head_height: float
var _head_width: float

func _init(index: int, finish: Material) -> void:
	_style = index % 4
	var variation := floori(index / 4.0)
	_coat = Color(JACKETS[index % JACKETS.size()])
	_trousers = Color(TROUSERS[(index + variation) % TROUSERS.size()])
	_skin = Color(COMPLEXIONS[(index + variation * 2) % COMPLEXIONS.size()])
	_hair = Color(HAIR[(index * 3 + variation) % HAIR.size()])
	_width = [1.03, .97, .91, 1.08][(index + variation) % 4]
	_head_height = [.009, -.012, -.019, .019][(index + variation) % 4]
	_head_width = [1.02, .97, .92, 1.07][(index + variation) % 4]
	_body()
	_face()
	_arms()
	_legs()
	mesh = _work.bake(finish)
	_work = null

static func skeleton() -> Skeleton3D:
	var rig := Skeleton3D.new()
	rig.name = "WalkerSkeleton"
	for i in range(BONES.size()):
		var spec: Array = BONES[i]
		var parent: int = spec[1]
		var origin: Vector3 = spec[2]
		rig.add_bone(spec[0])
		if parent >= 0:
			rig.set_bone_parent(i, parent)
			origin -= Vector3(BONES[parent][2])
		rig.set_bone_rest(i, Transform3D(Basis.IDENTITY, origin))
	rig.reset_bone_poses()
	return rig

func _body() -> void:
	_work.tube([
		Vector4(.809, .122, .077, .008), Vector4(.850, .151, .095, .012),
		Vector4(.903, .161, .111, .005), Vector4(.960, .151, .101, .003),
	], 0, _trousers, PELVIS, PELVIS, Vector2.ZERO)
	var jacket_hem := [.906, .914, .925, .886][_style] as float
	var lining := _coat.darkened(.20)
	var shirt: Array[Vector4] = [
		Vector4(jacket_hem, .149, .102, .006), Vector4(jacket_hem + .024, .164, .112, .007),
		Vector4(.978, .164, .114, .010), Vector4(1.045, .157, .105, .009),
		Vector4(1.114, .167, .112, .005), Vector4(1.199, .181, .126, .007),
		Vector4(1.265, .187, .116, .009), Vector4(1.321, .179, .103, .007),
		Vector4(1.345, .153, .089, .005), Vector4(1.372, .087, .070, .004),
	]
	for i in range(shirt.size()):
		shirt[i].y *= _width
	_work.tube(shirt, 0, _coat, CHEST, PELVIS, Vector2(.956, 1.133), 16, lining, 1)
	_work.tube([
		Vector4(1.349, .063, .065, .002), Vector4(1.389, .054, .054, .006),
		Vector4(1.429, .049, .054, .012), Vector4(1.503 + _head_height, .061, .056, .013),
	], 0, _skin, HEAD, CHEST, Vector2(1.395, 1.47), 12)
	var collar_y := 1.414 if _style == 1 else 1.394
	_work.tube([
		Vector4(1.354, .093 * _width, .077, .004), Vector4(1.371, .086, .071, .006),
		Vector4(collar_y, .066, .058, .009),
	], 0, lining, CHEST, CHEST, Vector2.ZERO)
	var placket := Color("#a8a293").darkened(.21) if _style == 2 else lining
	for i in range(1, shirt.size() - 1):
		var a := Vector3(0, shirt[i].x, shirt[i].w - shirt[i].z - .002)
		var b := Vector3(0, shirt[i + 1].x, shirt[i + 1].w - shirt[i + 1].z - .002)
		var width := .018 if _style == 2 else .008
		_stitch(a, b, width, placket, CHEST, PELVIS, Vector2(.956, 1.133))
	for side: float in [-1.0, 1.0]:
		if _style == 2:
			var a := Vector3(side * .054, 1.226, -.112)
			var b := Vector3(side * .126, 1.219, -.077)
			_stitch(a, b, .013, lining, CHEST)
			_stitch(b, b + Vector3(-side * .008, -.051, -.005), .004, lining, CHEST)
		else:
			var a := Vector3(side * .062, 1.036, -.095)
			var b := Vector3(side * .124, 1.104, -.072)
			_stitch(a, b, .012, lining, CHEST, PELVIS, Vector2(.956, 1.133))
	if _style == 0:
		_bag()
	if _style == 3:
		var hood := _coat.darkened(.12)
		_work.tube([
			Vector4(1.209, .057, .042, .117), Vector4(1.238, .109, .056, .119),
			Vector4(1.291, .117, .060, .103), Vector4(1.340, .086, .057, .090),
			Vector4(1.375, .064, .041, .074),
		], 0, hood, CHEST, CHEST, Vector2.ZERO, 12, hood.darkened(.12), 1)

func _bag() -> void:
	var canvas := Color("#565b50")
	_work.tube([
		Vector4(1.052, .083, .051, .153), Vector4(1.070, .109, .067, .155),
		Vector4(1.132, .127, .078, .151), Vector4(1.249, .128, .072, .144),
		Vector4(1.308, .111, .062, .138), Vector4(1.339, .074, .038, .129),
	], 0, canvas, CHEST, CHEST, Vector2.ZERO, 12, canvas.darkened(.29), 1)
	var pocket := canvas.darkened(.14)
	_work.tube([
		Vector4(1.077, .061, .025, .212), Vector4(1.091, .085, .034, .219),
		Vector4(1.151, .086, .034, .222), Vector4(1.172, .076, .024, .218),
	], 0, pocket, CHEST, CHEST, Vector2.ZERO, 10)
	_work.quad(Vector3(-.063, 1.155, .252), Vector3(.063, 1.155, .252),
		Vector3(.062, 1.161, .250), Vector3(-.062, 1.161, .250), Vector3.BACK, canvas.darkened(.37), CHEST)
	for side: float in [-1.0, 1.0]:
		var lower := Vector3(side * .112, 1.101, -.077)
		var mid := Vector3(side * .119, 1.266, -.086)
		var top := Vector3(side * .093, 1.339, -.066)
		_stitch(lower, mid, .029, canvas.darkened(.24), CHEST)
		_stitch(mid, top, .034, canvas.darkened(.24), CHEST)

func _face() -> void:
	var profile: Array[Vector4] = []
	for band: Vector4 in FACE:
		profile.append(Vector4(band.x + _head_height, band.y * _head_width, band.z, band.w))
	_work.tube(profile, 0, _skin, HEAD, HEAD, Vector2.ZERO, 28, Color.WHITE, 0, true)
	for side: float in [-1.0, 1.0]:
		var ear := .081 * _head_width * side
		_work.tube([
			Vector4(1.525 + _head_height, .007, .010, .016), Vector4(1.535 + _head_height, .014, .017, .018),
			Vector4(1.555 + _head_height, .015, .019, .021), Vector4(1.571 + _head_height, .009, .012, .022),
		], ear, _skin.darkened(.075), HEAD, HEAD, Vector2.ZERO, 8)
		_eye(side)
	var lip := _skin.lerp(Color("#754437"), .45)
	var left := _face_point(-.019, 1.518, .0015)
	var right := _face_point(.019, 1.518, .0015)
	_work.triangle(left, _face_point(0, 1.520, .004), right, Vector3.FORWARD, lip.darkened(.21), HEAD)
	_work.triangle(left, _face_point(0, 1.513, .0026), right, Vector3.FORWARD, lip, HEAD)
	_scalp()

func _face_point(x: float, y: float, relief: float) -> Vector3:
	var ring := _head_profile(y)
	var across := clampf(x / (ring.y * _head_width), -.99, .99)
	var angle := PI - asin(across)
	var height := y + _head_height
	var z := ring.w + ring.z * cos(angle) - SewnMesh._nose(height, angle)
	return Vector3(x, height, z - relief)

func _eye(side: float) -> void:
	var edge := _skin.darkened(.44)
	var inner := side * .023 * _head_width
	var center := side * .036 * _head_width
	var outer := side * .052 * _head_width
	var corner := _face_point(inner, 1.567, .0021)
	var rim := _face_point(outer, 1.569, .0021)
	var lid := _face_point(center, 1.573, .0027)
	var base := _face_point(center, 1.564, .0022)
	_work.quad(corner, lid, rim, base, Vector3.FORWARD, edge, HEAD)
	var iris_color := Color("#302f2b") if _style != 1 else Color("#424942")
	var sclera := Color("#b2a89b").lerp(_skin, .29)
	var a := _face_point(inner + side * .004, 1.568, .0034)
	var b := _face_point(outer - side * .004, 1.569, .0034)
	_work.quad(a, _face_point(center, 1.571, .0041), b, _face_point(center, 1.565, .0037),
		Vector3.FORWARD, sclera, HEAD)
	_work.quad(_face_point(center - .0039, 1.567, .0051), _face_point(center - .0030, 1.571, .0050),
		_face_point(center + .0032, 1.571, .0050), _face_point(center + .004, 1.567, .0051),
		Vector3.FORWARD, iris_color, HEAD)
	_work.quad(_face_point(inner, 1.582, .0021), _face_point(center, 1.588, .0030),
		_face_point(outer, 1.583, .0023), _face_point(center, 1.584, .0028),
		Vector3.FORWARD, _hair.darkened(.08), HEAD)

func _scalp() -> void:
	const SIDES := 28
	const BANDS := 12
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	for band in range(BANDS):
		for side in range(SIDES):
			var angle := side * TAU / SIDES
			var back := cos(angle)
			var fringe := .606 + .014 * sin(angle) if _style == 2 else .622 + .009 * sin(2.0 * angle)
			var base := lerpf(1.0 + fringe, 1.502 if _style == 2 else 1.544, smoothstep(-.90, .88, back))
			var t := band / float(BANDS - 1)
			var y := lerpf(base, 1.707, t)
			var head := _head_profile(y)
			var volume := lerpf(.0065, .014 if _style == 2 else .010, 1.0 - t)
			if _style == 1:
				volume += sin(side * 2.35 + band * .65) * .0024 * sin(t * PI)
			var radial := Vector3(sin(angle), 0, back)
			vertices.append(Vector3(radial.x * (head.y * _head_width + volume), y + _head_height,
				head.w + radial.z * (head.z + volume)))
			normals.append((radial * (1.0 - t) + Vector3.UP * t).normalized())
	for band in range(BANDS - 1):
		var lower := band * SIDES
		var upper := lower + SIDES
		for side in range(SIDES):
			var next := (side + 1) % SIDES
			var tone := _hair.lightened(.02 + .018 * sin(side * .94 + band * .42))
			for i: int in [lower + side, upper + side, lower + next, lower + next, upper + side, upper + next]:
				_work.point(vertices[i], normals[i], tone, HEAD, HEAD, 1.0)
	var crown := (BANDS - 1) * SIDES
	var center := Vector3(0, 1.708 + _head_height, .012)
	for side: int in SIDES:
		_work.triangle(center, vertices[crown + side], vertices[crown + (side + 1) % SIDES],
			Vector3.UP, _hair, HEAD)
	if _style == 3:
		_cap()

func _head_profile(y: float) -> Vector4:
	for i in range(1, FACE.size()):
		if y <= FACE[i].x:
			return FACE[i - 1].lerp(FACE[i], inverse_lerp(FACE[i - 1].x, FACE[i].x, y))
	var t := clampf(inverse_lerp(FACE[-1].x, 1.708, y), 0.0, 1.0)
	return FACE[-1].lerp(Vector4(1.708, .002, .002, .012), t)

func _cap() -> void:
	var canvas := Color("#4d5351")
	_work.tube([
		Vector4(1.618 + _head_height, .091, .098, .010), Vector4(1.646 + _head_height, .092, .097, .012),
		Vector4(1.690 + _head_height, .066, .070, .015), Vector4(1.713 + _head_height, .017, .021, .017),
	], 0, canvas, HEAD, HEAD, Vector2.ZERO, 16, canvas.darkened(.22), 1)
	var a := Vector3(-.068, 1.622 + _head_height, -.057)
	var b := Vector3(.068, 1.622 + _head_height, -.057)
	var c := Vector3(.057, 1.611 + _head_height, -.109)
	var d := Vector3(-.057, 1.611 + _head_height, -.109)
	_work.quad(a, b, c, d, Vector3.UP, canvas, HEAD)
	_work.quad(d, c, c - Vector3.UP * .005, d - Vector3.UP * .005, Vector3.FORWARD, canvas.darkened(.22), HEAD)
	_work.quad(a - Vector3.UP * .005, b - Vector3.UP * .005, c - Vector3.UP * .005,
		d - Vector3.UP * .005, Vector3.DOWN, canvas.darkened(.25), HEAD)

func _arms() -> void:
	var rolled := _style == 2
	var cuff := 1.078 if rolled else .899
	for side: float in [-1.0, 1.0]:
		var x := side * .194
		var shoulder := LEFT_SHOULDER if side < 0.0 else RIGHT_SHOULDER
		var elbow := shoulder + 1
		var blend := Vector2(1.013, 1.135)
		var sleeve: Array[Vector4] = [
			Vector4(cuff, .038, .039, -.007), Vector4(cuff + .018, .042, .044, -.005),
			Vector4(cuff + .034, .046, .045, -.003),
		]
		if not rolled:
			sleeve.append(Vector4(.989, .048, .054, .000))
			sleeve.append(Vector4(1.059, .049, .052, .002))
		sleeve.append_array([
			Vector4(1.154, .052, .054, .003), Vector4(1.234, .058, .059, .002),
			Vector4(1.301, .058, .061, .001), Vector4(1.339, .040, .044, .000),
		])
		_work.tube(sleeve, x, _coat.darkened(.037), shoulder, elbow, blend, 12, _coat.darkened(.19), 2,
			false, -side * .035)
		if rolled:
			_work.tube([
				Vector4(.896, .031, .034, -.007), Vector4(.937, .034, .039, -.003),
				Vector4(1.015, .041, .044, .004), Vector4(1.080, .043, .045, .002),
			], x, _skin, shoulder, elbow, blend, 10)
		_work.tube([
			Vector4(.810, .013, .011, -.026), Vector4(.827, .027, .020, -.022),
			Vector4(.855, .033, .024, -.015), Vector4(.877, .033, .028, -.011),
			Vector4(.910, .027, .025, -.006),
		], x, _skin, elbow, elbow, Vector2.ZERO, 10)
		_work.tube([
			Vector4(.839, .006, .008, -.035), Vector4(.853, .012, .015, -.031),
			Vector4(.878, .009, .013, -.020), Vector4(.887, .004, .006, -.013),
		], x - side * .024, _skin.darkened(.045), elbow, elbow, Vector2.ZERO, 6)

func _legs() -> void:
	for side: float in [-1.0, 1.0]:
		var x := side * .090
		var hip := LEFT_HIP if side < 0.0 else RIGHT_HIP
		var knee := hip + 1
		var foot := knee + 1
		var knee_y := HIP_HEIGHT - THIGH
		var shape := [1.02, .95, .95, 1.05][_style] as float
		var trousers: Array[Vector4] = [
			Vector4(.096, .041, .048, .006), Vector4(.123, .046, .050, .006),
			Vector4(.170, .045, .052, .007), Vector4(.249, .048, .057, .012),
			Vector4(.333, .054, .061, .012), Vector4(knee_y - .050, .048, .056, -.001),
			Vector4(knee_y + .007, .056, .061, -.010), Vector4(knee_y + .057, .057, .066, -.005),
			Vector4(.608, .066, .074, .005), Vector4(.735, .074, .081, .008),
			Vector4(.827, .081, .089, .009), Vector4(.892, .076, .082, .006),
		]
		for i in range(trousers.size()):
			trousers[i].y *= shape
		_work.tube(trousers, x, _trousers, hip, knee, Vector2(.390, .528), 12, _trousers.darkened(.17), 1)
		var shoe := Color("#474641") if _style in [0, 3] else Color("#545755")
		var sole := Color("#6e6759") if _style == 2 else Color("#373734")
		_work.tube([
			Vector4(.001, .046, .111, -.060), Vector4(.010, .053, .121, -.059),
			Vector4(.027, .055, .122, -.059), Vector4(.049, .052, .112, -.055),
			Vector4(.067, .046, .086, -.036), Vector4(.090, .043, .053, -.016),
			Vector4(.111, .037, .039, -.007),
		], x, shoe, foot, foot, Vector2.ZERO, 12, sole, 2)
		for i in range(2):
			var z := -.088 + i * .023
			var y := .062 + i * .006
			_work.quad(Vector3(x - .021, y, z), Vector3(x + .021, y, z),
				Vector3(x + .021, y + .002, z + .006), Vector3(x - .021, y + .002, z + .006),
				Vector3.UP, shoe.lightened(.13), foot)

func _stitch(a: Vector3, b: Vector3, width: float, color: Color, bone: int,
		lower := CHEST, blend_at := Vector2.ZERO) -> void:
	var across := (b - a).cross(Vector3.FORWARD).normalized() * width * .5
	for p: Vector3 in [a - across, b - across, a + across, a + across, b - across, b + across]:
		var weight := smoothstep(blend_at.x, blend_at.y, p.y) if bone != lower else 1.0
		_work.point(p, Vector3.FORWARD, color, bone, lower, weight)
