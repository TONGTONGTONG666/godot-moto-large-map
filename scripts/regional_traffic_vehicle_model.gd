extends RefCounted
## Builds opaque, shared traffic meshes in local vehicle coordinates (front = -Z).

enum { SEDAN, CROSSOVER, CARGO, HATCH }

class Part:
	var mesh := SurfaceTool.new()

	func _init() -> void:
		mesh.begin(Mesh.PRIMITIVE_TRIANGLES)

	func color(value: Color) -> void:
		mesh.set_color(value.srgb_to_linear())

	func triangle(a: Vector3, b: Vector3, c: Vector3, outward: Vector3) -> void:
		var normal := (c - a).cross(b - a).normalized()
		var flip := normal.dot(outward) < 0.0
		mesh.set_normal(-normal if flip else normal)
		mesh.add_vertex(a)
		mesh.add_vertex(c if flip else b)
		mesh.add_vertex(b if flip else c)

	func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, outward: Vector3) -> void:
		triangle(a, b, c, outward)
		triangle(a, c, d, outward)

	func smooth_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3,
			na: Vector3, nb: Vector3, nc: Vector3, nd: Vector3) -> void:
		var flip := (c - a).cross(b - a).dot(na + nb + nc) < 0.0
		_vertex(a, na)
		_vertex(c if flip else b, nc if flip else nb)
		_vertex(b if flip else c, nb if flip else nc)
		_vertex(a, na)
		_vertex(d if flip else c, nd if flip else nc)
		_vertex(c if flip else d, nc if flip else nd)

	func _vertex(at: Vector3, normal: Vector3) -> void:
		mesh.set_normal(normal)
		mesh.add_vertex(at)

	func commit(into: ArrayMesh, finish: Material) -> void:
		mesh.set_material(finish)
		mesh.index()
		mesh.commit(into)

class WindowFrame:
	var sill: Vector3
	var header: Vector3

	func _init(bottom: Vector3, top: Vector3) -> void:
		sill = bottom
		header = top

const RUBBER := Color("#282c2c")
const LINER := Color("#1c1e20")
const SEAM := Color("#353739")
const SILVER := Color("#9da6a6")
const BODY_PROFILES := [
	[Vector3(-1, .81, .755), Vector3(-.94, .932, .803), Vector3(-.79, .984, .862),
		Vector3(-.56, 1, .916), Vector3(-.24, .999, .924), Vector3(.16, .985, .925),
		Vector3(.61, .995, .920), Vector3(.83, .977, .906), Vector3(.952, .901, .864), Vector3(1, .819, .821)],
	[Vector3(-1, .864, .889), Vector3(-.94, .949, .941), Vector3(-.76, .989, .982),
		Vector3(-.46, .998, 1.052), Vector3(-.12, .993, 1.040), Vector3(.26, .976, 1.041),
		Vector3(.68, .994, 1.057), Vector3(.91, .964, 1.052), Vector3(1, .862, 1.015)],
	[Vector3(-1, .842, .931), Vector3(-.937, .948, 1.004), Vector3(-.79, .989, 1.083),
		Vector3(-.63, .999, 1.174), Vector3(-.37, 1, 1.172), Vector3(.44, .995, 1.164),
		Vector3(.87, .993, 1.164), Vector3(.96, .940, 1.158), Vector3(1, .871, 1.150)],
	[Vector3(-1, .807, .744), Vector3(-.935, .926, .805), Vector3(-.77, .978, .855),
		Vector3(-.56, .999, .923), Vector3(-.26, .999, .926), Vector3(.24, .986, .939),
		Vector3(.62, 1.00, .950), Vector3(.90, .968, .942), Vector3(1, .829, .909)],
]
# Windshield foot and header, rear header and foot, as fractions of the half length.
const CABINS := [
	Vector4(-.58, -.275, .397, .687),
	Vector4(-.54, -.289, .684, .917),
	Vector4(-.654, -.420, .888, .966),
	Vector4(-.59, -.284, .647, .904),
]

var shell := ArrayMesh.new()
var brakes := ArrayMesh.new()
var wheel := ArrayMesh.new()
var indicators: Array[ArrayMesh] = []

