extends MultiMeshInstance3D
## Short, bounded rubber trails on the paved surface under the sliding tire.

const CAPACITY := 248
const STRIP_LENGTH := .46
const PUFF_COUNT := 8
const PUFF_LIFE := .42
var _last := Vector3.INF
var _next := 0
var _written := 0
var _puffs: MultiMeshInstance3D
var _age := PackedFloat32Array()
var _origin := PackedVector3Array()
var _drift := PackedVector3Array()
var _tint := PackedColorArray()
var _cursor := 0
var _emission := 0.0

func _ready() -> void:
	name = "PlayerTireTracks"
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	gi_mode = GI_MODE_DISABLED
	var strip := PlaneMesh.new()
	strip.size = Vector2.ONE
	var tread := Gradient.new()
	tread.offsets = PackedFloat32Array([0.0, .19, .38, .61, .80, 1.0])
	tread.colors = PackedColorArray([Color(1, 1, 1, 0), Color(1, 1, 1, .54),
		Color.WHITE, Color(1, 1, 1, .72), Color(1, 1, 1, .51), Color(1, 1, 1, 0)])
	var texture := GradientTexture2D.new()
	texture.gradient = tread
	texture.width = 32
	texture.height = 4
	var rubber := StandardMaterial3D.new()
	rubber.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rubber.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rubber.vertex_color_use_as_albedo = true
	rubber.albedo_texture = texture
	strip.material = rubber
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = strip
	multimesh.instance_count = CAPACITY
	multimesh.visible_instance_count = 0
	_setup_puffs()

func _setup_puffs() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, .44, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, .52), Color(1, 1, 1, 0)])
	var feather := GradientTexture2D.new()
	feather.width = 32
	feather.height = 32
	feather.gradient = gradient
	feather.fill = GradientTexture2D.FILL_RADIAL
	feather.fill_from = Vector2(.5, .5)
	feather.fill_to = Vector2(1.0, .5)
	var veil := StandardMaterial3D.new()
	veil.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	veil.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	veil.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	veil.billboard_keep_scale = true
	veil.vertex_color_use_as_albedo = true
	veil.albedo_texture = feather
	var quad := QuadMesh.new()
	quad.material = veil
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = quad
	batch.instance_count = PUFF_COUNT
	_puffs = MultiMeshInstance3D.new()
	_puffs.multimesh = batch
	_puffs.gi_mode = GI_MODE_DISABLED
	_puffs.cast_shadow = SHADOW_CASTING_SETTING_OFF
	_puffs.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_puffs)
	_age.resize(PUFF_COUNT)
	_origin.resize(PUFF_COUNT)
	_drift.resize(PUFF_COUNT)
	_tint.resize(PUFF_COUNT)
	clear_puffs()

func clear_puffs() -> void:
	_age.fill(PUFF_LIFE)
	_emission = 0.0
	_puffs.multimesh.visible_instance_count = 0

func update_puffs(delta: float, point: Vector3, normal: Vector3, speed: float,
		grounded: bool, loose: bool, scrub: float, rear_brake: float, wetness: float, rainfall: float) -> void:
	var spray := 0.0
	var dust := 0.0
	if grounded and point.is_finite():
		if speed >= 25.0:
			spray = minf(wetness, rainfall) * clampf(speed / 100.0, 0.0, 1.0)
		dust = maxf(smoothstep(.24, .88, scrub), .64 * smoothstep(.76, 1.0, rear_brake))
		dust *= smoothstep(5.0, 30.0, speed)
		if loose:
			dust = maxf(dust, smoothstep(32.0, 90.0, speed))
		dust *= 1.0 - wetness
	var strength := maxf(spray, dust)
	if strength > .001:
		_emission += delta * lerpf(9.0, 18.0, strength)
		if _emission >= 1.0:
			_emission = fmod(_emission, 1.0)
			var tint := Color(.74, .64, .47) if loose else Color(.68, .68, .67)
			tint = tint.lerp(Color(.87, .91, .94), spray / (spray + dust))
			tint.a = .23 * strength
			_tint[_cursor] = tint
			_origin[_cursor] = point + normal * .09
			_drift[_cursor] = normal * lerpf(.36, .25, spray)
			_age[_cursor] = 0.0
			_cursor = (_cursor + 1) % PUFF_COUNT
	else:
		_emission = 0.0
		if _puffs.multimesh.visible_instance_count == 0:
			return
	# 薄片留在世界接地点，按实际存活数一次绘制。
	var alive := 0
	var batch := _puffs.multimesh
	for slot: int in PUFF_COUNT:
		if _age[slot] >= PUFF_LIFE:
			continue
		_age[slot] += delta
		var life := minf(_age[slot] / PUFF_LIFE, 1.0)
		var tint := _tint[slot]
		tint.a *= smoothstep(0.0, .12, life) * (1.0 - smoothstep(.18, 1.0, life))
		var size := Vector3(.22 + .70 * life, .15 + .23 * life, 1.0)
		batch.set_instance_transform(alive, Transform3D(Basis.from_scale(size), _origin[slot] + _drift[slot] * _age[slot]))
		batch.set_instance_color(alive, tint)
		alive += 1
	batch.visible_instance_count = alive

func lay(point: Vector3, normal: Vector3, friction: float, tire_width: float, wetness: float) -> void:
	if friction < .25 or not point.is_finite():
		break_trail()
		return
	var contact := point + normal * .010
	if _last.is_finite():
		var travel := (contact - _last).slide(normal)
		var length := travel.length()
		if length < STRIP_LENGTH:
			return
		if length < 1.75:
			var forward := travel / length
			var right := forward.cross(normal)
			var placement := Basis(right * tire_width, normal, -forward * (length + .035))
			multimesh.set_instance_transform(_next, Transform3D(placement, contact.lerp(_last, .5)))
			var ink := lerpf(.09, .49, smoothstep(.25, 1.0, friction)) * lerpf(1.0, .36, wetness)
			multimesh.set_instance_color(_next, Color(.005, .006, .007, ink))
			_next = (_next + 1) % CAPACITY
			if _written < CAPACITY:
				_written += 1
				multimesh.visible_instance_count = _written
	_last = contact

func break_trail() -> void:
	_last = Vector3.INF
