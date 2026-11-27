extends Node3D
## Riding suit and full-face helmet from Blender. Limbs pose around the bike's controls.
const GloveAsset = preload("res://scripts/street_650_cockpit.gd")
const MODEL := "res://assets/models/coast_rider.glb"
const FABRIC := preload("res://assets/models/rider_jacket_fabric.gdshader")
const CLOTH_COLORS := {
	"Storm blue sleeve nylon": Color("#443b37"), "Graphite riding leather": Color("#403834"),
	"Graphite sleeve gusset": Color("#303133"), "Stretch fabric inserts": Color("#323338"),
	"Waxed textile panels": Color("#353333"), "Slate forearm reinforcement": Color("#393839"),
	"Satin leather protection": Color("#2d2c2c"),
}
const GLOVE_TEXTURE_METERS := .087
const HIP := Vector3(0.0, .938, .345)
const NECK := Vector3(0.0, 1.39, .10)
const SHOULDER := Vector3(.181, 1.265, .111)
const HIP_JOINT := Vector3(.118, 0.0, -.011)
# Rest lengths match build_rider.py. Keep the elbow bent throughout steering.
const UPPER_LENGTH := .256
const FORE_LENGTH := .220
const THIGH_LENGTH := .360
const SHIN_LENGTH := .350
const SOFT_REACH := UPPER_LENGTH + FORE_LENGTH - .036
const BODY_PITCH := {"sport": -.39, "adv": -.28, "touring": -.28, "cruiser": -.16}
const PEGS := {
	"street": Vector3(.24,.340,.305),
	"sport": Vector3(.235,.367,.325),
	"adv": Vector3(.265,.540,.296),
	"dirt": Vector3(.265,.540,.346),
	"city": Vector3(.225,.354,.289),
	"touring": Vector3(.265,.540,.296),
	"motard": Vector3(.265,.505,.346),
	"cruiser": Vector3(.275,.303,-.220),
}
const PASSENGER_SHIFT := {
	"street": Vector2(.39,.02), "sport": Vector2(.38,.09), "adv": Vector2(.45,.04),
	"dirt": Vector2(.38,.04), "city": Vector2(.32,.005), "touring": Vector2(.39,.09),
	"motard": Vector2(.39,.04), "cruiser": Vector2(.43,-.03),
}

static var _model_scene: PackedScene
static var _glove_finishes: Dictionary[StringName, StandardMaterial3D]
var cockpit_eye: Vector3
var cockpit_pitch: float
var _sleeves: Array[Skeleton3D]
var _gloves: Array[MeshInstance3D]
var _control_fingers: Array[Array]
var _control_levers: Array[Node3D]
var _grip_pose: Array[Basis]
var _body_parts: Array[Node3D]
var _jacket: Node3D
var _pack: Node3D
var _carrying := false
var _shift_remaining := 0.0
var _shift_direction := 0.0
var _jacket_rig: Skeleton3D
var _helmet: Node3D
var _seat: Node3D
var _trousers: Array[Skeleton3D]
var _boots: Array[Node3D]
var _peg: Vector3
var _knee_forward := -.230
var _seat_offset := Vector3.ZERO
var _base_pitch := 0.0
var _tuck := 0.0
var _lean_in := 0.0
var _gaze := 0.0
var _turn_intent := 0.0
var _steering_press := 0.0
var _torso_twist := 0.0
var _bracing := 0.0
var _lift_balance := 0.0
var _landing_load := 0.0
var _slide_brace := 0.0
var _wrist_roll := 0.0
var _squeeze := Vector2.ZERO
var _pedal := 0.0
var _hip_shift := Vector3.ZERO
var _head_shift := Vector3.ZERO
var _foot_down := 0.0
var _toe_support := Vector3.ZERO
var _sport := false
var _third_person := true