var _style: int
var _half_width: float
var _half_length: float
var _height: float
var _axles: Vector2
var _hub: float
var _radius: float
var _sill: float
var _arch_span: float
var _stations := PackedFloat32Array()
var _box := BoxMesh.new()

func _init(kind: int, town: bool, size: Vector3, axles: Vector2, hub: float, radius: float) -> void:
	_style = HATCH if town and kind == SEDAN else kind
	_half_width = size.x * .5
	_height = size.y
	_half_length = size.z * .5
	_axles = axles
	_hub = hub
	_radius = radius
	_sill = .245 if _style in [SEDAN, HATCH] else .293
	_arch_span = _radius + .095

func build(paint_finish: Material, trim_finish: Material, glass_finish: Material,
		headlight: Material, taillight: Material, brake_finish: Material, amber: Material,
		wheel_finish: Material, town: bool) -> void:
	var paint := Part.new()
	var trim := Part.new()
	var glass := Part.new()
	var front := Part.new()
	var rear := Part.new()
	var brake := Part.new()
	_body(paint, trim)
	_cabin(paint, trim, glass)
	_doors(trim)
	_lamps(trim, front, rear, brake, amber, town)
	paint.commit(shell, paint_finish)
	trim.commit(shell, trim_finish)
	glass.commit(shell, glass_finish)
	front.commit(shell, headlight)
	rear.commit(shell, taillight)
	brake.commit(brakes, brake_finish)
	wheel = _build_wheel(wheel_finish, town)

func _profile(z: float) -> Vector2:
	var profile: Array = BODY_PROFILES[_style]
	var ratio := clampf(z / _half_length, -1.0, 1.0)
	for i in range(1, profile.size()):
		var next: Vector3 = profile[i]
		if ratio <= next.x:
			var previous: Vector3 = profile[i - 1]
			var sample := previous.lerp(next, inverse_lerp(previous.x, next.x, ratio))
			return Vector2(sample.y * _half_width, sample.z)
	return Vector2(_half_width * .87, 1.15)

func _opening(z: float) -> float:
	var distance := minf(absf(z - _axles.x), absf(z - _axles.y)) / _arch_span
	return _sill + sqrt(maxf(0.0, 1.0 - distance * distance)) * (_hub + _radius + .047 - _sill)

func _section(z: float) -> PackedVector3Array:
	var profile := _profile(z)
	var base := _opening(z)
	var arch := smoothstep(_sill, _sill + .32, base)
	var edge := profile.x + arch * .022
	var shoulder := profile.y
	var points := PackedVector3Array([
		Vector3(edge * (.942 + arch * .045), base, z),
		Vector3(edge * .991, lerpf(base, shoulder, .30), z),
		Vector3(edge, lerpf(base, shoulder, .73), z),
		Vector3(edge * .979, shoulder - .047, z),
		Vector3(profile.x * .896, shoulder, z),
		Vector3(profile.x * .69, shoulder + .021, z),
		Vector3(0, shoulder + .037, z),
	])
	var end := signf(z)
	var taper := smoothstep(_half_length - .37, _half_length, absf(z))
	if taper > 0.0:
		for i in range(points.size()):
			points[i].z += (_bumper_depth(points[i].x, points[i].y, end) - end * _half_length) * taper
	return points

func _bumper_depth(x: float, y: float, end: float) -> float:
	var profile := _profile(end * _half_length)
	var lateral := absf(x) / profile.x
	var corner := minf(1.0, lateral) ** 3 * (.106 if _style == CARGO else .151)
	var top := smoothstep(profile.y - .164, profile.y + .037, y) * (.072 if end < 0.0 else .040)
	var tuck := (1.0 - smoothstep(_sill, _sill + .145, y)) * .123
	return end * (_half_length - (corner + tuck + top))

func _bumper_point(x: float, y: float, end: float) -> Vector3:
	return Vector3(x, y, _bumper_depth(x, y, end))

func _bumper_normal(at: Vector3, end: float) -> Vector3:
	var dx := (_bumper_depth(at.x + .005, at.y, end) - _bumper_depth(at.x - .005, at.y, end)) / .01
	var dy := (_bumper_depth(at.x, at.y + .005, end) - _bumper_depth(at.x, at.y - .005, end)) / .01
	return (Vector3(-dx, -dy, 1) * end).normalized()

