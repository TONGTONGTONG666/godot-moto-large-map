extends RefCounted

const LIMESTONE := Color("#c9c2ac")
const BRONZE := Color("#5e675c")
const IRON := Color("#424d4a")
const RUST := Color("#80574a")

var _add_part: Callable

func build(style: String, add_part: Callable) -> void:
	_add_part = add_part
	match style:
		"harbor": _lighthouse()
		"mountain": _rail_station()
		"desert": _mission()
		"industrial": _steelworks()
		"metro": _federal_plaza()

func _part(kind: String, at: Vector3, size: Vector3, color: Color,
		detailed := false, yaw := 0.0, tilt := Vector3.ZERO) -> void:
	_add_part.call(kind, at, size, color, detailed, yaw, tilt)

func _lighthouse() -> void:
	var painted_iron := Color("#465451")
	var bronze_green := Color("#64756e")
	_part("round", Vector3(0, 2.03, 0), Vector3(13.6, .25, 13.6), LIMESTONE)
	_part("round", Vector3(0, 17.84, 0), Vector3(6.76, 1.72, 6.76), LIMESTONE)
	_part("round", Vector3(0, 19.67, 0), Vector3(7.82, .28, 7.82), bronze_green)
	_part("round", Vector3(0, 21.86, 0), Vector3(6.18, .29, 6.18), painted_iron)
	_part("round", Vector3(0, 24.95, 0), Vector3(.20, 1.15, .20), IRON)
	_part("ball", Vector3(0, 25.59, 0), Vector3(.36, .36, .36), bronze_green)
	for index: int in 12:
		var angle := TAU * float(index) / 12.0
		var radial := Vector3(sin(angle), 0, cos(angle))
		var between := angle + TAU / 24.0
		var rail := Vector3(sin(between), 0, cos(between)) * 3.88
		_part("box", radial * 4.02 + Vector3.UP * 20.15,
			Vector3(.086, 1.01, .086), painted_iron, false, angle)
		for height: float in [19.99, 20.60]:
			_part("box", rail + Vector3.UP * height, Vector3(2.10, .073, .079),
				painted_iron, false, between)
	for index: int in 8:
		var angle := TAU * float(index) / 8.0
		var radial := Vector3(sin(angle), 0, cos(angle))
		_part("opal", radial * 2.58 + Vector3.UP * 20.74,
			Vector3(1.91, 1.82, .15), Color("#d9b67e"), false, angle)
		var mullion := angle + TAU / 16.0
		_part("box", Vector3(sin(mullion), 0, cos(mullion)) * 2.78 + Vector3.UP * 20.76,
			Vector3(.13, 2.06, .16), painted_iron, false, mullion)
	for height: float in [4.85, 10.24, 15.43]:
		_part("window", Vector3(0, height, -3.378), Vector3(.58, 1.18, .15), Color("#3e575b"), true)
		_part("box", Vector3(0, height - .62, -3.41), Vector3(.85, .13, .29), LIMESTONE, true)