func setup(visual: Node3D, profile: Dictionary) -> void:
	var suit := _make_suit()
	add_child(suit)
	_sport = profile.kind == "sport"
	_base_pitch = BODY_PITCH.get(profile.kind, -.22)
	_seat_offset = Vector3.DOWN * float(profile.get("rider_drop", 0.0))
	if profile.kind == "adv":
		_seat_offset.z = -.08
	_jacket = suit.get_node_or_null("JacketRig")
	if _jacket != null:
		_jacket_rig = _jacket.get_node("Skeleton3D")
	else:
		_jacket = suit.get_node("Jacket")
	_helmet = suit.get_node("Helmet")
	_pack = suit.get_node("Backpack")
	_seat = suit.get_node("Seat")
	_sleeves = _sleeve_pair(suit)
	suit.get_node("Glove").free()
	_mount_gloves(visual, profile)
	_fit_cockpit_eye(profile)
	_trousers = _limb_pair(suit, "TrouserRig")
	_boots = _pair(suit, "Boot")
	_body_parts.assign([_jacket, _helmet, _seat] + _trousers + _boots)
	_peg = PEGS[profile.kind]
	_knee_forward = -.175 if profile.kind == "cruiser" else -.230
	_update_legs()
	update_hands()

func set_camera_view(third_person: bool) -> void:
	_third_person = third_person
	# Both views share the arms. Only hide the parts around the rider's eye.
	for part: Node3D in _body_parts:
		part.visible = third_person
	_pack.visible = third_person and not _carrying
	if third_person:
		_update_legs()
	update_hands()
	reset_physics_interpolation()

func set_carrying(carrying: bool) -> void:
	_carrying = carrying
	_pack.visible = _third_person and not carrying

func shift_foot(previous: int, current: int) -> void:
	_shift_direction = signf(current - previous)
	_shift_remaining = .20

func _mount_gloves(visual: Node3D, profile: Dictionary) -> void:
	# The shared hand mesh faces +Z. In the riding scene the bike faces -Z.
	var model_basis := Basis(Vector3.UP, PI)
	var backsweep := .23 if profile.id == "street" else 0.0
	for index: int in 2:
		var side := 1.0 if index == 0 else -1.0
		var grip: Node3D = visual.grip_anchor(index)
		var glove := MeshInstance3D.new()
		glove.name = "CockpitGlove"
		glove.mesh = GloveAsset.glove_mesh(index)
		_bind_glove_finishes(glove)
		glove.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if grip != null:
			grip.add_child(glove)
		else:
			visual.front.add_child(glove)
			glove.global_position = to_global(Vector3(-side*.34, 1.05, -.38))
		glove.global_basis = global_basis * model_basis.rotated(Vector3.UP, side * backsweep)
		_gloves.append(glove)
		_grip_pose.append(glove.basis)
		var fingers: Array[MeshInstance3D] = []
		for finger_index: int in 2:
			var finger := MeshInstance3D.new()
			finger.name = "IndexFinger" if finger_index == 0 else "MiddleFinger"
			finger.position = GloveAsset.control_finger_pivot(index, finger_index)
			finger.mesh = GloveAsset.control_finger_mesh(index, finger_index)
			_bind_glove_finishes(finger)
			finger.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			glove.add_child(finger)
			fingers.append(finger)
		_control_fingers.append(fingers)
		var lever: Node3D
		if grip != null and grip.has_meta("control_lever"):
			lever = grip.get_meta("control_lever") as Node3D
		_control_levers.append(lever)

func wrist_position(index: int) -> Vector3:
	return _gloves[index].to_global(GloveAsset.WRIST)

func eye_position() -> Vector3:
	return cockpit_eye + _head_shift

func gaze_yaw(road_yaw: float) -> float:
	return clampf(road_yaw * 1.32 + _gaze * .52, -.27, .27)