func _bumper(paint: Part, row: PackedVector3Array, side: float, end: float) -> void:
	for i in range(row.size() - 1):
		for column in range(4):
			var lo := side * column * .25
			var hi := side * (column + 1) * .25
			var a := _bumper_point(lo * row[i].x, row[i].y, end)
			var b := _bumper_point(hi * row[i].x, row[i].y, end)
			var c := _bumper_point(hi * row[i + 1].x, row[i + 1].y, end)
			var d := _bumper_point(lo * row[i + 1].x, row[i + 1].y, end)
			if c.is_equal_approx(d):
				paint.triangle(a, b, c, Vector3(0, 0, end))
			else:
				paint.smooth_quad(a, b, c, d, _bumper_normal(a, end), _bumper_normal(b, end),
					_bumper_normal(c, end), _bumper_normal(d, end))

func _body(paint: Part, trim: Part) -> void:
	var stations: Array[float] = []
	for datum: Vector3 in BODY_PROFILES[_style]:
		stations.append(datum.x * _half_length)
	for axle: float in [_axles.x, _axles.y]:
		for i in range(11):
			stations.append(clampf(axle - cos(PI * i / 10.0) * _arch_span, -_half_length, _half_length))
	stations.sort()
	for z: float in stations:
		if _stations.is_empty() or z - _stations[-1] > .002:
			_stations.append(z)
	var sections: Array[PackedVector3Array] = []
	for z: float in _stations:
		sections.append(_section(z))
	var normals: Array[PackedVector3Array] = []
	for i in range(sections.size()):
		var row := sections[i]
		var behind := sections[maxi(0, i - 1)]
		var ahead := sections[mini(sections.size() - 1, i + 1)]
		var row_normals := PackedVector3Array()
		for j in range(row.size()):
			var around := (row[mini(j + 1, row.size() - 1)] - row[j]).normalized()
			around += (row[j] - row[maxi(j - 1, 0)]).normalized()
			var normal := around.cross(ahead[j] - behind[j]).normalized()
			if j == row.size() - 1:
				normal.x = 0.0
				normal = normal.normalized()
			row_normals.append(normal)
		normals.append(row_normals)
	for sign_x: float in [-1.0, 1.0]:
		var mirror := Vector3(sign_x, 1, 1)
		for i in range(sections.size() - 1):
			var a := sections[i]
			var b := sections[i + 1]
			for j in range(a.size() - 1):
				paint.smooth_quad(a[j] * mirror, b[j] * mirror, b[j + 1] * mirror, a[j + 1] * mirror,
					normals[i][j] * mirror, normals[i + 1][j] * mirror,
					normals[i + 1][j + 1] * mirror, normals[i][j + 1] * mirror)
			trim.color(LINER)
			var inner_a := Vector3(sign_x * _half_width * .53, a[0].y - .012, a[0].z)
			var inner_b := Vector3(sign_x * _half_width * .53, b[0].y - .012, b[0].z)
			trim.quad(a[0] * mirror, b[0] * mirror, inner_b, inner_a, Vector3.DOWN)
			if a[0].y > _sill + .004 or b[0].y > _sill + .004:
				trim.quad(inner_a, inner_b, Vector3(inner_b.x, _sill - .01, inner_b.z),
					Vector3(inner_a.x, _sill - .01, inner_a.z), Vector3(sign_x, 0, 0))
			if _style in [CROSSOVER, CARGO] or a[0].y > _sill + .004 or b[0].y > _sill + .004:
				var lip := Vector3(sign_x * .004, 0, 0)
				var lip_height := .050 if _style == CROSSOVER else (.028 if _style == CARGO else .012)
				trim.color(RUBBER if _style in [CROSSOVER, CARGO] else SEAM.darkened(.15))
				trim.quad(a[0] * mirror + lip, b[0] * mirror + lip,
					b[0].lerp(b[1], minf(.90, lip_height / (b[1].y - b[0].y))) * mirror + lip,
					a[0].lerp(a[1], minf(.90, lip_height / (a[1].y - a[0].y))) * mirror + lip, Vector3(sign_x, 0, 0))
		_bumper(paint, sections[0], sign_x, -1.0)
		_bumper(paint, sections[-1], sign_x, 1.0)

