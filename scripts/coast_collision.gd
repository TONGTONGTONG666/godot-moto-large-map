extends RefCounted
## Swept collision, tangent preservation and contact-only low speed recovery.
var recovery_normal: Vector3 = Vector3.ZERO
var recovery_time: float = 0.0
var last_impact: String = ""

func reset() -> void:
	recovery_normal = Vector3.ZERO
	recovery_time = 0.0
	last_impact = ""

func move(bike: CharacterBody3D, speed_kph: float, steer: float, delta: float,
		slip: float = 0.0, reversing: bool = false, floor_bias: float = -1.0) -> float:
	last_impact = ""
	recovery_time = maxf(0.0,recovery_time-delta)
	var recovering := not reversing and recovery_time > 0.0 and speed_kph < 7.0
	if recovering:
		# Feet-down assistance only after a wall contact, not normal riding steering.
		bike.rotation.y -= steer * 1.5 * delta
	var forward: Vector3 = -bike.global_basis.z
	var planar: Vector3 = forward.rotated(Vector3.UP, slip) * speed_kph / 3.6
	if reversing:
		planar = -planar
	if recovering:
		# Do not let held throttle cancel the brief step away from the obstruction.
		var into_wall: float = planar.dot(recovery_normal)
		if into_wall < 0.0:
			planar -= recovery_normal * into_wall
		planar += recovery_normal * 1.1
	# Sweep the full chassis, including at high speed. Resolve more than one light prop.
	for i: int in range(6):
		if planar.is_zero_approx():
			break
		var hit := KinematicCollision3D.new()
		if not bike.test_move(bike.global_transform,planar*delta,hit,.002): break
		var object: Object = hit.get_collider()
		if object != null and object.has_method("strike") and object.strike(planar,hit.get_normal(),bike):
			speed_kph *= .94
			planar *= .94
			last_impact = "撞倒轻型路障"
		else: break
	bike.velocity.x = planar.x
	bike.velocity.z = planar.z
	bike.velocity.y = floor_bias if bike.is_on_floor() else bike.velocity.y - 18.0*delta
	bike.move_and_slide()
	var remaining: Vector3 = planar
	for i: int in range(bike.get_slide_collision_count()):
		var hit: KinematicCollision3D = bike.get_slide_collision(i)
		var normal: Vector3 = hit.get_normal()
		if not normal.is_finite() or absf(normal.y) > .45:
			continue
		normal.y = 0
		if normal.length_squared() < .000001:
			continue
		normal = normal.normalized()
		if remaining.dot(normal) >= 0.0: continue
		var object: Object = hit.get_collider()
		# A triangle edge can report a sideways normal during an otherwise
		# continuous, grounded pass. Solid obstructions still use their contacts.
		if object is Node and object.is_in_group("mainland_ground") and bike.is_on_floor() \
				and bike.get_position_delta().dot(planar) >= planar.length_squared()*delta*.65:
			continue
		remaining = remaining.slide(normal)
		var rail: bool = object is Node and object.is_in_group("guardrail")
		if not reversing and rail and remaining.length() > 1.0:
			bike.rotation.y = atan2(-remaining.x,-remaining.z)
			last_impact = "护栏擦碰 · 已沿护栏滑开"
		else:
			# Buildings and near-head-on impacts stop; leave a brief assisted retreat.
			remaining = Vector3.ZERO
			if reversing:
				last_impact = "倒车受阻 · 往前挪一点"
			elif rail:
				last_impact = "撞上护栏 · 松油门后按住 L3 / Z 倒车"
			elif object is Node and object.is_in_group("town_traffic"):
				last_impact = "碰到车辆 · 松油门后按住 L3 / Z 倒车"
			elif object is Node and object.is_in_group("traffic_pedestrian"):
				last_impact = "碰到行人 · 停车让行"
			elif object is Node and (object.is_in_group("large_building") or object.is_in_group("regional_building")):
				last_impact = "撞上建筑或树木 · 松油门后按住 L3 / Z 倒车"
			else:
				last_impact = "碰到地形或障碍物 · 松油门并打方向脱困"
		if not reversing:
			recovery_normal = normal
			recovery_time = .9
	return minf(speed_kph,remaining.length()*3.6)