func _fit_cockpit_eye(profile: Dictionary) -> void:
	cockpit_eye = Vector3(0.0, float(profile.get("eye_height", 1.52)) + .018, .230)
	var left := to_local(_gloves[0].global_position)
	var right := to_local(_gloves[1].global_position)
	var center := (left + right) * .5
	var drop := cockpit_eye.y - center.y
	# Leave room for wide or swept-back bars without aiming the camera at the tank.
	var distance := maxf(.65, maxf(left.distance_to(right) * .88, drop / tan(deg_to_rad(35.0))))
	cockpit_eye.z = clampf(center.z + distance, cockpit_eye.z, .46)
	cockpit_pitch = clampf(deg_to_rad(19.0) - atan2(drop, cockpit_eye.z - center.z),
		deg_to_rad(-18.0), deg_to_rad(-9.0))
	if profile.id == "street":
		cockpit_eye += Vector3(0.0, -.025, -.065)
		cockpit_pitch += deg_to_rad(3.55)

func setup_passenger(profile: Dictionary) -> void:
	var suit := _make_suit()
	suit.get_node("Backpack").free()
	add_child(suit)
	var shift: Vector2 = PASSENGER_SHIFT[profile.kind]
	var drop := float(profile.get("rider_drop", 0.0))
	var scale_factor := .91
	suit.scale = Vector3.ONE*scale_factor
	suit.position = Vector3(0, HIP.y*(1.0-scale_factor) + shift.y - drop, shift.x)
	var jacket := suit.get_node_or_null("JacketRig/Skeleton3D/Jacket") as MeshInstance3D
	if jacket == null:
		jacket = suit.get_node("Jacket") as MeshInstance3D
	for index: int in jacket.mesh.get_surface_count():
		var finish := jacket.get_active_material(index) as ShaderMaterial
		if finish != null and finish.resource_name == "Graphite riding leather":
			var alternate := finish.duplicate() as ShaderMaterial
			alternate.set_shader_parameter("cloth_color", Color("#3e4137"))
			jacket.set_surface_override_material(index, alternate)
	var sleeves := _sleeve_pair(suit)
	var gloves := _pair(suit, "Glove")
	var trousers := _limb_pair(suit, "TrouserRig")
	var boots := _pair(suit, "Boot")
	var peg: Vector3 = PEGS[profile.kind]
	for index: int in 2:
		var side := float(index*2-1)
		var shoulder := _shoulder(side)
		var hand := Vector3(side*.19, 1.00, -.18)
		var wrist := hand + Vector3(side*.014, .016, .053)
		var hand_frame := _arm_basis(hand - wrist, Vector3.UP)
		_pose_sleeve(sleeves[index], shoulder, wrist, hand_frame, Vector3(side * .49, -1.0, .24))
		gloves[index].position = hand
		gloves[index].basis = hand_frame
		var hip := _leg_hip(side)
		var foot := Vector3(side*peg.x, maxf(.40, peg.y+.09), .39)
		var ankle := foot+Vector3(0, .058, .007)
		var knee := hip.lerp(ankle, .42)+Vector3(side*.070, -.045, -.21)
		_pose_trouser(trousers[index], hip, knee, ankle)
		boots[index].position = foot

static func _make_suit() -> Node3D:
	if _model_scene == null:
		var document := GLTFDocument.new()
		var state := GLTFState.new()
		var status := document.append_from_file(MODEL, state)
		assert(status == OK, "Cannot load the riding suit mesh")
		_filter_garment_maps(state.get_materials())
		var model := document.generate_scene(state)
		for part_name in ["Sleeve", "Jacket"]:
			var part := model.find_child(part_name, true, false) as MeshInstance3D
			for index in part.mesh.get_surface_count():
				var fabric_name := part.mesh.surface_get_material(index).resource_name
				if CLOTH_COLORS.has(fabric_name):
					var fabric := ShaderMaterial.new()
					fabric.shader = FABRIC
					fabric.resource_name = fabric_name
					fabric.set_shader_parameter("cloth_color", CLOTH_COLORS[fabric_name])
					fabric.set_shader_parameter("sleeve", part_name == "Sleeve")
					fabric.set_shader_parameter("guard_panel", fabric_name == "Satin leather protection")
					part.set_surface_override_material(index, fabric)
		_cache_glove_finishes(model.get_node("Glove") as MeshInstance3D)
		_model_scene = PackedScene.new()
		_model_scene.pack(model)
		model.free()
	return _model_scene.instantiate() as Node3D