func _cabin(paint: Part, trim: Part, glass: Part) -> void:
	var profile: Vector4 = CABINS[_style]
	var front := _window_frame(profile.x, profile.y, .86, .739, -.042)
	var rear := _window_frame(profile.w, profile.z, .855, .748, -.059)
	var pillar_t := .37 if _style == CARGO else .47
	var pillar := _window_frame(lerpf(profile.x, profile.w, pillar_t), lerpf(profile.y, profile.z, pillar_t),
		.867, .782, 0)
	var quarter := _window_frame(lerpf(profile.x, profile.w, .80), lerpf(profile.y, profile.z, .77),
		.866, .769, -.014)
	var frames: Array[WindowFrame] = [front, pillar, quarter, rear]
	for s: float in [-1.0, 1.0]:
		var mirror := Vector3(s, 1, 1)
		for i in range(frames.size() - 1):
			var f := frames[i]
			var r := frames[i + 1]
			var a := f.sill * mirror
			var b := r.sill * mirror
			var c := r.header * mirror
			var d := f.header * mirror
			if _style == CARGO and i > 0:
				paint.quad(a, b, c, d, Vector3(s, 0, 0))
				_cargo_pressing(trim, a, b, c, d, s)
			else:
				var border := [.091, .050, .070][i] as float
				_side_window(paint, trim, glass, a, b, c, d, s, border)
			for strip in range(3):
				var lo := s * strip / 3.0
				var hi := s * (strip + 1) / 3.0
				paint.smooth_quad(_roof_point(f, lo), _roof_point(r, lo), _roof_point(r, hi), _roof_point(f, hi),
					_roof_normal(lo), _roof_normal(lo), _roof_normal(hi), _roof_normal(hi))
		_mirror(paint, trim, front, s)
		if _style == CROSSOVER:
			var a := front.header * mirror * Vector3(.86, 1, 1) + Vector3(0, .079, .25)
			var b := rear.header * mirror * Vector3(.86, 1, 1) + Vector3(0, .079, -.16)
			trim.color(RUBBER)
			_beam(trim, a, b, .041, .033)
			_beam(trim, a - Vector3.UP * .051, a + Vector3.BACK * .051, .047, .041)
			_beam(trim, b - Vector3.UP * .044, b + Vector3.FORWARD * .051, .047, .041)
	_end_window(paint, trim, glass, front, -1.0, true)
	_end_window(paint, trim, glass, rear, 1.0, _style != CARGO)

func _window_frame(sill: float, header: float, sill_width: float, header_width: float, rise: float) -> WindowFrame:
	var z := sill * _half_length
	return WindowFrame.new(Vector3(_half_width * sill_width, _profile(z).y - .016, z),
		Vector3(_half_width * header_width, _height - .062 + rise, header * _half_length))

func _side_window(paint: Part, trim: Part, glass: Part, a: Vector3, b: Vector3, c: Vector3,
		d: Vector3, side: float, pillar: float) -> void:
	var outward := Vector3(side, 0, 0)
	var left := a.lerp(b, pillar)
	var right := b.lerp(a, .051)
	var upper_left := d.lerp(c, pillar)
	var upper_right := c.lerp(d, .051)
	paint.quad(a, left, upper_left, d, outward)
	paint.quad(right, b, c, upper_right, outward)
	var pa := left.lerp(upper_left, .068).lerp(right.lerp(upper_right, .068), .017)
	var pb := right.lerp(upper_right, .068).lerp(left.lerp(upper_left, .068), .017)
	var pc := upper_right.lerp(right, .075).lerp(upper_left.lerp(left, .075), .017)
	var pd := upper_left.lerp(left, .075).lerp(upper_right.lerp(right, .075), .017)
	trim.color(RUBBER)
	trim.quad(left, right, pb, pa, outward)
	trim.quad(upper_right, upper_left, pd, pc, outward)
	trim.quad(left, pa, pd, upper_left, outward)
	trim.quad(right, upper_right, pc, pb, outward)
	glass.quad(pa, pb, pc, pd, outward)
	trim.color(SILVER.darkened(.32))
	var lip := outward * .0025
	trim.quad(pa + lip, pa.lerp(left, .24) + lip, pb.lerp(right, .24) + lip, pb + lip, outward)