func _rail_station() -> void:
	var timber := Color("#554738")
	var roof := Color("#4b5a4f")
	_part("box", Vector3(0, 17.57, 0), Vector3(9.32, .49, 9.32), timber)
	_part("box", Vector3(0, 18.05, 0), Vector3(7.86, .54, 7.86), BRONZE)
	_part("round", Vector3(0, 23.24, 0), Vector3(.18, 1.53, .18), IRON)
	_part("box", Vector3(0, 23.83, 0), Vector3(.89, .10, .075), IRON, false, .55)
	for side: int in 4:
		var yaw := float(side) * TAU / 4.0
		var face := Basis(Vector3.UP, yaw)
		var clock := face * Vector3(0, 14.53, -4.14)
		_part("round", clock, Vector3(2.89, .23, 2.89), timber, false, yaw, Vector3(PI * .5, 0, 0))
		_part("round", clock - face.z * .137, Vector3(2.54, .084, 2.54),
			Color("#ded2b3"), false, yaw, Vector3(PI * .5, 0, 0))
		for index: int in 12:
			var angle := float(index) * TAU / 12.0
			var marker := Vector3(sin(angle), cos(angle), 0) * 1.035
			_part("box", clock + face * (marker + Vector3(0, 0, -.186)),
				Vector3(.072, .17 if index % 3 == 0 else .097, .027), IRON,
				false, yaw, Vector3(0, 0, -angle))
		for hand: Vector2 in [Vector2(-.98, .70), Vector2(1.04, .94)]:
			var middle := Vector3(sin(hand.x), cos(hand.x), 0) * hand.y * .43
			_part("box", clock + face * (middle + Vector3(0, 0, -.213)),
				Vector3(.088, hand.y, .043), IRON, false, yaw, Vector3(0, 0, -hand.x))
	for x: float in [-19.0, -12.6, 12.6, 19.0]:
		_part("box", Vector3(x, 1.66, -12.96), Vector3(.24, 3.24, .27), timber)
		_part("masonry", Vector3(x, .20, -12.96), Vector3(.42, .40, .43), LIMESTONE.darkened(.22))
	_part("concrete", Vector3(0, .085, -11.72), Vector3(41.0, .17, 3.46), LIMESTONE.darkened(.26))
	_part("seam_roof", Vector3(0, 3.58, -11.70), Vector3(41.0, .21, 3.79),
		roof, false, 0.0, Vector3(-.145, 0, 0))
	_part("box", Vector3(0, 3.24, -13.54), Vector3(41.2, .26, .17), timber)
	for x: float in [-16.0, -8.0, 8.0, 16.0]:
		_part("opal", Vector3(x, 3.17, -11.90), Vector3(.63, .10, .26),
			Color("#d6b781"), true)

func _mission() -> void:
	var plaster := Color("#d3b28d")
	var shadow := Color("#645048")
	var clay := Color("#a06550")
	for x: float in [-12.0, 12.0]:
		_part("adobe", Vector3(x, 15.55, -4), Vector3(6.37, .59, 7.37), plaster.lightened(.08))
		_part("adobe", Vector3(x, 9.16, -4), Vector3(6.21, .39, 7.21), plaster)
		_part("round", Vector3(x, 18.51, -4), Vector3(.13, 1.04, .13), BRONZE)
		_part("box", Vector3(x, 18.79, -4), Vector3(.67, .12, .105), BRONZE)
		for side: int in 4:
			var yaw := float(side) * TAU / 4.0
			var frame := Transform3D(Basis(Vector3.UP, yaw), Vector3(x, 0, -4))
			var face := -3.51 if side % 2 == 0 else -3.01
			var spring := 13.66
			_part("box", frame * Vector3(0, spring - .66, face - .035),
				Vector3(2.44, 2.13, .083), shadow, false, yaw)
			_part("stucco_arch", frame * Vector3(0, spring + .19, face - .093),
				Vector3(2.50, 1.62, .22), plaster.lightened(.11), false, yaw)
			for jamb: float in [-1.25, 1.25]:
				_part("adobe", frame * Vector3(jamb, spring - .63, face - .115),
					Vector3(.33, 2.21, .26), plaster.lightened(.07), false, yaw)
			_part("adobe", frame * Vector3(0, spring - 1.66, face - .17),
				Vector3(2.97, .24, .43), clay, false, yaw)
			_part("round", frame * Vector3(0, spring - .47, face - .17),
				Vector3(.56, .91, .56), BRONZE, true, yaw)
			_part("round", frame * Vector3(0, spring - .91, face - .17),
				Vector3(.77, .21, .77), BRONZE.lightened(.06), true, yaw)
	_part("adobe", Vector3(0, 8.34, -10.86), Vector3(14.1, .82, .54), plaster)
	_part("adobe", Vector3(0, 9.02, -10.89), Vector3(9.31, .63, .64), plaster)
	_part("adobe", Vector3(0, 9.51, -10.89), Vector3(5.51, .46, .67), plaster)
	_part("box", Vector3(0, 9.79, -10.89), Vector3(5.63, .15, .72), clay)
	_part("round", Vector3(0, 9.02, -11.24), Vector3(.91, .17, .91), shadow,
		false, 0.0, Vector3(PI * .5, 0, 0))

