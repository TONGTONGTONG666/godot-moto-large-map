extends CanvasLayer

const Grade = preload("res://scripts/ride_cinema_grade.gd")
const DEFAULT_SAVE_DIR := "D:/Coast Ride/Photos"
const MIN_FOV := 22.0
const MAX_FOV := 95.0
const MAX_ROLL := 25.0
const MOVE_KEYS := [KEY_W, KEY_A, KEY_S, KEY_D, KEY_Q, KEY_E]

class Guides extends Control:
	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()

	func _draw() -> void:
		var inset := size * Vector2(0.045, 0.075)
		var frame := Rect2(inset, size - 2.0 * inset)
		draw_rect(frame, Color(0.86, 0.93, 1.0, 0.28), false, 1.0)
		for third in [1.0 / 3.0, 2.0 / 3.0]:
			var column: float = frame.position.x + frame.size.x * third
			var row: float = frame.position.y + frame.size.y * third
			var tone := Color(0.86, 0.93, 1.0, 0.2)
			draw_line(Vector2(column, frame.position.y), Vector2(column, frame.end.y), tone, 1.0)
			draw_line(Vector2(frame.position.x, row), Vector2(frame.end.x, row), tone, 1.0)

var _camera: Camera3D
var _grade: Object
var _private_grade: Grade
var _viewport: Viewport
var _save_dir := DEFAULT_SAVE_DIR
var _guides: Guides
var _details: Label
var _help: Label
var _active := false
var _keys := {}
var _dragging := false
var _angles := Vector3.ZERO
var _move_speed := 4.0
var _style := 0
var _saved_style := 0
var _saved_overlay := false
var _saved_transform := Transform3D.IDENTITY
var _saved_fov := 75.0
var _saved_interpolation := Node.PHYSICS_INTERPOLATION_MODE_INHERIT
var _previous_camera: Camera3D
var _saved_paused := false

func _init() -> void:
	layer = 40
	visible = false
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	_build_viewfinder()
	set_process(_active)
	set_process_input(_active)

func setup(camera: Camera3D, cinema_grade: Object, viewport: Viewport, save_dir := "") -> void:
	if _active:
		_leave()
	_camera = camera
	_grade = cinema_grade
	_viewport = viewport
	if _viewport == null and is_instance_valid(_camera):
		_viewport = _camera.get_viewport()
	_save_dir = DEFAULT_SAVE_DIR if save_dir.is_empty() else save_dir

func toggle(bike_focus: Vector3, current_camera_transform: Transform3D) -> bool:
	if _active:
		_leave()
		return false
	if not is_inside_tree() or not is_instance_valid(_camera) or not _camera.is_inside_tree():
		return false
	_saved_transform = _camera.global_transform
	_saved_fov = _camera.fov
	_saved_interpolation = _camera.physics_interpolation_mode
	_previous_camera = _camera.get_viewport().get_camera_3d()
	_saved_paused = get_tree().paused
	_camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_camera.global_transform = current_camera_transform
	_camera.reset_physics_interpolation()
	_camera.fov = clampf(_saved_fov, MIN_FOV, MAX_FOV)
	_camera.make_current()
	_angles = current_camera_transform.basis.orthonormalized().get_euler(EULER_ORDER_YXZ)
	_angles.z = clampf(_angles.z, deg_to_rad(-MAX_ROLL), deg_to_rad(MAX_ROLL))
	_move_speed = clampf(current_camera_transform.origin.distance_to(bike_focus) * 1.4, 3.0, 22.0)
	_prepare_grade()
	_active = true
	visible = true
	_guides.show()
	_help.text = _shortcut_text()
	_update_details()
	set_process(true)
	set_process_input(true)
	get_tree().paused = true
	return true

func is_active() -> bool:
	return _active

func handle_input(event: InputEvent) -> bool:
	if not _active:
		return false
	if not is_instance_valid(_camera):
		_leave()
		return false
	if event is InputEventKey:
		_handle_key(event)
		return true
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				_dragging = event.pressed
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					var direction := -1.0 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0
					_change_fov(direction * 3.0 * maxf(1.0, event.factor))
		return true
	if event is InputEventMouseMotion:
		if _dragging:
			_angles.y = wrapf(_angles.y - event.relative.x * 0.003, -PI, PI)
			_angles.x = clampf(_angles.x - event.relative.y * 0.003, -1.55, 1.55)
			_apply_angles()
		return true
	return false

func step(delta: float) -> void:
	if not _active:
		return
	if not is_instance_valid(_camera):
		_leave()
		return
	var horizontal := float(_keys.has(KEY_D)) - float(_keys.has(KEY_A))
	var vertical := float(_keys.has(KEY_E)) - float(_keys.has(KEY_Q))
	var depth := float(_keys.has(KEY_S)) - float(_keys.has(KEY_W))
	var view := _camera.global_basis.orthonormalized()
	var direction := view.x * horizontal + Vector3.UP * vertical + view.z * depth
	if direction != Vector3.ZERO:
		_camera.global_position += direction.limit_length() * _move_speed * maxf(delta, 0.0)