func _end_window(paint: Part, trim: Part, glass: Part, frame: WindowFrame, side: float, glazed: bool) -> void:
	var outward := Vector3(0, 0, side)
	for i in range(6):
		var a := lerpf(-1.0, 1.0, i / 6.0)
		var b := lerpf(-1.0, 1.0, (i + 1) / 6.0)
		var p0 := _screen_point(frame, a, 0.0, side)
		var p1 := _screen_point(frame, b, 0.0, side)
		var p2 := _screen_point(frame, b, 1.0, side)
		var p3 := _screen_point(frame, a, 1.0, side)
		var roof_a := _roof_point(frame, a)
		var roof_b := _roof_point(frame, b)
		paint.quad(p3, p2, roof_b, roof_a, outward)
		if not glazed:
			paint.quad(p0, p1, p2, p3, outward)
			continue
		var lo := a * .922
		var hi := b * .922
		var bottom_a := _screen_point(frame, lo, .068, side)
		var bottom_b := _screen_point(frame, hi, .068, side)
		var top_a := _screen_point(frame, lo, .943, side)
		var top_b := _screen_point(frame, hi, .943, side)
		glass.quad(bottom_a, bottom_b, top_b, top_a, outward)
		trim.color(RUBBER)
		trim.quad(p0, p1, bottom_b, bottom_a, outward)
		trim.quad(top_a, top_b, p2, p3, outward)
		if i == 0:
			paint.quad(p0, bottom_a, top_a, p3, outward)
		if i == 5:
			paint.quad(bottom_b, p1, p2, top_b, outward)
	if side < 0.0:
		trim.color(LINER)
		for offset: float in [-.51, .24]:
			var a := _screen_point(frame, offset, .120, side) + outward * .019
			var b := _screen_point(frame, offset + .53, .154, side) + outward * .022
			_beam(trim, a, b, .015, .012)

func _screen_point(frame: WindowFrame, lateral: float, height: float, end: float) -> Vector3:
	var at := frame.sill.lerp(frame.header, height)
	var crown := 1.0 - lateral * lateral
	return Vector3(at.x * lateral, at.y + .008 * crown, at.z + end * .061 * crown * sin(PI * height))

func _roof_point(frame: WindowFrame, lateral: float) -> Vector3:
	return Vector3(frame.header.x * lateral, frame.header.y + sqrt(1.0 - lateral * lateral) * .062, frame.header.z)

func _roof_normal(lateral: float) -> Vector3:
	return Vector3(lateral * .27, 1.0, 0).normalized()

func _cargo_pressing(trim: Part, a: Vector3, b: Vector3, c: Vector3, d: Vector3, side: float) -> void:
	var out := Vector3(side * .003, 0, 0)
	var lo := a.lerp(d, .235) + out
	var hi := b.lerp(c, .235) + out
	var upper_lo := a.lerp(d, .83) + out
	var upper_hi := b.lerp(c, .83) + out
	var pa := lo.lerp(hi, .081)
	var pb := hi.lerp(lo, .082)
	var pc := upper_hi.lerp(upper_lo, .10)
	var pd := upper_lo.lerp(upper_hi, .104)
	var center := (pa + pb + pc + pd) * .25
	var border: Array[Vector3] = [pa, pb, pc, pd]
	trim.color(Color("#68716b"))
	for i in range(border.size()):
		var p := border[i]
		var q := border[(i + 1) % border.size()]
		trim.quad(p, q, q.lerp(center, .012), p.lerp(center, .012), Vector3(side, 0, 0))