static func _filter_garment_maps(materials: Array[Material]) -> void:
	var mipmaps: Dictionary[Texture2D, Texture2D] = {}
	var slots := [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_NORMAL,
		BaseMaterial3D.TEXTURE_ROUGHNESS, BaseMaterial3D.TEXTURE_METALLIC]
	for material: Material in materials:
		var finish := material as StandardMaterial3D
		if finish == null or finish.albedo_texture == null:
			continue
		for slot: BaseMaterial3D.TextureParam in slots:
			var source := finish.get_texture(slot)
			if source == null:
				continue
			if not mipmaps.has(source):
				var image := source.get_image()
				if image != null and not image.is_empty() and not image.has_mipmaps():
					image.generate_mipmaps(slot == BaseMaterial3D.TEXTURE_NORMAL)
					mipmaps[source] = ImageTexture.create_from_image(image)
				else:
					mipmaps[source] = source
			finish.set_texture(slot, mipmaps[source])
		finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC

static func _cache_glove_finishes(source: MeshInstance3D) -> void:
	for surface: int in source.mesh.get_surface_count():
		var finish := source.mesh.surface_get_material(surface) as StandardMaterial3D
		var hand_finish := finish.duplicate() as StandardMaterial3D
		# 复用皮革扫描的法线与粗糙度，护块用独立的哑光复合材料高光。
		match finish.resource_name:
			"Graphite glove leather":
				hand_finish.normal_scale = 1.30
				hand_finish.roughness = .70
			"Reinforced palm leather":
				hand_finish.normal_scale = .62
				hand_finish.roughness = .83
			"Padded knuckle leather":
				hand_finish.albedo_color = Color("#353d43")
				hand_finish.metallic = .11
				hand_finish.roughness = .39
				hand_finish.clearcoat_enabled = true
				hand_finish.clearcoat = .22
				hand_finish.clearcoat_roughness = .47
		if hand_finish.albedo_texture != null:
			hand_finish.uv1_triplanar = true
			hand_finish.uv1_scale = Vector3.ONE / GLOVE_TEXTURE_METERS
			hand_finish.uv1_triplanar_sharpness = 5.0
		_glove_finishes[finish.resource_name] = hand_finish

static func _bind_glove_finishes(part: MeshInstance3D) -> void:
	for surface: int in part.mesh.get_surface_count():
		var finish: Material = part.mesh.surface_get_material(surface)
		var hand_finish := _glove_finishes.get(finish.resource_name) as StandardMaterial3D
		if hand_finish != null:
			part.set_surface_override_material(surface, hand_finish)

func prepare_turn(delta: float, request: float, steering: float, speed_kph: float) -> float:
	# Shoulders start the push before the fork and sprung chassis react.
	_turn_intent = lerpf(_turn_intent, request, 1.0 - exp(-delta * 17.0))
	_steering_press = clampf((_turn_intent - steering) * 1.72, -1.0, 1.0)
	return _steering_press * smoothstep(15.0, 56.0, speed_kph) * .092