func capture_photo(override_path := "") -> String:
	if not _active or not is_instance_valid(_viewport) or DisplayServer.get_name() == "headless":
		return ""
	var path: String = override_path
	if path.is_empty():
		var stamp := Time.get_datetime_string_from_system().replace(":", "-")
		path = "海岸骑行-%s-%d.png" % [stamp, Time.get_ticks_usec()]
	if not path.is_absolute_path():
		path = _save_dir.path_join(path)
	if path.get_extension().to_lower() != "png":
		path += ".png"
	path = ProjectSettings.globalize_path(path)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return ""
	var guides_visible := _guides.visible
	_guides.hide()
	RenderingServer.force_draw(false)
	var image := _viewport.get_texture().get_image()
	_guides.visible = guides_visible
	if image == null or image.is_empty() or image.save_png(path) != OK:
		return ""
	return path

func _process(delta: float) -> void:
	step(delta)

func _input(event: InputEvent) -> void:
	if handle_input(event):
		get_viewport().set_input_as_handled()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_keys.clear()
		_dragging = false

func _handle_key(event: InputEventKey) -> void:
	var key := event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
	if key in MOVE_KEYS:
		if event.pressed:
			_keys[key] = true
		else:
			_keys.erase(key)
		return
	if not event.pressed:
		return
	match key:
		KEY_PLUS, KEY_EQUAL, KEY_KP_ADD:
			_change_fov(-3.0)
		KEY_MINUS, KEY_KP_SUBTRACT:
			_change_fov(3.0)
		KEY_Z, KEY_X:
			var change := -2.0 if key == KEY_Z else 2.0
			_angles.z = deg_to_rad(clampf(rad_to_deg(_angles.z) + change, -MAX_ROLL, MAX_ROLL))
			_apply_angles()
			_update_details()
		_:
			if not event.echo:
				_handle_action(key)

func _handle_action(key: Key) -> void:
	match key:
		KEY_P, KEY_ESCAPE:
			_leave()
		KEY_F:
			_style = (_style + 1) % Grade.NAMES.size()
			_select_grade(_style, false)
			_update_details()
		KEY_H:
			_guides.visible = not _guides.visible
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			var path := capture_photo()
			_help.text = "已保存 · " + path.get_file() if not path.is_empty() else "保存失败 · 请检查照片目录"

func _change_fov(amount: float) -> void:
	_camera.fov = clampf(_camera.fov + amount, MIN_FOV, MAX_FOV)
	_update_details()

func _apply_angles() -> void:
	_camera.global_basis = Basis.from_euler(_angles, EULER_ORDER_YXZ)

func _prepare_grade() -> void:
	if not is_instance_valid(_grade) or not _grade.has_method("select") or not "index" in _grade:
		if _private_grade == null:
			_private_grade = Grade.new()
			_private_grade.setup(self)
		_grade = _private_grade
	_saved_style = clampi(int(_grade.get("index")), 0, Grade.CLEAN)
	_saved_overlay = false
	if _grade is Grade and _saved_style != Grade.CLEAN:
		var grade_layer: CanvasLayer = _grade._layer
		_saved_overlay = is_instance_valid(grade_layer) and not grade_layer.visible
	_style = _saved_style
	_select_grade(_style, false)

func _select_grade(style: int, overlay: bool) -> void:
	if not is_instance_valid(_grade):
		return
	if _grade is Grade:
		_grade.select(style, overlay)
	else:
		_grade.call("select", style)

func _leave() -> void:
	_active = false
	visible = false
	set_process(false)
	set_process_input(false)
	_keys.clear()
	_dragging = false
	if is_instance_valid(_camera):
		_camera.global_transform = _saved_transform
		_camera.fov = _saved_fov
		_camera.physics_interpolation_mode = _saved_interpolation
		_camera.reset_physics_interpolation()
		if is_instance_valid(_previous_camera):
			_previous_camera.make_current()
		else:
			_camera.clear_current(false)
	_select_grade(_saved_style, _saved_overlay or _grade == _private_grade)
	get_tree().paused = _saved_paused

func _build_viewfinder() -> void:
	_guides = Guides.new()
	_guides.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_guides)
	_guides.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tray := PanelContainer.new()
	tray.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.035, 0.055, 0.078, 0.8)
	style.border_color = Color(0.68, 0.82, 0.94, 0.29)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 8.0
	style.content_margin_bottom = 8.0
	tray.add_theme_stylebox_override(&"panel", style)
	_guides.add_child(tray)
	tray.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	tray.grow_horizontal = Control.GROW_DIRECTION_BOTH
	tray.grow_vertical = Control.GROW_DIRECTION_BEGIN
	tray.offset_bottom = -22.0
	var lines := VBoxContainer.new()
	lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tray.add_child(lines)
	_details = Label.new()
	_details.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lines.add_child(_details)
	_help = Label.new()
	_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_help.add_theme_color_override(&"font_color", Color("#b6c9d9"))
	_help.add_theme_font_size_override(&"font_size", 13)
	lines.add_child(_help)

func _update_details() -> void:
	var frame_mm := 36.0 if _camera.keep_aspect == Camera3D.KEEP_WIDTH else 24.0
	var focal_length := frame_mm * 0.5 / tan(deg_to_rad(_camera.fov) * 0.5)
	_details.text = "焦距 %d mm     滚转 %+d°     %s" % [
		roundi(focal_length), roundi(rad_to_deg(_angles.z)), Grade.NAMES[_style],
	]

func _shortcut_text() -> String:
	return "WASD / QE 移动   右键旋转   滚轮 / ± 焦距   Z / X 滚转   F 滤镜   H 取景框   空格 / 回车 保存   P / Esc 退出"

func _exit_tree() -> void:
	if _active:
		_leave()
