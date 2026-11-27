extends RefCounted
## Tire contacts and load transfer. The chassis sweep handles solid obstacles.
const Visual = preload("res://scripts/detailed_bike.gd")
const Model = preload("res://scripts/control_model.gd")
const GRAVITY := 9.81
const FRONT_STATIC := .49
const CG_HEIGHT := .55
const FRONT_BRAKE := Model.FRONT_BRAKE
const REAR_BRAKE := Model.REAR_BRAKE
const TIRE_SURFACE_LAYER := 32
const MIN_RIDEABLE_NORMAL := .63
const DEFAULT_CHASSIS := {}

class Contact:
	var hit := false
	var grounded := false
	var point := Vector3.ZERO
	var normal := Vector3.UP
	# -1 uses the route's existing surface labels, 0 and 1 are explicit tire surfaces.
	var loose := -1

	func separation(hub: Vector3, axle: Vector3, section: Vector2) -> float:
		# Support radius of a rounded tire against the local tangent plane.
		var alignment := clampf(normal.dot(axle), -1.0, 1.0)
		var radius := (section.y - section.x) * sqrt(1.0 - alignment * alignment) + section.x
		return (hub - point).dot(normal) - radius

var forward_acceleration := 0.0
var dive := 0.0
var look_yaw := 0.0
var limited := false
var road_pitch := 0.0
var grade_accel := 0.0
var rear_drive_limit := INF
var rear_engine_brake_limit := INF
var _rear_load_share := 1.0 - FRONT_STATIC
var lateral_capacity := Vector2.ZERO
var road_heave := 0.0
var front_contact := Contact.new()
var rear_contact := Contact.new()
var front_omega := 0.0
var rear_omega := 0.0
var landing_travel := 0.0
var landing_impact := 0.0
var front_touchdown := false
var _landing_speed := 0.0
var _wheelie_airborne := false
var _support_height := 0.0
var _support_initialized := false
var _ignored_bike := RID()
var _wheel_query := PhysicsRayQueryParameters3D.new()
var _chassis: Dictionary = DEFAULT_CHASSIS

static func weather_grip(dry_grip: float, loose: bool, dirt_ability: float,
		surface_state: Vector2) -> float:
	var wet := clampf(surface_state.x, 0.0, 1.0)
	var snow := clampf(surface_state.y, 0.0, 1.0)
	var tread := clampf(dirt_ability, 0.0, 1.0)
	var wet_ratio := lerpf(.68, .86, tread) if loose else .69
	var snow_ratio := lerpf(.44, .64, tread) if loose else lerpf(.33, .47, tread)
	return dry_grip * lerpf(lerpf(1.0, wet_ratio, wet), snow_ratio, snow)

static func weather_rolling_drag(surface_state: Vector2, loose_fraction: float) -> float:
	var loose := clampf(loose_fraction, 0.0, 1.0)
	var wet_drag := lerpf(16.0, 36.0, loose) * clampf(surface_state.x, 0.0, 1.0)
	return lerpf(wet_drag, lerpf(43.0, 76.0, loose), clampf(surface_state.y, 0.0, 1.0))

static func add_tire_surface(mesh: MeshInstance3D, loose: bool) -> void:
	# Raised paving is visible above continuous terrain. Only a tire query can
	# see these triangles, so a road joint cannot catch the chassis or props.
	var body := StaticBody3D.new()
	body.name = "TireSurface"
	body.collision_layer = TIRE_SURFACE_LAYER
	body.collision_mask = 0
	body.set_meta("loose_tire_surface", int(loose))
	var collision := CollisionShape3D.new()
	collision.shape = mesh.mesh.create_trimesh_shape()
	body.add_child(collision)
	mesh.add_child(body)

