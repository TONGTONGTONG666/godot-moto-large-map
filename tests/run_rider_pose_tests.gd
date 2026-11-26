extends SceneTree

const Visual = preload("res://scripts/detailed_bike.gd")
const Rider = preload("res://scripts/ride_rider.gd")
const Profiles = preload("res://scripts/bike_profiles.gd")
const PARKING_LOCK := deg_to_rad(27.0)
const RIDING_LOCK := deg_to_rad(5.0)
const SAMPLES := [
	[0.0, 0.0, 0.0, 0.0],
	[-PARKING_LOCK, 0.0, 0.0, 0.0],
	[PARKING_LOCK, 0.0, 0.0, 0.0],
	[-RIDING_LOCK, -.60, 115.0, 0.0],
	[RIDING_LOCK, .60, 115.0, .53],
]

var _issues: Array[String] = []
var _tested_arms := 0
var _longest_arm := 0.0
var _max_wrist_error := 0.0
var _max_elbow_roll := 0.0
var _max_twist_step := 0.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for profile: Dictionary in Profiles.ALL:
		var bike := Visual.new()
		bike.profile = profile
		root.add_child(bike)
		bike.install_ride_cockpit()
		var rider := Rider.new()
		bike.add_child(rider)
		rider.setup(bike, profile)
		for third: bool in [false, true, false]:
			rider.set_camera_view(third)
			_expect(rider._pack.is_visible_in_tree() == third, profile.id + ": luggage camera visibility")
			rider.set_carrying(true)
			_expect(not rider._pack.is_visible_in_tree(), profile.id + ": luggage occupies passenger seat")
			rider.set_carrying(false)
			for part: Node3D in rider._body_parts:
				_expect(part.is_visible_in_tree() == third,
					profile.id + ": wrong rider layers after switching camera")
			for index: int in 2:
				var rig: Skeleton3D = rider._sleeves[index]
				_expect(rig.get_node("Sleeve").is_visible_in_tree(), profile.id + ": sleeve hidden")
				var glove: MeshInstance3D = rider._gloves[index]
				_expect(glove.is_visible_in_tree(), profile.id + ": glove hidden")
			for sample: Array in SAMPLES:
				bike.set_steering_angle(sample[0])
				rider.pose(1.0, sample[2], .6 if sample[2] > 0.0 else 0.0, 0.0, sample[1], 0.0, sample[3])
				for index: int in 2:
					_check_arm(bike, rider, index, sample, third)
		bike.set_steering_angle(0.0)
		rider.reset_pose()
		rider.set_camera_view(true)
		for direction: int in [-1,1]:
			rider.shift_foot(2,2+direction)
			rider.pose(.10,32.0,0,0,0,0,0)
			_expect(rider._boots[0].rotation.x*direction > .15, profile.id + ": shift toe travel")
			rider.pose(.11,32.0,0,0,0,0,0)
			_expect(absf(rider._boots[0].rotation.x)<.001, profile.id + ": shift toe return")
		rider.set_camera_view(false)
		rider.reset_pose()
		for index: int in 2:
			_check_arm(bike, rider, index, SAMPLES[0], false)
		bike.free()
	print("RIDER_POSE_TEST ", JSON.stringify({"profiles": Profiles.ALL.size(), "arms": _tested_arms,
		"max_wrist_error_mm": snappedf(_max_wrist_error * 1000.0, .001),
		"max_elbow_roll_deg": snappedf(rad_to_deg(_max_elbow_roll), .001),
		"max_twist_step_deg": snappedf(rad_to_deg(_max_twist_step), .01),
		"max_upper_plus_forearm_cm": snappedf(_longest_arm * 100.0, .01), "issues": _issues}))
	quit(0 if _issues.is_empty() else 1)

func _check_arm(bike: Node3D, rider: Node3D, index: int, sample: Array, third: bool) -> void:
	var rig: Skeleton3D = rider._sleeves[index]
	var upper := rig.get_bone_global_pose(rig.find_bone("Upper"))
	var fore := rig.get_bone_global_pose(rig.find_bone("Fore"))
	var wrist := fore * (Vector3.UP * Rider.FORE_LENGTH)
	var error := wrist.distance_to(rider.to_local(rider.wrist_position(index)))
	var forearm_length := fore.origin.distance_to(wrist)
	var state := "%s %s arm %d" % [bike.profile.id, str(sample), index]
	var previous := upper.basis.orthonormalized()
	for bone: String in ["Hinge", "Fore", "ForeTwist1", "ForeTwist2", "Wrist"]:
		var current := rig.get_bone_global_pose(rig.find_bone(bone)).basis.orthonormalized()
		var roll := (Quaternion(previous.y, current.y) * previous.z).angle_to(current.z)
		if bone in ["Hinge", "Fore"]:
			_max_elbow_roll = maxf(_max_elbow_roll, roll)
			_expect(roll < deg_to_rad(.1), state + ": axial flip across elbow")
		else:
			_max_twist_step = maxf(_max_twist_step, roll)
			_expect(roll < deg_to_rad(40), state + ": excessive forearm twist interval")
		previous = current
	var grip: Node3D = bike.grip_anchor(index)
	_expect(grip != null and grip.global_position.distance_to(rider._gloves[index].global_position) <= .001,
		state + ": glove separated from grip")
	_expect(is_finite(forearm_length) and forearm_length <= .271, state + ": forearm stretch")
	if third:
		var arm_length := upper.origin.distance_to(fore.origin) + forearm_length
		_expect(arm_length <= .585, state + ": arm stretch")
		_expect(upper.basis.y.angle_to(fore.basis.y) > deg_to_rad(12.0), state + ": elbow locked straight")
		_longest_arm = maxf(_longest_arm, arm_length)
	else:
		_expect(upper.origin.z > rider.cockpit_eye.z, state + ": shoulder seam in front of eye")
	_expect(error <= .001, state + ": cuff separated from glove")
	_max_wrist_error = maxf(_max_wrist_error, error)
	_tested_arms += 1

func _expect(condition: bool, issue: String) -> void:
	if not condition:
		_issues.append(issue)
