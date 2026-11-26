extends MultiMeshInstance3D
## Short, bounded rubber trails on the paved surface under the sliding tire.

const CAPACITY := 248
const STRIP_LENGTH := .46
var _last := Vector3.INF
var _next := 0
var _written := 0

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