func braking_input(input: Dictionary, lean: float, front_grip: float, rear_grip: float,
		wheelbase: float, speed_kph: float, stunt_pad: bool,
		surface_state: Vector2 = Vector2.ZERO) -> Dictionary:
	limited = false
	var front_request: float = input.front * float(_chassis.get("front_brake", FRONT_BRAKE))
	var rear_request: float = input.rear * float(_chassis.get("rear_brake", REAR_BRAKE))
	var braking := front_request + rear_request > .02
	var normal_load := cos(road_pitch)
	var front_static: float = _chassis.get("front_weight", FRONT_STATIC)
	var cg_height: float = _chassis.get("cg_height", CG_HEIGHT)
	var load_transfer := cg_height / maxf(wheelbase, 1.0) / GRAVITY
	var front_reserve := _longitudinal_grip(front_grip * normal_load, lean)
	var rear_reserve := _longitudinal_grip(rear_grip * normal_load, lean)
	var transfer := minf(forward_acceleration, 0.0) if braking else forward_acceleration
	var front_load := clampf(front_static - (transfer - grade_accel) * load_transfer, .22, .86)
	# Solve the brake-induced load transfer. A rear-only stop cannot use the
	# load transfer that a harder two-brake stop would produce.
	if braking:
		for i: int in 4:
			var force := minf(front_request, front_load * front_reserve) \
				+ minf(rear_request, (1.0 - front_load) * rear_reserve)
			front_load = clampf(front_static + (force + grade_accel) * load_transfer, .22, .86)
	if not front_contact.grounded:
		front_load = 0.0
	elif not rear_contact.grounded:
		front_load = 1.0
	_rear_load_share = 1.0 - front_load
	var front_actual := minf(front_request, front_load * front_reserve)
	var rear_actual := minf(rear_request, (1.0 - front_load) * rear_reserve)
	if not rear_contact.grounded:
		rear_actual = 0.0
	if stunt_pad and front_contact.grounded and rear_contact.grounded:
		# Keep the prescribed rear-brake slide available in the stunt area.
		var dry_weight := (1.0 - clampf(surface_state.x, 0.0, 1.0)) \
			* (1.0 - clampf(surface_state.y, 0.0, 1.0))
		front_actual = lerpf(front_actual, input.front * 6.0, dry_weight)
		rear_actual = lerpf(rear_actual, input.rear * 3.0, dry_weight)
	rear_drive_limit = (1.0 - front_load) * rear_reserve if rear_contact.grounded else 0.0
	# Close the loop when launching uphill: drive-induced weight transfer adds
	# rear grip, even before speed builds. The extra grip is bounded by load.
	if rear_contact.grounded and not braking:
		rear_drive_limit = minf(rear_reserve * .81,
			rear_drive_limit / maxf(1.0 - rear_reserve * load_transfer, .65))
	rear_engine_brake_limit = maxf(0.0, (1.0 - front_load) * rear_reserve - rear_actual) \
		if rear_contact.grounded else 0.0
	limited = speed_kph >= 6.0 and front_actual + rear_actual < front_request + rear_request - .025
	if not braking:
		return input
	var effective := input.duplicate()
	effective.front = front_actual / FRONT_BRAKE
	effective.rear = rear_actual / REAR_BRAKE
	return effective

func _longitudinal_grip(grip: float, lean: float) -> float:
	var lateral := minf(absf(tan(lean)) * GRAVITY, grip * .975)
	return sqrt(maxf(0.0, grip * grip - lateral * lateral))

func trail_bite(front_brake: float, speed_kph: float) -> float:
	if limited or not front_contact.grounded:
		return 0.0
	return smoothstep(.05, .16, front_brake) * (1.0 - smoothstep(.31, .50, front_brake)) \
		* smoothstep(18.0, 30.0, speed_kph)

static func lateral_utilization(lean: float, grip: float) -> float:
	return absf(tan(lean)) * GRAVITY / maxf(grip, 1.0)

func front_unload(acceleration: float, wheelbase: float) -> float:
	var height: float = _chassis.get("cg_height", CG_HEIGHT)
	var front_at_rest: float = _chassis.get("front_weight", FRONT_STATIC)
	return maxf(0.0, acceleration * height / (wheelbase * GRAVITY * front_at_rest))