func _mirror(paint: Part, trim: Part, frame: WindowFrame, side: float) -> void:
	var at := Vector3(side * (_half_width + .036), frame.sill.y + .134, frame.sill.z + .188)
	trim.color(RUBBER)
	_beam(trim, Vector3(side * _half_width * .907, at.y - .083, at.z + .025), at, .055, .073)
	var a := at + Vector3(-side * .034, -.039, -.072)
	var b := at + Vector3(side * .112, -.026, -.054)
	var c := at + Vector3(side * .118, .039, -.048)
	var d := at + Vector3(-side * .025, .052, -.061)
	var back := Vector3.BACK * .143
	paint.quad(a, b, c, d, Vector3.FORWARD)
	paint.quad(d, c, c + back, d + back, Vector3.UP)
	paint.quad(b, b + back, c + back, c, Vector3(side, 0, 0))
	paint.quad(a, d, d + back, a + back, Vector3(-side, 0, 0))
	paint.quad(a, a + back, b + back, b, Vector3.DOWN)
	trim.color(LINER)
	trim.quad(a + back, b + back, c + back, d + back, Vector3.BACK)
	trim.color(Color("#606f76"))
	var inset := (a + b + c + d) * .25 + back + Vector3.BACK * .003
	trim.quad((a + back).lerp(inset, .16) + Vector3.BACK * .003, (b + back).lerp(inset, .16) + Vector3.BACK * .003,
		(c + back).lerp(inset, .16) + Vector3.BACK * .003, (d + back).lerp(inset, .16) + Vector3.BACK * .003, Vector3.BACK)

func _on_side(z: float, y: float, side: float) -> Vector3:
	var i := _stations.bsearch(z)
	i = clampi(i, 1, _stations.size() - 1)
	var section := _section(_stations[i - 1])
	var next := _section(_stations[i])
	var t := inverse_lerp(_stations[i - 1], _stations[i], z)
	for j in range(section.size()):
		section[j] = section[j].lerp(next[j], t)
	for j in range(1, section.size()):
		if y <= section[j].y:
			var p := section[j - 1].lerp(section[j], clampf(inverse_lerp(section[j - 1].y, section[j].y, y), 0.0, 1.0))
			return Vector3((p.x + .0045) * side, p.y, z)
	return Vector3((section[-2].x + .0045) * side, section[-2].y, z)

func _doors(trim: Part) -> void:
	var profile: Vector4 = CABINS[_style]
	for side: float in [-1.0, 1.0]:
		var low := _sill + .073
		var front := maxf(profile.x * _half_length + .16, _axles.x + _arch_span + .08)
		var rear := _axles.y + .12
		var middle := .03 if _style != CARGO else -.38
		trim.color(SEAM)
		for z: float in [front, middle, rear]:
			var high := _profile(z).y - .026
			var bottom := maxf(low, _opening(z) + .029)
			var half := .0036
			for i in range(3):
				var a := lerpf(bottom, high, i / 3.0)
				var b := lerpf(bottom, high, (i + 1) / 3.0)
				var bend := .119 if z == rear else -.063
				var za := z + bend * (1.0 - i / 3.0)
				var zb := z + bend * (1.0 - (i + 1) / 3.0)
				trim.quad(_on_side(za - half, a, side), _on_side(za + half, a, side),
					_on_side(zb + half, b, side), _on_side(zb - half, b, side), Vector3(side, 0, 0))
		var start := _axles.x + _arch_span + .10
		var end := _axles.y - _arch_span - .11
		trim.color(RUBBER)
		var rocker := .032 if _style in [SEDAN, HATCH] else .057
		for i in range(5):
			var a := lerpf(start, end, i / 5.0)
			var b := lerpf(start, end, (i + 1) / 5.0)
			trim.quad(_on_side(a, low - rocker, side), _on_side(b, low - rocker, side),
				_on_side(b, low, side), _on_side(a, low, side), Vector3(side, 0, 0))
		for z: float in [middle - .145, rear - .154]:
			var at := _on_side(z, _profile(z).y - .145, side)
			trim.color(RUBBER)
			_box_at(trim, at, Vector3(.022, .035, .163))
			trim.color(SILVER.darkened(.39))
			_box_at(trim, at + Vector3(side * .012, .004, 0), Vector3(.013, .017, .136))