func pose(delta: float, speed_kph: float, throttle: float, front_brake: float,
		lean: float, slip: float, lift: float, rear_brake: float = 0.0, acceleration: float = 0.0,
		lift_preload: float = 0.0, fork_compression: float = 0.0, support: Plane = Plane(),
		clutch: float = 0.0) -> void:
	var weight_rate := 1.0 - exp(-delta * 10.0)
	var turn_rate := 1.0 - exp(-delta * 13.0)
	var road_speed := smoothstep(6.0, 33.0, speed_kph)
	var body_intent := lerpf(_turn_intent, clampf(-lean / .62, -1.0, 1.0),
		smoothstep(.05, .32, absf(slip)) * .78)
	var turn := clampf(body_intent * .79 - lean * road_speed * .58, -1.0, 1.0)
	var turn_balance := lerpf(-.43, 1.0, road_speed)
	var front_load := smoothstep(.9, 7.5, -acceleration)
	var rear_load := smoothstep(.15, 4.5, acceleration)
	var lift_target := smoothstep(.025, .58, lift)
	var preload_load := lift_preload * (1.0 - lift_target)
	_lift_balance = lerpf(_lift_balance, lift_target, weight_rate)
	_landing_load = lerpf(_landing_load, smoothstep(.004, .101, fork_compression),
		1.0 - exp(-delta * 20.0))
	_slide_brace = lerpf(_slide_brace, signf(slip) * smoothstep(.025, .52, absf(slip)), turn_rate)
	var brace := maxf(maxf(front_brake * .76, rear_brake * .31), front_load)
	_bracing = lerpf(_bracing, brace, weight_rate)
	var tuck_target := smoothstep(37.0, 154.0, speed_kph) * (.185 if _sport else .095) \
		+ throttle * .025 + rear_load * .029 + preload_load * .10 + _lift_balance * .19 \
		+ _landing_load * .145 - _bracing * .069
	_tuck = lerpf(_tuck, tuck_target, weight_rate)
	var bank := -turn * turn_balance * .162 + lean * .072 + _slide_brace * .115
	_lean_in = lerpf(_lean_in, clampf(bank, -.24, .24), turn_rate)
	_torso_twist = lerpf(_torso_twist, turn * -.126 + _steering_press * .046 + _slide_brace * .145, turn_rate)
	_gaze = lerpf(_gaze, clampf(-turn * .19 * road_speed + slip * .65, -.32, .32), turn_rate)
	_wrist_roll = lerpf(_wrist_roll, throttle * .14 - front_brake * .036, turn_rate)
	_squeeze = _squeeze.lerp(Vector2(clutch, front_brake).clamp(Vector2.ZERO, Vector2.ONE),
		1.0 - exp(-delta * 24.0))
	_pedal = lerpf(_pedal, rear_brake, turn_rate)
	_shift_remaining = maxf(0.0, _shift_remaining - delta)
	_update_foot_support(delta, speed_kph, throttle, support)
	var pelvis := Vector3(turn * turn_balance * .057 - _slide_brace * .026 - _foot_down * .074,
		-absf(turn) * road_speed * .020 - preload_load * .035 - _foot_down * .063 - _landing_load * .025,
		rear_load * .020 + preload_load * .033 + _lift_balance * .031 - front_load * .022 - _landing_load * .015)
	_hip_shift = _hip_shift.lerp(pelvis, weight_rate)
	_head_shift = _head_shift.lerp(Vector3(_hip_shift.x * .42 - _lean_in * .146,
		_hip_shift.y * .31 - _tuck * .11 - _landing_load * .023,
		_hip_shift.z * .38 - _tuck * .101), turn_rate)
	if _third_person:
		_update_legs()
	update_hands()

func reset_pose() -> void:
	_shift_remaining = 0.0
	_tuck = 0.0
	_lean_in = 0.0
	_gaze = 0.0
	_turn_intent = 0.0
	_steering_press = 0.0
	_torso_twist = 0.0
	_bracing = 0.0
	_lift_balance = 0.0
	_landing_load = 0.0
	_slide_brace = 0.0
	_wrist_roll = 0.0
	_squeeze = Vector2.ZERO
	_pedal = 0.0
	_hip_shift = Vector3.ZERO
	_head_shift = Vector3.ZERO
	_foot_down = 0.0
	_update_legs()
	update_hands()