func corner_capacity(front: float, rear: float, applied: Dictionary, drive: float) -> float:
	var rear_load := clampf(_rear_load_share, 0.0, 1.0)
	var front_force := minf(front * (1.0 - rear_load), applied.front * FRONT_BRAKE)
	var rear_force := absf(minf(drive, rear_drive_limit) - applied.rear * REAR_BRAKE)
	var front_limit := front * (1.0 - rear_load)
	var rear_limit := rear * rear_load
	lateral_capacity = Vector2(sqrt(maxf(0.0, front_limit ** 2 - front_force ** 2)),
		sqrt(maxf(0.0, rear_limit ** 2 - rear_force ** 2)))
	return lateral_capacity.x + lateral_capacity.y

func rear_utilization(rolling_grip: float, drive: float, rear_brake: float, corner: float) -> float:
	var lateral := minf(corner / maxf(rolling_grip, .5), 1.09)
	var rear_capacity := rolling_grip * maxf(_rear_load_share, .22)
	var requested_brake: float = rear_brake * _chassis.get("rear_brake", REAR_BRAKE)
	var longitudinal := maxf(maxf(0.0, drive - requested_brake * .65), requested_brake)
	return Vector2(lateral, longitudinal / maxf(rear_capacity, .5)).length()

func step(delta: float, acceleration: float, yaw_rate: float, speed_kph: float, suspension: float,
		grounded: bool) -> void:
	var load_rate := 1.0 - exp(-delta * 11.0)
	var acceleration_target := clampf(acceleration, -10.0, 7.0) if grounded else 0.0
	forward_acceleration = lerpf(forward_acceleration, acceleration_target, load_rate)
	var pitch_target := clampf(forward_acceleration * (.007 + suspension * .004), -.099, .038)
	dive = lerpf(dive, pitch_target, 1.0 - exp(-delta * 8.0))
	var horizon := lerpf(.26, .39, smoothstep(24.0, 105.0, speed_kph))
	var look_target := clampf(yaw_rate * horizon, -.16, .16) * smoothstep(10.0, 42.0, speed_kph)
	look_yaw = lerpf(look_yaw, look_target, 1.0 - exp(-delta * 4.8))

