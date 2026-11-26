extends SceneTree
## Reproducible simulated measurements; never operates physical controller motors.
const Model = preload("res://scripts/control_model.gd")
const DT: float = 0.005

func _initialize() -> void:
	var result: Dictionary = {"source": "simulated_drivetrain", "dt_seconds": DT, "free_rev": [], "coast": []}
	var closed: Dictionary = {"throttle": 0.0, "clutch": 0.0, "front": 0.0, "rear": 0.0}
	for assisted: bool in [false, true]:
		for start_rpm: float in [4000.0, 6000.0]:
			var free = Model.new()
			free.set_assistance(assisted)
			free.gear = 0
			free.rpm = start_rpm
			free.ecu_throttle = 0.5 if assisted else 0.0
			var trace: Array = []
			var to_2000: float = -1.0
			var to_1500: float = -1.0
			for step: int in range(12000):
				free.step_drivetrain(DT, closed)
				var time: float = (step + 1) * DT
				if to_2000 < 0.0 and free.rpm <= 2000.0:
					to_2000 = time
				if to_1500 < 0.0 and free.rpm <= 1500.0:
					to_1500 = time
				if step in [19, 99, 199, 399, 599, 999, 1999]:
					trace.append({"t": time, "rpm": free.rpm, "ecu": free.ecu_throttle})
			result.free_rev.append({"assisted": assisted, "start_rpm": start_rpm, "to_2000_s": to_2000, "to_1500_s": to_1500, "end_rpm": free.rpm, "trace": trace})
		for clutch: float in [0.0, 1.0]:
			var coast = Model.new()
			coast.set_assistance(assisted)
			coast.gear = 3
			coast.speed_kph = 80.0
			coast.rpm = coast.linked_rpm(3)
			coast.effective_clutch = clutch
			closed.clutch = clutch
			for step: int in range(600):
				coast.step_drivetrain(DT, closed)
			result.coast.append({"assisted": assisted, "clutch": clutch, "start_kph": 80.0, "after_s": 3.0, "speed_kph": coast.speed_kph, "rpm": coast.rpm})
		closed.clutch = 0.0
	var destination: String = "res://.runtime/response-measurements.json"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--response-output="):
			destination = arg.trim_prefix("--response-output=")
	var file: FileAccess = FileAccess.open(destination, FileAccess.WRITE)
	file.store_string(JSON.stringify(result, "\t"))
	file.close()
	print(JSON.stringify(result))
	quit()
