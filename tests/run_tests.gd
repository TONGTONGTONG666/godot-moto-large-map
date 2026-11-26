extends SceneTree

const Model = preload("res://scripts/control_model.gd")
const Feedback = preload("res://scripts/feedback_model.gd")
var checks: int = 0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _check(condition: bool, description: String) -> void:
	checks += 1
	if not condition:
		failures.append(description)
		push_error("FAILED: " + description)

func _near(actual: float, expected: float, description: String) -> void:
	_check(absf(actual - expected) < 0.0001, description)

func _zero_deadzones(model) -> void:
	model.steer_deadzone = 0.0
	model.rear_deadzone = 0.0
	model.clutch_deadzone = 0.0
	model.trigger_deadzone = 0.0

func _run() -> void:
	var model = Model.new()
	_zero_deadzones(model)
	var axes: Array = [0.43, 0.31, 0.0, 0.62, 0.24, 0.78]
	var controls: Dictionary = model.process_axes(axes)
	_near(controls.steer, 0.43, "Steering retains its own axis")
	_near(controls.rear, 0.31, "Rear brake retains LY depth")
	_near(controls.clutch, 0.62, "Clutch retains RY depth")
	_near(controls.front, 0.24, "Front brake retains LT depth")
	_near(controls.throttle, 0.78, "Throttle retains RT depth")
	var analog_values: Array[float] = [0.0, 0.13, 0.29, 0.51, 0.77, 1.0]
	for channel_axis: int in [1, 3, 4, 5]:
		var key: String = {1: "rear", 3: "clutch", 4: "front", 5: "throttle"}[channel_axis]
		var seen: Dictionary = {}
		for value: float in analog_values:
			var changed: Array = axes.duplicate()
			changed[channel_axis] = value
			var measured: Dictionary = model.process_axes(changed)
			_near(measured[key], value, "%s continuous depth %.2f" % [key, value])
			seen[measured[key]] = true
		_check(seen.size() == analog_values.size(), key + " is not reduced to a button")
	var negative: Dictionary = model.process_axes([-0.7, -0.8, 0.0, -0.5, 0.0, 0.0])
	_near(negative.steer, -0.7, "Left steering preserves sign")
	_near(negative.rear, 0.0, "Pushing LY up does not brake")
	_near(negative.clutch, 0.0, "Pushing RY up does not pull clutch")
	var diagonal: float = sqrt(0.5)
	controls = model.process_axes([diagonal, diagonal, 0.0, 0.0, 0.0, 0.0])
	_near(controls.steer, diagonal, "Circular-gate diagonal does not magically reach full steering")
	_near(controls.rear, diagonal, "Circular-gate diagonal does not magically reach full braking")
	controls = model.process_axes([1.0, 1.0, 0.0, 0.0, 0.0, 0.0])
	_near(controls.steer, 1.0, "Square-gate raw input is not radially clamped")
	_near(controls.rear, 1.0, "Square-gate full LY remains observable")
	model.rear_enabled = false
	controls = model.process_axes([0.72, 0.9, 0.0, 0.0, 0.0, 0.0])
	_near(controls.steer, 0.72, "Steering-only baseline leaves steering unchanged")
	_near(controls.rear, 0.0, "Steering-only baseline disables rear output")
	model.rear_enabled = true
	model.steer_deadzone = 0.08
	model.rear_deadzone = 0.15
	controls = model.process_axes([0.04, 0.12, 0.0, 0.0, 0.0, 0.0])
	_near(controls.steer, 0.0, "Steering deadzone rejects small drift")
	_near(controls.rear, 0.0, "Separate brake deadzone rejects accidental downward drift")
	model.centers.assign([0.03, -0.04, 0.0, 0.02, 0.01, 0.02])
	controls = model.process_axes([0.03, -0.04, 0.0, 0.02, 0.01, 0.02])
	_near(controls.steer, 0.0, "Calibrated center zeros steering")
	_near(controls.rear, 0.0, "Calibrated center zeros braking")
	_near(controls.clutch, 0.0, "Calibrated center zeros clutch pull")
	controls = model.process_axes([1.0, 1.0, 0.0, 1.0, 1.0, 1.0])
	_near(controls.steer, 1.0, "Center correction preserves positive endpoint")
	_near(controls.rear, 1.0, "Center correction preserves rear endpoint")
	controls = model.process_axes([-1.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_near(controls.steer, -1.0, "Center correction preserves negative endpoint")
	_near(Model.uncentered_axis(0.5, -0.04), 0.48, "Plot target converts a calibrated positive axis back into raw coordinates")
	_near(Model.uncentered_axis(-0.5, 0.03), -0.485, "Plot target converts a calibrated negative axis back into raw coordinates")
	model.centers.assign([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_zero_deadzones(model)
	model.layout = 1
	controls = model.process_axes([0.2, 0.3, 0.0, 0.7, 0.4, 0.8])
	_near(controls.clutch, 0.4, "Clutch-priority layout maps LT continuously to clutch")
	_near(controls.front, 0.7, "Clutch-priority layout maps RY continuously to front brake")
	_near(controls.rear, 0.3, "New clutch layout preserves left-stick rear brake")
	_near(controls.steer, 0.2, "New clutch layout preserves left-stick steering")
	model.layout = 2
	controls = model.process_axes([0.0, 0.0, 0.0, -0.45, 0.6, 0.8])
	_near(controls.clutch, 0.45, "Upward clutch alternative preserves proportional travel")
	_near(controls.front, 0.6, "Upward clutch alternative keeps front brake on LT")

	var shift_model = Model.new()
	var held_up: Dictionary = {"up": true}
	var clutch_pulled: Dictionary = {"clutch": 0.9}
	shift_model.consume_buttons({"down": true}, clutch_pulled)
	_check(shift_model.gear == 1, "Full downshift from N selects first gear")
	shift_model.consume_buttons({}, clutch_pulled)
	for frame: int in range(180):
		shift_model.consume_buttons(held_up, clutch_pulled)
	_check(shift_model.gear == 2, "Holding RB changes once from first directly to second")
	_check(shift_model.shift_up_count == 1, "Holding RB counts one physical edge")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons(held_up, clutch_pulled)
	_check(shift_model.gear == 3, "Release and repress changes the next gear")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons({"down": true}, clutch_pulled)
	_check(shift_model.gear == 2, "LB downshifts once")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons({"up": true}, {"clutch": 0.3})
	_check(shift_model.gear == 2 and shift_model.blocked_shift_count == 1, "Incomplete clutch pull rejects requested shift")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons({"up": true, "down": true}, clutch_pulled)
	_check(shift_model.gear == 2, "Brief simultaneous bumpers do not shift or select neutral")
	shift_model.suppress_current_buttons(held_up)
	shift_model.consume_buttons(held_up, clutch_pulled)
	_check(shift_model.gear == 2, "Focus/device change suppresses an already-held bumper")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons({"neutral": true}, clutch_pulled)
	_check(shift_model.gear == 2, "Legacy X neutral input is ignored")
	shift_model.consume_buttons({}, clutch_pulled)
	for frame: int in range(40):
		shift_model.consume_buttons({"up": true, "down": true}, clutch_pulled)
	_check(shift_model.gear == 0, "Deliberate held pair selects neutral from second at rest")
	_check(shift_model.neutral_count == 1, "Held pair selects neutral only once")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.consume_buttons({"up": true}, clutch_pulled)
	_check(shift_model.gear == 2, "Full upshift from N selects second gear")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.speed_kph = 30.0
	for frame: int in range(40):
		shift_model.consume_buttons({"up": true, "down": true}, clutch_pulled)
	_check(shift_model.gear == 2, "Neutral gesture is rejected at riding speed")
	shift_model.consume_buttons({}, clutch_pulled)
	shift_model.speed_kph = 0.0
	for frame: int in range(40):
		shift_model.consume_buttons({"up": true, "down": true}, {"clutch": 0.9, "throttle": 0.4})
	_check(shift_model.gear == 2, "Neutral gesture is rejected with throttle open")
	shift_model.require_clutch = false
	_check(shift_model.request_shift(6, 0.0), "Clutch assistance can be enabled for input-only comparison")
	_check(not shift_model.request_shift(6, 0.0), "Gear boundary is stable")
	_check(not shift_model.request_shift(0, 0.9), "Neutral cannot be selected directly from a high gear")

	var low_gear = Model.new()
	var high_gear = Model.new()
	low_gear.gear = 2
	high_gear.gear = 3
	var drivetrain_controls: Dictionary = {"throttle": 0.2, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	for frame: int in range(100):
		low_gear.speed_kph = 60.0
		high_gear.speed_kph = 60.0
		low_gear.step_drivetrain(0.02, drivetrain_controls)
		high_gear.step_drivetrain(0.02, drivetrain_controls)
	_check(low_gear.rpm > high_gear.rpm, "At equal speed, higher gear produces lower linked RPM")
	var released = Model.new()
	released.gear = 2
	released.effective_clutch = 1.0
	for frame: int in range(60):
		released.step_drivetrain(1.0 / 60.0, {"throttle": 0.5, "clutch": 1.0, "front": 0.0, "rear": 0.0})
	_check(released.gear == 2, "Pulling clutch with throttle never changes selected gear to N")
	_check(released.power_state.contains("挡位保留"), "UI state distinguishes clutch disengagement from neutral")
	_near(released.transmitted_torque, 0.0, "Fully disengaged clutch transmits zero torque")
	_near(released.speed_kph, 0.0, "Disengaged clutch does not drive rear wheel")
	var heavy = Model.new()
	var light = Model.new()
	heavy.engine_inertia = 0.55
	light.engine_inertia = 0.14
	for frame: int in range(30):
		heavy.step_drivetrain(0.005, {"throttle": 1.0, "clutch": 1.0, "front": 0.0, "rear": 0.0})
		light.step_drivetrain(0.005, {"throttle": 1.0, "clutch": 1.0, "front": 0.0, "rear": 0.0})
	_check(heavy.rpm < light.rpm, "Greater engine inertia slows RPM rise")
	_check(light.rpm < 5000.0, "Throttle no longer jumps immediately to redline")
	var coupled = Model.new()
	var freewheel = Model.new()
	coupled.gear = 3
	freewheel.gear = 3
	coupled.speed_kph = 80.0
	freewheel.speed_kph = 80.0
	coupled.rpm = 80.0 / 3.6 / 0.31 * Model.RATIOS[3] * 1.8 * 2.6 * 60.0 / TAU
	freewheel.rpm = coupled.rpm
	freewheel.effective_clutch = 1.0
	for frame: int in range(120):
		coupled.step_drivetrain(1.0 / 120.0, {"throttle": 0.0, "clutch": 0.0, "front": 0.0, "rear": 0.0})
		freewheel.step_drivetrain(1.0 / 120.0, {"throttle": 0.0, "clutch": 1.0, "front": 0.0, "rear": 0.0})
	_check(coupled.speed_kph < freewheel.speed_kph, "Engaged clutch retains engine braking")
	var quiet: Vector2 = Feedback.strength(8000.0, 1.0, 1.0, 1.0, 1.0, 0.1, 0.0)
	_check(quiet == Vector2.ZERO, "Zero feedback gain is silent")
	var bounded: Vector2 = Feedback.strength(20000.0, 2.0, 2.0, 2.0, 2.0, 1.0, 5.0)
	_check(bounded.x <= 0.35 and bounded.y <= 0.45, "Feedback model bounds both rumble motors")
	var idle_assist = Model.new()
	idle_assist.set_assistance(true)
	idle_assist.prepare_assisted_start()
	var idle_controls: Dictionary = {"throttle": 0.0, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	# A released trigger, ECU closure, free engine decay and in-gear coast are
	# separate observables. These are prototype response bounds, not BMW specs.
	for assistance: bool in [false, true]:
		var rolloff = Model.new()
		rolloff.set_assistance(assistance)
		rolloff.rpm = 6000.0
		rolloff.ecu_throttle = 1.0
		rolloff.step_drivetrain(0.10, idle_controls)
		_near(rolloff.ecu_throttle, 0.0, "Released ECU request closes within 100 ms")
		_check(rolloff.overrun_fuel_cut, "High-RPM closed throttle enters overrun fuel cut")
		_near(rolloff.idle_support_torque, 0.0, "Idle support cannot hold high free-rev RPM up")
		rolloff.step_drivetrain(0.05, idle_controls)
		_check(rolloff.rpm_rate < -500.0, "Released free engine visibly decelerates rather than hanging")
		for frame: int in range(385):
			rolloff.step_drivetrain(0.01, idle_controls)
		_check(rolloff.rpm < 2000.0 and rolloff.rpm > 1350.0, "6000 RPM free rev returns near idle within four seconds")
		for frame: int in range(400):
			rolloff.step_drivetrain(0.01, idle_controls)
		_check(absf(rolloff.rpm - Model.IDLE_RPM) < 5.0, "Warm idle settles at its target without hanging above idle")
		_check(not rolloff.overrun_fuel_cut, "Overrun fuel cut releases near idle")
		rolloff.rpm = 1200.0
		for frame: int in range(200):
			rolloff.step_drivetrain(0.01, idle_controls)
		_check(absf(rolloff.rpm - Model.IDLE_RPM) < 5.0, "Idle control recovers from below target")
	var cut_hysteresis = Model.new()
	cut_hysteresis.rpm = 2100.0
	cut_hysteresis.step_drivetrain(0.005, idle_controls)
	_check(not cut_hysteresis.overrun_fuel_cut, "Fuel cut does not enter below its upper threshold")
	cut_hysteresis.rpm = 2500.0
	cut_hysteresis.step_drivetrain(0.005, idle_controls)
	cut_hysteresis.rpm = 1900.0
	cut_hysteresis.step_drivetrain(0.005, idle_controls)
	_check(cut_hysteresis.overrun_fuel_cut, "Fuel cut hysteresis avoids toggling at one RPM threshold")
	cut_hysteresis.step_drivetrain(0.005, {"throttle": 0.2, "clutch": 0.0, "front": 0.0, "rear": 0.0})
	_check(not cut_hysteresis.overrun_fuel_cut, "Reopening throttle immediately cancels overrun fuel cut")
	var assisted_coast = Model.new()
	var assisted_freewheel = Model.new()
	for candidate in [assisted_coast, assisted_freewheel]:
		candidate.set_assistance(true)
		candidate.gear = 3
		candidate.speed_kph = 80.0
		candidate.rpm = candidate.linked_rpm(3)
	assisted_freewheel.effective_clutch = 1.0
	for frame: int in range(300):
		assisted_coast.step_drivetrain(0.01, idle_controls)
		assisted_freewheel.step_drivetrain(0.01, {"throttle": 0.0, "clutch": 1.0, "front": 0.0, "rear": 0.0})
	_check(assisted_coast.speed_kph < assisted_freewheel.speed_kph - 3.0, "Assisted closed-throttle coast retains meaningful engine braking")
	_check(absf(assisted_coast.rpm - assisted_coast.linked_rpm(3)) < 30.0, "In-gear roll-off RPM follows wheel speed rather than an idle animation")
	_check(assisted_coast.rpm > 2500.0 and assisted_freewheel.rpm < 2000.0, "Free engine falls faster than road-coupled engine")
	_check(assisted_coast.transmitted_torque < -1.0, "Closed-throttle drivetrain transmits braking torque")
	var fine_step = Model.new()
	var coarse_step = Model.new()
	for candidate in [fine_step, coarse_step]:
		candidate.set_assistance(true)
		candidate.rpm = 6000.0
		candidate.ecu_throttle = 0.5
	for frame: int in range(200):
		fine_step.step_drivetrain(0.005, idle_controls)
	for frame: int in range(20):
		coarse_step.step_drivetrain(0.05, idle_controls)
	_near(fine_step.rpm, coarse_step.rpm, "Roll-off remains consistent across frame rates")
	for selected_gear: int in range(1, 7):
		var stop_times: Array[float] = []
		for rear_amount: float in [0.25, 0.5, 1.0]:
			var rear_stop = Model.new()
			rear_stop.set_assistance(true)
			rear_stop.gear = selected_gear
			rear_stop.speed_kph = 40.0
			rear_stop.rpm = rear_stop.linked_rpm(selected_gear)
			var brake_controls: Dictionary = {"throttle": 0.0, "clutch": 0.0, "front": 0.0, "rear": rear_amount}
			var time_to_stop: float = 15.0
			for frame: int in range(1500):
				rear_stop.step_drivetrain(0.01, brake_controls)
				if rear_stop.speed_kph < 0.05:
					time_to_stop = (frame + 1) * 0.01
					break
			_check(rear_stop.speed_kph < 0.05, "Rear brake %.0f%% stops gear %d without fighting idle" % [rear_amount * 100.0, selected_gear])
			_check(rear_stop.gear == selected_gear, "Braking preserves the rider-selected gear")
			for frame: int in range(200):
				rear_stop.step_drivetrain(0.01, brake_controls)
			_check(rear_stop.speed_kph < 0.05, "Held rear brake keeps the stopped bike at rest")
			stop_times.append(time_to_stop)
		_check(stop_times[0] > stop_times[1] and stop_times[1] > stop_times[2], "More rear lever travel stops sooner in each gear")
	var feather_rear = Model.new()
	feather_rear.set_assistance(true)
	feather_rear.gear = 2
	feather_rear.speed_kph = 10.0
	feather_rear.rpm = Model.IDLE_RPM
	for frame: int in range(1500):
		feather_rear.step_drivetrain(0.01, {"throttle": 0.0, "clutch": 0.0, "front": 0.0, "rear": 0.05})
	_check(feather_rear.speed_kph < 0.05, "A light five-percent rear brake also stops at low speed")
	for frame: int in range(240):
		idle_assist.step_drivetrain(1.0 / 120.0, idle_controls)
	_check(idle_assist.gear == 1, "Electronic mode prepares first without selecting further gears")
	_check(idle_assist.speed_kph < 0.05, "Electronic clutch prevents unattended idle creep at rest")
	_check(idle_assist.effective_clutch > 0.95, "Electronic clutch disengages automatically at rest")
	var launch = Model.new()
	launch.set_assistance(true)
	launch.prepare_assisted_start()
	var launch_controls: Dictionary = {"throttle": 0.45, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	launch.step_drivetrain(0.005, launch_controls)
	_check(launch.ecu_throttle > 0.0 and launch.ecu_throttle < 0.45, "Electronic throttle ramps instead of snapping to trigger position")
	for frame: int in range(600):
		launch.step_drivetrain(1.0 / 120.0, launch_controls)
	_check(launch.speed_kph > 3.0, "Throttle alone launches with automatic half clutch")
	_check(launch.rpm >= 900.0, "Electronic launch retains anti-stall protection")
	_check(launch.gear == 1, "Holding throttle never makes the system shift automatically")
	var automatic_shift = Model.new()
	automatic_shift.set_assistance(true)
	automatic_shift.prepare_assisted_start()
	var shift_controls: Dictionary = {"throttle": 0.5, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	automatic_shift.consume_buttons({"up": true}, shift_controls)
	_check(automatic_shift.pending_gear == 2, "Rider requests assisted upshift without touching clutch")
	_check(automatic_shift.gear == 1, "Assisted shift has a distinct unload phase before engagement")
	automatic_shift.step_drivetrain(0.03, shift_controls)
	_check(automatic_shift.torque_cut, "Assisted upshift briefly interrupts combustion")
	_check(automatic_shift.gear == 1, "Unload phase preserves old gear until engagement point")
	automatic_shift.step_drivetrain(0.04, shift_controls)
	_check(automatic_shift.gear == 2, "Requested gear engages at the defined point")
	_check(automatic_shift.shift_pulse > 0.0, "Actual engagement produces a short feedback pulse")
	for frame: int in range(180):
		automatic_shift.consume_buttons({"up": true}, shift_controls)
		automatic_shift.step_drivetrain(1.0 / 120.0, shift_controls)
	_check(automatic_shift.gear == 2 and automatic_shift.completed_shifts == 1, "Holding shift key completes one assisted gear change")
	_check(automatic_shift.pending_gear == -1, "Assisted shift returns control after recovery")
	var blipper = Model.new()
	blipper.set_assistance(true)
	blipper.gear = 3
	blipper.speed_kph = 60.0
	blipper.rpm = blipper.linked_rpm(3)
	blipper.effective_clutch = 0.0
	_check(blipper.request_shift(2, 0.0), "Manual downshift request is accepted with electronic clutch")
	blipper.step_drivetrain(0.02, idle_controls)
	_check(blipper.ecu_throttle > 0.0, "Downshift auto-blip adds throttle while rider trigger is closed")
	blipper.step_drivetrain(0.3, idle_controls)
	_check(blipper.gear == 2 and blipper.completed_shifts == 1, "Downshift finishes at requested gear")
	var overrev = Model.new()
	overrev.set_assistance(true)
	overrev.gear = 2
	overrev.speed_kph = 110.0
	_check(not overrev.request_shift(1, 0.0), "Electronic mode rejects a downshift that would overrev")
	_check(overrev.gear == 2 and overrev.pending_gear == -1, "Rejected downshift preserves existing gear")
	for frame: int in range(600):
		launch.step_drivetrain(1.0 / 120.0, {"throttle": 0.0, "clutch": 0.0, "front": 0.8, "rear": 0.0})
	_check(launch.speed_kph < 0.05, "Electronic mode stops with brake alone")
	_check(launch.gear == 1 and launch.effective_clutch > 0.95, "Stopping opens clutch without jumping to neutral")
	launch.step_drivetrain(0.2, {"throttle": 0.0, "clutch": 1.0, "front": 0.0, "rear": 0.0})
	_check(launch.manual_clutch_override, "Rider can optionally pull clutch to override assistance")
	launch.step_drivetrain(0.2, idle_controls)
	_check(not launch.manual_clutch_override, "Releasing optional clutch returns to assistance")
	var neutral_assist = Model.new()
	neutral_assist.set_assistance(true)
	neutral_assist.prepare_assisted_start()
	for frame: int in range(60):
		neutral_assist.consume_buttons({"up": true, "down": true}, idle_controls, 1.0 / 60.0)
		neutral_assist.step_drivetrain(1.0 / 60.0, idle_controls)
	_check(neutral_assist.gear == 0, "Deliberate neutral selection works without manual clutch in assisted mode")
	for frame: int in range(120):
		neutral_assist.step_drivetrain(1.0 / 60.0, launch_controls)
	_check(neutral_assist.gear == 0, "Deliberately chosen neutral stays neutral when throttle is applied")

	var main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	main.set_process(false)
	_check(main.model.assist_enabled and main.model.layout == 0, "Updated UI defaults to electronic clutch and trigger front brake")
	_check(main.model.gear == 1, "Default UI starts in a prepared first gear")
	main._change_assistance(1)
	_check(not main.model.assist_enabled and main.model.layout == 1, "Full manual layout remains available")
	main._change_assistance(0)
	_check(main.layout_selector.disabled and main.clutch_check.disabled, "Assisted mode avoids conflicting clutch settings")
	_check(main.vibrating_device == -1, "Automated tests never activate physical rumble")
	var ui_joy_events: int = 0
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			for event: InputEvent in InputMap.action_get_events(action):
				if event is InputEventJoypadMotion or event is InputEventJoypadButton:
					ui_joy_events += 1
	_check(ui_joy_events == 0, "Physical stick cannot navigate UI or change focused deadzone sliders")
	_check(str(OS.get_user_data_dir()).begins_with("D:/"), "Godot runtime user directory is on D drive")
	_check(main.device_id == -1 or Input.get_connected_joypads().has(main.device_id), "Selected input device must actually be connected")
	main._set_source(1)
	main.controls = main.model.process_axes([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	main.rear_check.button_pressed = false
	main._start_rear_test()
	_check(main.model.rear_enabled and main.rear_check.button_pressed, "Rear-brake single test restores a previously disabled brake channel")
	_check(main.rear_test_active and main.model.gear == 2, "Rear-brake test prepares a consistent second gear")
	_near(main.model.speed_kph, 30.0, "Rear-brake test starts from 30 km/h")
	main.controls = main.model.process_axes([0.0, 0.6, 0.0, 0.0, 0.0, 0.0])
	for frame: int in range(1200):
		main.model.step_drivetrain(0.01, main.controls)
		main._update_rear_test(0.01)
	_check(not main.rear_test_active and main.rear_test_status.text.begins_with("已停车"), "Rear-brake test reports a stop from proportional left-stick input")
	main.controls.throttle = 0.3
	main._start_rear_test()
	_check(not main.rear_test_active and main.rear_test_status.text.contains("松开 RT"), "Rear test requires the trigger to be released before setup")
	main.controls.throttle = 0.0
	main._start_rear_test()
	main.controls.front = 0.5
	main._update_rear_test(0.01)
	_check(not main.rear_test_active and main.rear_test_status.text.contains("混入"), "Front braking cannot be reported as a rear-only stop")
	main.model.reset_drivetrain()
	main.model.prepare_assisted_start()
	var quick_key: InputEventKey = InputEventKey.new()
	quick_key.pressed = true
	quick_key.keycode = KEY_E
	_check(main._event_action(quick_key) == "up", "Logical keycode fallback recognizes an injected quick shift key")
	quick_key.echo = true
	_check(main._event_action(quick_key).is_empty(), "Keyboard repeat is not a new shift press")
	main.buttons = {"up": false, "down": false, "start": false}
	main.controls = main.model.process_axes([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	main.queued_presses["up"] = true
	main._apply_queued_presses()
	main.model.consume_buttons(main.buttons, main.controls)
	main.model.step_drivetrain(0.25, main.controls)
	_check(main.model.gear == 2, "A press and release between frames still shifts once")
	_check(main.queued_presses.is_empty(), "Latched short press is consumed once")
	main._set_source(2)
	main.source_selector.select(2)
	main.model.gear = 2
	main.model.rpm = 4000.0
	main.model.speed_kph = 30.0
	main._start_or_next()
	_check(main.model.gear == 2, "Starting a measurement never drops the selected gear to neutral")
	_near(main.model.rpm, 4000.0, "Starting a measurement preserves engine state")
	_near(main.model.speed_kph, 30.0, "Starting a measurement preserves speed state")
	var iterations: int = 0
	while main.recording and iterations < 900:
		main.elapsed += 0.1
		main._read_inputs()
		main.controls = main.model.process_axes(main.raw_axes)
		main.model.consume_buttons(main.buttons, main.controls)
		main.model.step_drivetrain(0.1, main.controls)
		main._update_recording(0.1)
		iterations += 1
	_check(not main.recording, "Guided test finishes all timed stages")
	_check(main.phase_results.size() == 6, "All six guided phases are represented in report")
	_check(main.recorded_samples.size() > 600, "Full generated run produces a useful sample trace")
	var report_path: String = main.saved_report + ".json"
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report_path))
	_check(report["source"] == "generated_replay", "Generated replay is explicitly labeled")
	_check(not report["is_physical_gamepad_measurement"], "Generated data never claims a hardware test")
	_check(report["completion"] == "completed", "Completed report records completion")
	_check(report["settings"]["assist_enabled"], "Report records electronic assistance state")
	_check(report["drivetrain_calibration"] == "v0.4_road_prototype_not_bmw_oem", "Report distinguishes prototype tuning from manufacturer calibration")
	_check(not report["settings"]["automatic_gear_selection"], "Report explicitly records rider-selected gears")
	_check(not report["layout"].has("X"), "Updated reports remove X-neutral binding")
	for channel: String in report["observed_nonzero_levels_of_20"]:
		_check(int(report["observed_nonzero_levels_of_20"][channel]) <= 20, "Observed level buckets stay within the stated 20 bins")
	_check(report["left_stick_outer_envelope_72_sectors"].size() == 72, "Left-stick outer-circle phase exports its measured envelope")
	_check(FileAccess.file_exists(main.saved_report + ".csv"), "Raw samples export to CSV")
	var original_gear: int = int(report["shift_inputs"]["final_gear"])
	var original_deadzone: float = float(report["settings"]["rear_deadzone"])
	main.model.gear = 4
	main.model.rear_deadzone = 0.35
	main.comfort_selector.select(3)
	main._save_snapshot()
	report = JSON.parse_string(FileAccess.get_file_as_string(report_path))
	_check(int(report["shift_inputs"]["final_gear"]) == original_gear, "Post-test inputs do not rewrite frozen gear results")
	_near(float(report["settings"]["rear_deadzone"]), original_deadzone, "Post-test settings do not rewrite frozen test settings")
	_check(report["subjective_comfort"] == "转向受限", "Subjective feedback can be added after measurement")
	_check(report["completion"] == "completed", "Adding feedback preserves original completion status")
	main._set_source(0)
	_check(main.recorded_samples.is_empty() and main.phase_results.is_empty(), "Source change starts a clean session")
	_check(main.session_device.is_empty() and main.frozen_report.is_empty(), "Source change cannot reuse synthetic device/results")
	_check(main._percent_text(0.0, 0.0).begins_with("—"), "Insufficient active input is not presented as zero-percent accidental braking")
	if main.device_id == -1:
		main._start_or_next()
		_check(not main.recording, "Physical test cannot begin without a connected gamepad")
	main.queue_free()
	await process_frame
	var result: Dictionary = {"checks": checks, "failures": failures, "status": "passed" if failures.is_empty() else "failed", "note": "Automated logic and generated-input checks; not an ergonomic evaluation of a physical controller."}
	var result_file: FileAccess = FileAccess.open("res://.runtime/test-results.json", FileAccess.WRITE)
	result_file.store_string(JSON.stringify(result, "\t"))
	result_file.close()
	print("INPUT_LAB_TEST_RESULTS " + JSON.stringify(result))
	quit(0 if failures.is_empty() else 1)