func pose_bike(delta: float, bike: CharacterBody3D, visual: Visual, lean: float, wheelie: float,
		chatter: float, wheelie_rate: float = 0.0, lift_preload: float = 0.0) -> void:
	_chassis = visual.profile.get("chassis", DEFAULT_CHASSIS)
	var compliance: float = visual.profile.suspension
	front_touchdown = false
	landing_impact = move_toward(landing_impact, 0.0, delta * 4.4)
	var stiffness := lerpf(335.0, 215.0, compliance)
	var damping := sqrt(stiffness) * (1.02 if _landing_speed > 0.0 else 1.48)
	_landing_speed += (-landing_travel * stiffness - _landing_speed * damping) * delta
	landing_travel = clampf(landing_travel + _landing_speed * delta, -.014, .115)
	if absf(landing_travel) < .0003 and absf(_landing_speed) < .003:
		landing_travel = 0.0
		_landing_speed = 0.0
	var space := bike.get_world_3d().direct_space_state
	_ignored_bike = bike.get_rid()
	var forward := -bike.global_basis.z
	visual.basis = Basis.from_euler(Vector3(road_pitch, 0.0, lean))
	visual.position = Vector3.UP * _support_height
	var front_center := visual.hub_at_rest(true)
	var rear_center := visual.hub_at_rest(false)
	_probe(space, front_center, front_contact)
	_probe(space, rear_center, rear_contact)
	var can_support := bike.is_on_floor() or bike.velocity.y <= .05
	var normal := bike.get_floor_normal() if bike.is_on_floor() else Vector3.UP
	if rear_contact.hit and front_contact.hit:
		normal = (front_contact.normal + rear_contact.normal).normalized()
	elif rear_contact.hit:
		normal = rear_contact.normal
	elif front_contact.hit:
		normal = front_contact.normal
	var target_pitch := atan2(-normal.dot(forward), normal.y)
	var span := (front_center - rear_center).dot(forward)
	if front_contact.hit and rear_contact.hit:
		var chord := atan2(front_contact.point.y - rear_contact.point.y, maxf(span, .65))
		if absf(chord - target_pitch) < .27:
			target_pitch = chord
	var near_ground := bike.is_on_floor() \
		or (rear_contact.hit and rear_contact.separation(rear_center, visual.axle_direction(false), visual.rear_tire) < .075)
	road_pitch = lerpf(road_pitch, clampf(target_pitch if near_ground else 0.0, -.77, .77),
		1.0 - exp(-delta * (19.0 if near_ground else 5.0)))
	var load_pitch := dive * (1.0 - smoothstep(.0, .14, wheelie)) - landing_travel * .68
	var loaded_pose := Basis.from_euler(Vector3(road_pitch + load_pitch, 0, lean))
	visual.basis = loaded_pose * Basis(Vector3.RIGHT, wheelie)
	var wheelie_offset := loaded_pose * visual.rear_axle - visual.basis * visual.rear_axle
	visual.position = wheelie_offset
	# Prefer the final hub positions. The road plane changes most quickly
	# at a shoulder or crest, where projecting an old pitch can miss the tire.
	var hub_front := visual.hub_at_rest(true)
	var hub_rear := visual.hub_at_rest(false)
	if (hub_front - front_center).slide(Vector3.UP).length_squared() > .0016 or wheelie > .04:
		_probe(space, hub_front + Vector3.UP * _support_height, front_contact)
	if (hub_rear - rear_center).slide(Vector3.UP).length_squared() > .0016:
		_probe(space, hub_rear + Vector3.UP * _support_height, rear_contact)
	var front_height := _correction(visual, front_contact, true)
	var rear_height := _correction(visual, rear_contact, false)
	var reach := .30 if bike.is_on_floor() else .080
	front_contact.grounded = can_support and front_contact.hit and wheelie < .047 \
		and front_height - _support_height >= -reach
	rear_contact.grounded = can_support and rear_contact.hit and rear_height - _support_height >= -reach
	# A fork impulse comes from the descending wheel meeting the road plane.
	# Ordinary crests and terrain seam probes do not arm this wheelie landing.
	if wheelie > .062:
		_wheelie_airborne = true
	elif _wheelie_airborne and front_contact.grounded:
		_wheelie_airborne = false
		front_touchdown = true
		var touchdown_speed := maxf(0.0, -wheelie_rate * maxf(span, 1.0))
		_landing_speed = clampf(touchdown_speed * 1.25, .11, 2.15)
		landing_impact = smoothstep(.10, 1.75, touchdown_speed)
	var support_target := 0.0
	if front_contact.grounded and rear_contact.grounded:
		support_target = (front_height + rear_height) * .5
	elif rear_contact.grounded:
		support_target = rear_height
	elif front_contact.grounded:
		support_target = front_height
	var supported := front_contact.grounded or rear_contact.grounded
	road_heave = lerpf(road_heave, chatter if supported else 0.0, 1.0 - exp(-delta * 12.0))
	if not _support_initialized and supported:
		_support_height = support_target
		_support_initialized = true
	else:
		_support_height = lerpf(_support_height, support_target, 1.0 - exp(-delta * 17.0))
		if supported:
			_support_height = clampf(_support_height, support_target - .035, support_target + .035)
	# Sprung mass pitches and bobs while the unsprung assemblies follow the
	# road. Never pull a deliberate wheelie or a drooping wheel onto thin air.
	var squat := lift_preload * lerpf(.020, .046, compliance)
	var heave := _support_height
	if supported:
		heave += minf(dive, 0.0) * .30 + road_heave - squat - landing_travel * .83
	visual.position += Vector3.UP * heave
	visual.set_suspension(_travel(visual, front_contact, true, front_height - heave),
		_travel(visual, rear_contact, false, rear_height - heave))
	grade_accel = GRAVITY * normal.dot(forward) if supported else 0.0