func _lamps(trim: Part, front: Part, rear: Part, brake: Part, amber: Material, town: bool) -> void:
	var cargo := _style == CARGO
	var utility := _style in [CARGO, CROSSOVER]
	var hood := _profile(-_half_length).y
	var trunk := _profile(_half_length).y
	var nose_y := hood - (.120 if utility else .118)
	var tail_y := trunk - (.213 if cargo else .100)
	trim.color(RUBBER)
	_fascia(trim, 0, hood - .217, .46 if utility else .388, .122 if utility else .070, -1, .025, .03)
	_fascia(trim, 0, _sill + .121, .579, .068, -1, .029, .029)
	_fascia(trim, 0, _sill + .089, .683, .040 if not utility else .060, 1, .027, .033)
	trim.color(SILVER.darkened(.28))
	for i in range(3 if utility else 2):
		_fascia(trim, 0, hood - .245 + .030 * i, .416 if utility else .346, .008, -1, .036, .002)
	_plate(trim, -1.0, _sill + .237)
	_plate(trim, 1.0, trunk - .249)
	for side: float in [-1.0, 1.0]:
		var fore := .604 * side
		var aft := (.757 if cargo else .609) * side
		var head_height := .100 if utility else .073
		var tail_height := .274 if cargo else .104
		var tail_width := .104 if cargo else .305
		trim.color(LINER)
		_fascia(trim, fore, nose_y, .327, head_height + .026, -1, .024, .029, .047 * side)
		_fascia(trim, aft, tail_y, tail_width + .034, tail_height + .027, 1, .028, .024, .046 * side if not cargo else .0)
		_fascia(front, fore - side * .026, nose_y - .006, .216 if utility else .204, head_height, -1, .032, .021, .048 * side)
		_fascia(front, fore, nose_y + head_height * .43, .294, .021, -1, .037, .006, .052 * side)
		_fascia(rear, aft, tail_y, tail_width, tail_height, 1, .037, .017, .039 * side if not cargo else .0)
		_fascia(brake, aft - (.003 if cargo else .012) * side, tail_y + (.05 if cargo else .008),
			tail_width * .76, .112 if cargo else .027, 1, .042, .008, .030 * side if not cargo else .0)
		var turn := Part.new()
		_fascia(turn, fore + .122 * side, nose_y + .002, .062, .049, -1, .040, .009)
		_fascia(turn, aft, tail_y - (.078 if cargo else .031), tail_width * .80, .028 if cargo else .018, 1, .043, .006)
		trim.color(Color("#745738"))
		_fascia(trim, fore + .122 * side, nose_y + .002, .073, .052, -1, .035, .011)
		if not town:
			var mesh := ArrayMesh.new()
			turn.commit(mesh, amber)
			indicators.append(mesh)
	_fascia(rear, 0, trunk - .036, .230, .023, 1, .017, .005)
	_fascia(brake, 0, trunk - .036, .205, .014, 1, .022, .004)

func _fascia(part: Part, x: float, y: float, width: float, height: float, end: float, offset: float,
		corner: float, rake := 0.0) -> void:
	var points := PackedVector3Array()
	var w := width * .5
	var h := height * .5
	var chamfer := minf(corner, h * .82)
	for point: Vector2 in [Vector2(-w + corner, -h), Vector2(w - corner, -h), Vector2(w, -h + chamfer),
			Vector2(w, h - chamfer), Vector2(w - corner, h), Vector2(-w + corner, h),
			Vector2(-w, h - chamfer), Vector2(-w, -h + chamfer)]:
		var px := x + point.x
		var setback := smoothstep(.72, 1.0, absf(px)) * .07
		points.append(Vector3(px * _half_width, y + point.y + point.x * rake / width,
			end * (_half_length + offset - setback)))
	for i in range(1, points.size() - 1):
		part.triangle(points[0], points[i], points[i + 1], Vector3(0, 0, end))

func _plate(trim: Part, end: float, y: float) -> void:
	trim.color(LINER)
	_fascia(trim, 0, y, .356, .117, end, .039, .017)
	trim.color(Color("#bebcb0"))
	_fascia(trim, 0, y, .328, .096, end, .043, .011)
	trim.color(Color("#3b545d"))
	_fascia(trim, -.132 * end, y, .041, .077, end, .045, .002)
	trim.color(Color("#474844"))
	for i in range(4):
		var x := end * (-.079 + .058 * i)
		_fascia(trim, x, y, .015 if i == 1 else .011, .042, end, .046, .001)
		_fascia(trim, x - .01 * end, y + .018 * (-1 if i == 2 else 1), .032, .008, end, .046, .001)
		if i != 1:
			_fascia(trim, x + .012 * end, y - .007, .026, .008, end, .046, .001)