func update_hands() -> void:
	var wrist_pitch := -.044 - _lift_balance * .066 - _landing_load * .063 + _bracing * .035
	var wrist_stagger := _slide_brace * .084 + _steering_press * .036
	_gloves[0].basis = _grip_pose[0] * Basis(Vector3.RIGHT, wrist_pitch + wrist_stagger)
	_gloves[1].basis = _grip_pose[1] * Basis(Vector3.RIGHT, wrist_pitch - wrist_stagger - _wrist_roll)
	var rider_space := global_transform.affine_inverse()
	var wrists: Array[Vector3] = [rider_space * wrist_position(0), rider_space * wrist_position(1)]
	var pitch := _base_pitch - _tuck
	var twist := _torso_twist
	# At parking lock, rotate the chest just enough for the outside shoulder to reach.
	twist += clampf((wrists[0].z - wrists[1].z) * .37, -.105, .105)
	var body := _body_transform(pitch, twist)
	var pitch_limit := minf(pitch, maxf(pitch - .38, -.79))
	for correction: int in 3:
		var reach := maxf((body * _shoulder(-1.0)).distance_to(wrists[0]),
			(body * _shoulder(1.0)).distance_to(wrists[1]))
		if reach <= SOFT_REACH or pitch <= pitch_limit:
			break
		pitch = maxf(pitch - (reach - SOFT_REACH) * 3.3, pitch_limit)
		body = _body_transform(pitch, twist)
	_jacket.transform = body
	_pack.transform = body
	if _jacket_rig != null:
		var waist := _jacket_rig.find_bone("Waist")
		var hem := _jacket_rig.get_bone_rest(waist)
		hem.basis = body.basis.transposed() * Basis.from_euler(Vector3(
			pitch * .26, twist * .24, _lean_in * .30)) * hem.basis
		_jacket_rig.set_bone_pose(waist, hem)
	var head := Basis.from_euler(Vector3(-.065 - pitch * .82 - _lift_balance * .21,
		_gaze - twist * .65, -_lean_in * .52))
	_helmet.transform = body * Transform3D(head, NECK-head*NECK)
	for index: int in 2:
		var force := _squeeze[index]
		var fingers: Array = _control_fingers[index]
		var lever := _control_levers[index]
		var reach_for_lever := smoothstep(0.0, .22, force)
		fingers[0].rotation.x = -reach_for_lever * lerpf(.44, .25, force)
		fingers[1].rotation.x = -reach_for_lever * lerpf(.39, .22, force)
		if is_instance_valid(lever):
			lever.rotation.y = force * .19 * float(lever.get_meta("pull_direction"))
		var side := float(index * 2 - 1)
		var eye := Vector3.INF if _third_person else eye_position()
		var effort := _steering_press * side
		var slide_side := _slide_brace * side
		var rest_shoulder := body * _shoulder(side)
		var shoulder := rest_shoulder + body.basis * Vector3(
			side * (.008 * absf(effort) + .007 * _bracing - .009 * _lift_balance),
			-.012 * effort - .011 * slide_side - .012 * _landing_load,
			-.022 * effort - .021 * slide_side - .011 * _landing_load)
		var reach := wrists[index] - shoulder
		shoulder += reach.normalized() * clampf((reach.length() - SOFT_REACH) * .50, 0.0, .034)
		if _jacket_rig != null:
			var clavicle := _jacket_rig.find_bone("LeftShoulder" if index == 0 else "RightShoulder")
			var jacket_shoulder := _jacket_rig.get_bone_rest(clavicle)
			jacket_shoulder.origin += body.basis.transposed() * (shoulder - rest_shoulder)
			_jacket_rig.set_bone_pose(clavicle, jacket_shoulder)
		var elbow_plane := body.basis * Vector3(side * (.53 - effort * .26 - slide_side * .19
			+ _bracing * .17 - _lift_balance * .21 + _landing_load * .16),
			-1.0 + effort * .24 + slide_side * .17 + _landing_load * .23,
			.16 + effort * .24 + _lift_balance * .23)
		var grip_frame := rider_space.basis * _gloves[index].global_basis
		var wrist_frame := _arm_basis(grip_frame.z, grip_frame.y)
		if eye.is_finite():
			var low_bar := smoothstep(.22, .43, eye.y - wrists[index].y)
			elbow_plane.x += side * .18 * low_bar
			elbow_plane.z += .12 * low_bar
		_pose_sleeve(_sleeves[index], shoulder, wrists[index], wrist_frame, elbow_plane, eye)