func _steelworks() -> void:
	for x: float in [-16.0, 16.0]:
		var extension := 4.2 if x < 0.0 else 7.1
		_part("round", Vector3(x, 29.77 + extension * .5, 9),
			Vector3(3.90, extension, 3.90), RUST)
		var top := 29.77 + extension
		_part("round", Vector3(x, top, 9), Vector3(4.44, .62, 4.44), IRON)
		for level: float in [10.83, 15.13, 23.54, 32.67]:
			var width := 4.67 if level < 30.0 else 4.07
			_part("round", Vector3(x, level, 9), Vector3(width, .22, width), Color("#67534a"))
	var truss := Color("#595c50")
	for z: float in [7.62, 10.38]:
		for rail: float in [16.02, 18.25]:
			_part("box", Vector3(0, rail, z), Vector3(30.84, .24, .26), truss)
		for panel: int in 10:
			var rise := 1.0 if panel % 2 == 0 else -1.0
			_part("box", Vector3(-13.5 + 3.0 * panel, 17.135, z),
				Vector3(3.73, .15, .21), truss, false, 0.0, Vector3(0, 0, rise * .637))
	for x: float in [-14.0, -4.66, 4.66, 14.0]:
		_part("box", Vector3(x, 15.94, 9), Vector3(.29, .29, 3.26), truss)
	_part("box", Vector3(0, 16.03, 9), Vector3(31.4, .185, 2.42), RUST.darkened(.19))
	_part("box", Vector3(-15.4, 18.76, 9), Vector3(2.72, .36, 3.7), IRON)
	_part("box", Vector3(15.4, 18.76, 9), Vector3(2.72, .36, 3.7), IRON)

func _federal_plaza() -> void:
	var pale := Color("#b7b3a4")
	var patina := Color("#5f746a")
	for side: int in 4:
		var yaw := float(side) * TAU / 4.0
		var frame := Transform3D(Basis(Vector3.UP, yaw), Vector3(0, 0, 8))
		var face := -8.5 if side % 2 == 0 else -11.0
		var width := 22.0 if side % 2 == 0 else 17.0
		for bay: float in [-.34, -.17, 0.0, .17, .34]:
			_part("tower_glass", frame * Vector3(width * bay, 31.16, face - .055),
				Vector3(1.07, 26.8, .19), Color("#66777e"), false, yaw)
		for bay: float in [-.44, -.25, -.083, .083, .25, .44]:
			_part("concrete", frame * Vector3(width * bay, 30.51, face - .145),
				Vector3(.44, 29.56, .49), pale, false, yaw)
	_part("concrete", Vector3(0, 45.73, 8), Vector3(22.67, .73, 17.67), LIMESTONE)
	_part("concrete", Vector3(0, 52.50, 8), Vector3(12.28, 5.0, 10.42), pale)
	_part("concrete", Vector3(0, 57.06, 8), Vector3(8.25, 4.28, 7.12), pale.lightened(.08))
	_part("box", Vector3(0, 59.36, 8), Vector3(8.54, .45, 7.38), patina)
	_part("box", Vector3(0, 61.09, 8), Vector3(5.41, 3.12, 4.82), patina.darkened(.14))
	for x: float in [-2.2, -.74, .74, 2.2]:
		for z: float in [-2.43, 2.43]:
			_part("box", Vector3(x, 61.0, 8 + z), Vector3(.26, 3.26, .31), patina.lightened(.14))
	_part("round", Vector3(0, 65.70, 8), Vector3(.44, 6.58, .44), BRONZE)
	_part("round", Vector3(0, 68.77, 8), Vector3(.19, 3.63, .19), IRON)
