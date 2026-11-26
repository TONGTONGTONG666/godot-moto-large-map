extends RigidBody3D
## Light props start as solid obstacles; a sufficient normal impact releases them.
@export var break_speed_kph: float = 22.0
var knocked: bool = false
var start_transform: Transform3D

func _ready() -> void:
	freeze = true
	continuous_cd = true
	collision_layer = 1
	collision_mask = 1
	start_transform = transform
	add_to_group("small_obstacle")

func strike(velocity: Vector3, normal: Vector3, vehicle: PhysicsBody3D) -> bool:
	if knocked: return true
	var impact: float = maxf(0.0, -velocity.dot(normal))
	if impact * 3.6 < break_speed_kph: return false
	knocked = true
	vehicle.add_collision_exception_with(self)
	collision_layer = 4 # Debris still lands on the road, but cannot snag the bike.
	freeze = false
	apply_central_impulse((velocity.normalized()*minf(impact,12.0)+Vector3.UP*2.0)*mass)
	apply_torque_impulse(Vector3(velocity.z,0,-velocity.x).normalized()*mass*4.0)
	return true

func restore() -> void:
	freeze = true
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	transform = start_transform
	knocked = false
	collision_layer = 1