func _body_transform(pitch: float, twist: float) -> Transform3D:
	var basis_from_hips := Basis.from_euler(Vector3(pitch, twist, _lean_in))
	return Transform3D(basis_from_hips, HIP - basis_from_hips * HIP + _seat_offset + _hip_shift)

func _update_foot_support(delta: float, speed: float, throttle: float, support: Plane) -> void:
	var stance := (1.0 - smoothstep(.35, 2.6, speed)) * (1.0 - smoothstep(.03, .24, throttle))
	if support.normal.y <= .63:
		stance = 0.0
	elif stance > .0:
		# Put the left toe on the supporting road plane and leave the right foot on the brake.
		var toe := to_global(Vector3(-maxf(_peg.x + .075, .31), 0.0, -.13))
		toe.y -= support.distance_to(toe) / support.normal.y
		var pointed_boot := Basis(Vector3.RIGHT, -.63)
		_toe_support = to_local(toe) - pointed_boot * Vector3(0, -.034, -.149)
	_foot_down = lerpf(_foot_down, stance, 1.0 - exp(-delta * (8.0 if stance > _foot_down else 14.0)))

func _update_legs() -> void:
	_seat.position = _seat_offset + _hip_shift
	for index: int in 2:
		var side := float(index * 2 - 1)
		var hip := _leg_hip(side) + _seat.position
		var foot := Vector3(side * _peg.x, _peg.y + .046, _peg.z)
		var pitch := -.21 * _pedal if index == 1 else -.63 * _foot_down
		if index == 0:
			foot = foot.lerp(_toe_support, _foot_down)
			pitch += _shift_direction * .19 * sin(PI * _shift_remaining / .20) * (1.0 - _foot_down)
		var boot := Basis(Vector3.RIGHT, pitch)
		var ankle := foot + boot * Vector3(0, .058, .007)
		var knee := hip.lerp(ankle, .42) + Vector3(side * (.058 + absf(_lean_in) * .075), -.041, _knee_forward)
		if index == 0 and _foot_down > .001:
			var forward := lerpf(_knee_forward, -.10, _foot_down)
			knee = hip.lerp(ankle, lerpf(.42, .50, _foot_down)) + Vector3(side * .058, -.041, forward)
		_pose_trouser(_trousers[index], hip, knee, ankle)
		_boots[index].transform = Transform3D(boot, foot)

static func _shoulder(side: float) -> Vector3:
	return Vector3(side * SHOULDER.x, SHOULDER.y, SHOULDER.z)

static func _leg_hip(side: float) -> Vector3:
	return HIP + Vector3(side * HIP_JOINT.x, HIP_JOINT.y, HIP_JOINT.z)

