extends RefCounted

const PATH := "res://.runtime/preferences.json"

static func read(path := PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file != null:
		var values: Variant = JSON.parse_string(file.get_as_text())
		if values is Dictionary:
			return values
	return {}

static func fpv_mode(values: Dictionary, mode_count: int) -> int:
	var value: Variant = values.get("fpv_mode", 0)
	if value is int or value is float:
		if value >= 0 and value < mode_count and value == floorf(float(value)):
			return int(value)
	return 0

static func update(values: Dictionary, path := PATH) -> Error:
	var merged := read(path)
	merged.merge(values, true)
	var target := ProjectSettings.globalize_path(path)
	var error := DirAccess.make_dir_recursive_absolute(target.get_base_dir())
	if error != OK:
		return error
	var temporary := target + ".%d.tmp" % OS.get_process_id()
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	if not file.store_string(JSON.stringify(merged)):
		return ERR_FILE_CANT_WRITE
	file.close()
	return DirAccess.rename_absolute(temporary, target)