func _travel(visual: Visual, contact: Contact, is_front: bool, correction: float) -> float:
	if not contact.grounded:
		return -.033
	var alignment := maxf(contact.normal.dot(visual.travel_axis(is_front)), .42)
	return correction * contact.normal.y / alignment

func _correction(visual: Visual, contact: Contact, is_front: bool) -> float:
	if not contact.hit:
		return 0.0
	var section := visual.front_tire if is_front else visual.rear_tire
	return -contact.separation(visual.hub_at_rest(is_front), visual.axle_direction(is_front), section) / contact.normal.y

func _probe(space: PhysicsDirectSpaceState3D, hub: Vector3, contact: Contact) -> void:
	contact.hit = false
	contact.loose = -1
	_wheel_query.collision_mask = 1 | TIRE_SURFACE_LAYER
	_wheel_query.from = hub + Vector3.UP * .49
	_wheel_query.to = hub - Vector3.UP * 1.26
	_wheel_query.hit_back_faces = false
	var excluded: Array[RID] = [_ignored_bike]
	for i: int in 3:
		_wheel_query.exclude = excluded
		var hit := space.intersect_ray(_wheel_query)
		if hit.is_empty():
			return
		var collider: Object = hit.collider
		if collider is Node and (collider.is_in_group("guardrail") or collider.is_in_group("small_obstacle")
				or collider.is_in_group("large_building") or collider.is_in_group("town_traffic")):
			excluded.append(hit.rid)
			continue
		if hit.normal.y < MIN_RIDEABLE_NORMAL:
			return
		contact.hit = true
		contact.point = hit.position
		contact.normal = hit.normal
		if collider != null and collider.has_meta("loose_tire_surface"):
			contact.loose = int(collider.get_meta("loose_tire_surface"))
		return

func roll_wheels(visual: Visual, displacement: Vector3, delta: float, rear_slip: float,
		scrub: float, rear_brake: float) -> void:
	var front_roll := _rolling_speed(visual.axle_direction(true), front_contact, displacement, delta)
	var rear_roll := _rolling_speed(visual.axle_direction(false), rear_contact, displacement, delta)
	if front_contact.grounded:
		front_omega = front_roll / visual.front_tire.y
	else:
		front_omega = move_toward(front_omega, 0.0, delta * 1.6)
	if rear_contact.grounded:
		var excess := clampf(rear_slip * .35, 0.0, 4.0)
		var lock := scrub * smoothstep(.22, .91, rear_brake) * .88
		var driven_spin := excess + absf(rear_roll) * scrub * .12 * (1.0 - rear_brake)
		rear_omega = (rear_roll * (1.0 - lock) + driven_spin * (1.0 - lock)) / visual.rear_tire.y
	else:
		rear_omega = move_toward(rear_omega, 0.0, delta * 2.5)
	visual.roll_wheels(front_omega * delta, rear_omega * delta)

func _rolling_speed(axle: Vector3, contact: Contact, displacement: Vector3, delta: float) -> float:
	var forward := axle.cross(contact.normal).normalized()
	return displacement.dot(forward) / delta

func reset() -> void:
	road_heave = 0.0
	lateral_capacity = Vector2.ZERO
	forward_acceleration = 0.0
	dive = 0.0
	look_yaw = 0.0
	limited = false
	road_pitch = 0.0
	grade_accel = 0.0
	rear_drive_limit = INF
	rear_engine_brake_limit = INF
	_rear_load_share = 1.0 - FRONT_STATIC
	front_contact.grounded = false
	rear_contact.grounded = false
	front_contact.hit = false
	rear_contact.hit = false
	front_omega = 0.0
	rear_omega = 0.0
	landing_travel = 0.0
	landing_impact = 0.0
	front_touchdown = false
	_landing_speed = 0.0
	_wheelie_airborne = false
	_support_height = 0.0
	_support_initialized = false