static func _pose_sleeve(rig: Skeleton3D, shoulder: Vector3, wrist: Vector3, wrist_frame: Basis,
		elbow_plane: Vector3, eye: Vector3 = Vector3.INF) -> void:
	var reach := wrist - shoulder
	var distance := maxf(reach.length(), .001)
	var toward_wrist := reach / distance
	# Scale only if the body has already run out of room to reach the grip.
	var fit := maxf(1.0, distance / (UPPER_LENGTH + FORE_LENGTH - .014))
	var upper := UPPER_LENGTH * fit
	var fore := FORE_LENGTH * fit
	var along := (upper * upper - fore * fore + distance * distance) / (2.0 * distance)
	var bend := sqrt(maxf(upper * upper - along * along, 0.0))
	var outward := elbow_plane.slide(toward_wrist).normalized()
	var elbow := shoulder + toward_wrist * along + outward * bend
	if eye.is_finite():
		# Keep the shoulder seam behind the first-person eye. The visible
		# elbow, forearm, and glove keep the same targets as the full suit.
		shoulder.y = minf(shoulder.y, eye.y - .295)
		shoulder.z = maxf(shoulder.z, eye.z + .125)
	var fore_axis := (wrist - elbow).normalized()
	var upper_axis := (elbow - shoulder).normalized()
	var upper_face := outward.slide(upper_axis).normalized()
	var fore_face := Quaternion(upper_axis, fore_axis) * upper_face
	_pose_chain(rig, shoulder, elbow, wrist, upper_face, fore_face, UPPER_LENGTH, FORE_LENGTH)
	var hinge_axis := (upper_axis + fore_axis).normalized()
	rig.set_bone_pose(rig.find_bone("Hinge"), Transform3D(
		_arm_basis(hinge_axis, Quaternion(upper_axis, hinge_axis) * upper_face), elbow))
	var cuff_frame := Basis(-wrist_frame.x, wrist_frame.y, -wrist_frame.z)
	var cuff_face := Quaternion(cuff_frame.y, fore_axis) * -cuff_frame.z
	var roll := fore_face.signed_angle_to(cuff_face, fore_axis)
	for index: int in [1, 2]:
		var fraction := index / 3.0
		var basis_at := _arm_basis(fore_axis, fore_face.rotated(fore_axis, roll * fraction))
		basis_at = basis_at.scaled_local(Vector3(1, wrist.distance_to(elbow) / FORE_LENGTH, 1))
		rig.set_bone_pose(rig.find_bone("ForeTwist%d" % index),
			Transform3D(basis_at, elbow.lerp(wrist, fraction)))
	rig.set_bone_pose(rig.find_bone("Wrist"), Transform3D(cuff_frame, wrist))

static func _pose_trouser(rig: Skeleton3D, hip: Vector3, knee: Vector3, ankle: Vector3) -> void:
	var bend_out := (knee - hip).slide((ankle - hip).normalized()).normalized()
	_pose_chain(rig, hip, knee, ankle, bend_out, bend_out, THIGH_LENGTH, SHIN_LENGTH)

static func _pose_chain(rig: Skeleton3D, start: Vector3, joint: Vector3, end: Vector3,
		outer_face: Vector3, lower_face: Vector3, upper_length: float, lower_length: float) -> void:
	var upper_axis := joint - start
	var lower_axis := end - joint
	rig.set_bone_pose(rig.find_bone("Upper"), Transform3D(
		_arm_basis(upper_axis, outer_face).scaled_local(Vector3(1.0, upper_axis.length() / upper_length, 1.0)),
		start))
	rig.set_bone_pose(rig.find_bone("Hinge"), Transform3D(
		_arm_basis(upper_axis.normalized() + lower_axis.normalized(), outer_face), joint))
	rig.set_bone_pose(rig.find_bone("Fore"), Transform3D(
		_arm_basis(lower_axis, lower_face).scaled_local(Vector3(1.0, lower_axis.length() / lower_length, 1.0)),
		joint))

static func _arm_basis(direction: Vector3, outer_face: Vector3) -> Basis:
	var length_axis := direction.normalized()
	var back := -outer_face.slide(length_axis).normalized()
	return Basis(length_axis.cross(back), length_axis, back)

func _sleeve_pair(suit: Node3D) -> Array[Skeleton3D]:
	return _limb_pair(suit, "SleeveRig")

func _limb_pair(suit: Node3D, part: String) -> Array[Skeleton3D]:
	var rigs: Array[Skeleton3D] = []
	for holder: Node3D in _pair(suit, part):
		rigs.append(holder.get_node("Skeleton3D") as Skeleton3D)
	return rigs

func _pair(suit: Node3D, part: String) -> Array[Node3D]:
	var left := suit.get_node(part) as Node3D
	var right := left.duplicate() as Node3D
	left.name = "Left" + part
	right.name = "Right" + part
	suit.add_child(right)
	return [left,right]