func _build_wheel(finish: Material, town: bool) -> ArrayMesh:
	const SEGMENTS := 24
	var tire := Part.new()
	var half := .107 if town else .117
	# The old town uses a wider suspension sampling track than its visible body.
	var inset := .046 if town else 0.0
	var x := half - inset
	var r := _radius
	var ring: Array[Vector2] = [Vector2(-half - inset, r * .72), Vector2(-half - inset, r * .875),
		Vector2(-half * .83 - inset, r * .965), Vector2(-half * .57 - inset, r),
		Vector2(half * .54 - inset, r), Vector2(half * .79 - inset, r * .970),
		Vector2(x, r * .890), Vector2(x - .007, r * .737),
		Vector2(x - .008, r * .701), Vector2(x - .019, r * .674)]
	var grades: Array[Color] = [RUBBER, RUBBER, Color("#2b2d2c"), Color("#292a28"),
		Color("#2e302e"), Color("#313432"), RUBBER, SILVER.darkened(.33), SILVER.darkened(.16)]
	for i in range(ring.size() - 1):
		tire.color(grades[i])
		for j in range(SEGMENTS):
			var a := TAU * j / SEGMENTS
			var b := TAU * (j + 1) / SEGMENTS
			var radial := Vector3(0, cos((a + b) * .5), sin((a + b) * .5))
			var tangent := ring[i + 1] - ring[i]
			var normal := Vector3(-tangent.y, 0, 0) + radial * tangent.x
			tire.quad(_ring_point(ring[i], a), _ring_point(ring[i], b),
				_ring_point(ring[i + 1], b), _ring_point(ring[i + 1], a), normal)
	tire.color(Color("#353735"))
	_disc(tire, x - .076, r * .679, SEGMENTS)
	tire.color(Color("#565857"))
	_disc(tire, x - .056, r * .509, 12)
	var count := 6 if _style == CROSSOVER else 5
	for i in range(count):
		var angle := TAU * i / count
		var outward := Vector3(0, cos(angle), sin(angle))
		var around := Vector3.RIGHT.cross(outward)
		var inner := Vector3(x - .012, 0, 0) + outward * r * .176
		var outer := Vector3(x - .025, 0, 0) + outward * r * .683
		var spoke := .123 if _style == CARGO else .080
		tire.color(SILVER.darkened(.24 if _style == CARGO else .09))
		tire.quad(inner - around * r * .074, outer - around * r * spoke,
			outer + around * r * .039, inner + around * r * .068, Vector3.RIGHT)
		tire.color(SILVER.darkened(.39))
		tire.quad(inner + around * r * .068, outer + around * r * .039,
			outer + around * r * .066 - Vector3.RIGHT * .028,
			inner + around * r * .083 - Vector3.RIGHT * .028, Vector3.RIGHT + around)
	tire.color(SILVER.darkened(.21))
	_disc(tire, x - .010, r * .236, 12)
	tire.color(SEAM)
	_disc(tire, x - .008, r * .115, 10)
	var mesh := ArrayMesh.new()
	tire.commit(mesh, finish)
	return mesh

func _ring_point(ring: Vector2, angle: float) -> Vector3:
	return Vector3(ring.x, ring.y * cos(angle), ring.y * sin(angle))

func _disc(part: Part, x: float, radius: float, segments: int) -> void:
	for i in range(segments):
		part.triangle(Vector3(x, 0, 0), _ring_point(Vector2(x, radius), TAU * i / segments),
			_ring_point(Vector2(x, radius), TAU * (i + 1) / segments), Vector3.RIGHT)

func _box_at(part: Part, at: Vector3, size: Vector3) -> void:
	_append_box(part, Transform3D(Basis.from_scale(size), at))

func _beam(part: Part, a: Vector3, b: Vector3, x: float, z: float) -> void:
	var axis := b - a
	var basis := Basis(Quaternion(Vector3.UP, axis.normalized())).scaled_local(Vector3(x, axis.length(), z))
	_append_box(part, Transform3D(basis, a.lerp(b, .5)))

func _append_box(part: Part, placement: Transform3D) -> void:
	var arrays := _box.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var normals_basis := placement.basis.inverse().transposed()
	for index: int in indices:
		part._vertex(placement * vertices[index], (normals_basis * normals[index]).normalized())
