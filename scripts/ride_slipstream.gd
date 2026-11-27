extends RefCounted

const MIN_SPEED_KPH := 55.0
const MIN_DISTANCE := 4.5
const MAX_DISTANCE := 30.0
const MAX_LATERAL := 2.45
const MIN_HEADING_DOT := .8
const MAX_BOOST := .14
const CHARGE_RATE := 1.1
const RELEASE_RATE := .72

var _charge := 0.0

## 车身的本地 -Z 指向车头。字典可提供 body，或提供 pos/position 与 forward/yaw。
func evaluate(delta: float, bike_pos: Vector3, bike_forward: Vector3, speed_kph: float,
		traffic_nodes: Array) -> Dictionary:
	var forward := bike_forward.slide(Vector3.UP).normalized()
	var nearest := INF
	if speed_kph >= MIN_SPEED_KPH and bike_pos.is_finite() and forward.is_finite() \
			and not forward.is_zero_approx():
		var right := forward.cross(Vector3.UP)
		for entry: Variant in traffic_nodes:
			nearest = minf(nearest, _target_distance(entry, bike_pos, forward, right))

	var active := nearest < INF
	var elapsed := maxf(0.0, delta) if is_finite(delta) else 0.0
	_charge = move_toward(_charge, 1.0 if active else 0.0,
		elapsed * (CHARGE_RATE if active else RELEASE_RATE))
	return {
		"active": active,
		"strength": _charge,
		"boost_ratio": _charge * MAX_BOOST,
		"target_distance": nearest if active else -1.0,
	}

static func _target_distance(entry: Variant, bike_pos: Vector3, forward: Vector3,
		right: Vector3) -> float:
	var body: Variant = entry
	if entry is Dictionary:
		if not bool(entry.get("active", true)):
			return INF
		body = entry.get("body", entry.get("node"))

	var at: Variant
	var heading: Variant
	if typeof(body) == TYPE_OBJECT and is_instance_valid(body) and body is Node3D:
		if not body.visible or (body.is_inside_tree() and not body.is_visible_in_tree()):
			return INF
		var pose: Transform3D = body.global_transform if body.is_inside_tree() else body.transform
		at = pose.origin
		heading = -pose.basis.z
	elif entry is Dictionary and not entry.has("body") and not entry.has("node"):
		at = entry.get("pos", entry.get("position"))
		heading = entry.get("forward", entry.get("velocity"))
		if heading == null and entry.has("yaw"):
			heading = Vector3.FORWARD.rotated(Vector3.UP, float(entry.yaw))
	if not (at is Vector3 and heading is Vector3 and at.is_finite() and heading.is_finite()):
		return INF

	var offset: Vector3 = at - bike_pos
	var ahead := offset.dot(forward)
	if ahead < MIN_DISTANCE or ahead > MAX_DISTANCE or absf(offset.dot(right)) > MAX_LATERAL + .000001:
		return INF
	var aligned: Vector3 = heading.slide(Vector3.UP).normalized()
	return ahead if aligned.dot(forward) >= MIN_HEADING_DOT else INF
