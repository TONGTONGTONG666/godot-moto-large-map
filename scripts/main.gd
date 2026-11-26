extends Control

const Model = preload("res://scripts/control_model.gd")
const Plot = preload("res://scripts/stick_plot.gd")
const Feedback = preload("res://scripts/feedback_model.gd")
const GearAudio = preload("res://scripts/gear_audio.gd")
const INK: Color = Color("#e6eff7")
const MUTED: Color = Color("#92a7ba")
const CYAN: Color = Color("#48d9c9")
const ORANGE: Color = Color("#ffb26b")
const BLUE: Color = Color("#7ab6ff")
const PINK: Color = Color("#d7a1ff")
const STAGES: Array[Dictionary] = [
	{"name": "01  纯转向 / 误刹检查", "seconds": 12.0, "hint": "左摇杆只做左右转向，尽量保持 Y 轴居中。观察后刹是否被误触；先慢推，再快速左右切换。"},
	{"name": "02  纯后刹 / 转向串扰", "seconds": 10.0, "hint": "左摇杆只向下拉，缓慢经过 25%、50%、75% 后松开。观察是否同时产生左右转向。"},
	{"name": "03  转向 + 后刹 / 稳定保持", "seconds": 12.0, "hint": "跟随橙色目标：保持约 60% 转向 + 50% 后刹，左右各做一轮。看能否稳定停在目标附近。"},
	{"name": "04  外圈行程 / 斜向上限", "seconds": 12.0, "hint": "沿左摇杆外圈缓慢转两圈，尤其停留在左下、右下。圆圈只是参考；观察实测轮廓，以及斜向能否同时达到满转向和满后刹。"},
	{"name": "05  四项连续控制", "seconds": 14.0, "hint": "根据上方当前布局，分别缓慢改变油门、前刹、后刹和离合，再尝试同时保持。此处只测试输入，不代表实际骑行动作。"},
	{"name": "06  换挡 / 离合与空挡", "seconds": 16.0, "hint": "拉离合 ≥60%，在 N 按 LB 入 1 挡；RB 升挡、LB 降挡。回 N：在 1/2 挡、车速 <5、松油门时，两换挡键一起保持 0.45 秒。拉离合本身不改挡位。"},
]

var model = Model.new()
var stick_plot: Control
var source_selector: OptionButton
var device_selector: OptionButton
var device_status: Label
var raw_label: Label
var left_detail: Label
var gear_label: Label
var rpm_label: Label
var rpm_response_label: Label
var rear_test_status: Label
var rear_test_active: bool = false
var rear_test_elapsed: float = 0.0
var rear_test_peak: float = 0.0
var shift_label: Label
var power_label: Label
var binding_hint: Label
var layout_selector: OptionButton
var feedback_check: CheckButton
var feedback_slider: HSlider
var feedback_value: Label
var feedback_button: Button
var stage_title: Label
var stage_hint: Label
var report_status: Label
var stats_label: Label
var stage_progress: ProgressBar
var rpm_bar: ProgressBar
var start_button: Button
var stop_button: Button
var calibrate_button: Button
var comfort_selector: OptionButton
var steer_slider: HSlider
var rear_slider: HSlider
var steer_value: Label
var rear_value: Label
var rear_check: CheckButton
var clutch_check: CheckButton
var channels: Dictionary = {}
var steer_bar: ProgressBar
var steer_number: Label
var source_mode: int = 0
var device_id: int = -1
var device_ids: Array[int] = []
var refresh_clock: float = 0.0
var elapsed: float = 0.0
var raw_axes: Array = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
var controls: Dictionary = {}
var buttons: Dictionary = {}
var suppress_buttons: bool = true
var recording: bool = false
var stage_index: int = 0
var stage_elapsed: float = 0.0
var session_elapsed: float = 0.0
var recorded_samples: Array[Array] = []
var sample_clock: float = 0.0
var session_stats: Dictionary = {}
var phase_results: Array[Dictionary] = []
var session_device: Dictionary = {}
var calibrating: bool = false
var calibration_time: float = 0.0
var calibration_rows: Array[Array] = []
var root_path: String = ""
var capture_path: String = ""
var capture_done: bool = false
var smoke_test: bool = false
var frames: int = 0
var saved_report: String = ""
var frozen_report: Dictionary = {}
var last_focus: bool = true
var testing: bool = false
var left_envelope: Array[float] = []
var feedback_clock: float = 0.0
var feedback_gain: float = 0.55
var feedback_enabled: bool = true
var feedback_test_remaining: float = 0.0
var vibrating_device: int = -1
var mode_selector: OptionButton
var sound_check: CheckButton
var ecu_label: Label
var gear_audio: AudioStreamPlayer
var manual_layout: int = 1
var mode_initialized: bool = false
var queued_presses: Dictionary = {}

func _ready() -> void:
	testing = OS.get_cmdline_user_args().has("--testing")
	root_path = ProjectSettings.globalize_path("res://").trim_suffix("/")
	DirAccess.make_dir_recursive_absolute(root_path.path_join(".runtime/logs"))
	DirAccess.make_dir_recursive_absolute(root_path.path_join("recordings"))
	get_window().title = "Moto Control Lab · v0.4 收油响应 / 手动选挡"
	get_window().min_size = Vector2i(1100, 760)
	_configure_ui_input()
	_apply_theme()
	_build_interface()
	gear_audio = GearAudio.new()
	add_child(gear_audio)
	_change_assistance(0)
	_load_preferences()
	if model.assist_enabled:
		model.prepare_assisted_start()
	_reset_stats()
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_refresh_devices()
	controls = model.process_axes(raw_axes)
	for argument: String in OS.get_cmdline_user_args():
		if argument == "--demo":
			source_selector.select(2)
			_set_source(2)
		elif argument == "--smoke-test":
			smoke_test = true
		elif argument.begins_with("--capture="):
			capture_path = argument.trim_prefix("--capture=")
	_write_probe()

func _configure_ui_input() -> void:
	# The stick under measurement must never move a focused slider or navigate UI.
	# A is handled once by the model, not again by the built-in ui_accept action.
	for action: StringName in InputMap.get_actions():
		if not String(action).begins_with("ui_"):
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadButton or event is InputEventJoypadMotion:
				InputMap.action_erase_event(action, event)
			elif action == &"ui_accept" and event is InputEventKey:
				if event.keycode == KEY_SPACE or event.physical_keycode == KEY_SPACE:
					InputMap.action_erase_event(action, event)

func _apply_theme() -> void:
	var app_theme: Theme = Theme.new()
	var font: SystemFont = SystemFont.new()
	font.font_names = PackedStringArray(["Microsoft YaHei UI", "Microsoft YaHei", "Noto Sans CJK SC"])
	app_theme.default_font = font
	app_theme.default_font_size = 17
	app_theme.set_color("font_color", "Label", INK)
	app_theme.set_color("font_color", "Button", INK)
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var style: StyleBoxFlat = _box(Color("#1a2b3b") if state != "hover" else Color("#294355"), 7)
		style.content_margin_left = 13
		style.content_margin_right = 13
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		if state == "pressed":
			style.bg_color = Color("#245146")
		if state == "disabled":
			style.bg_color = Color("#14202c")
		app_theme.set_stylebox(state, "Button", style)
	app_theme.set_stylebox("normal", "OptionButton", _box(Color("#1a2b3b"), 7))
	app_theme.set_stylebox("hover", "OptionButton", _box(Color("#294355"), 7))
	theme = app_theme

func _box(color: Color, radius: int = 12) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	return style

func _label(text: String, font_size: int = 17, color: Color = INK) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _spacer(parent: Node) -> void:
	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(spacer)

func _card(parent: Node, title: String) -> VBoxContainer:
	var panel: PanelContainer = PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(Color("#111e2c")))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	var margin: MarginContainer = MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	panel.add_child(margin)
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 9)
	margin.add_child(column)
	if not title.is_empty():
		column.add_child(_label(title, 21))
	return column

func _progress(color: Color, height: float = 10.0) -> ProgressBar:
	var progress: ProgressBar = ProgressBar.new()
	progress.min_value = 0.0
	progress.max_value = 1.0
	progress.show_percentage = false
	progress.custom_minimum_size.y = height
	progress.add_theme_stylebox_override("background", _box(Color("#223346"), 4))
	progress.add_theme_stylebox_override("fill", _box(color, 4))
	return progress

func _button(text: String, callable: Callable) -> Button:
	var button: Button = Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(callable)
	return button

func _build_interface() -> void:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var outer: MarginContainer = MarginContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side: String in ["left", "right", "top", "bottom"]:
		outer.add_theme_constant_override("margin_" + side, 24)
	scroll.add_child(outer)
	var root: VBoxContainer = VBoxContainer.new()
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_theme_constant_override("separation", 14)
	outer.add_child(root)

	var heading: HBoxContainer = HBoxContainer.new()
	root.add_child(heading)
	var title_column: VBoxContainer = VBoxContainer.new()
	heading.add_child(title_column)
	title_column.add_child(_label("MOTO  /  INPUT LAB", 13, CYAN))
	title_column.add_child(_label("手柄输入实验室", 30))
	_spacer(heading)
	var build_label: Label = _label("GODOT 4.7.2 STABLE\n左摇杆专项 · 原始数据保留", 15, MUTED)
	build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	heading.add_child(build_label)

	var toolbar: HBoxContainer = HBoxContainer.new()
	toolbar.add_theme_constant_override("separation", 12)
	root.add_child(toolbar)
	source_selector = OptionButton.new()
	source_selector.focus_mode = Control.FOCUS_NONE
	for source: String in ["实体手柄", "键盘演示 · 非连续输入", "自动回放 · 非实体数据"]:
		source_selector.add_item(source)
	source_selector.custom_minimum_size.x = 235
	source_selector.item_selected.connect(_set_source)
	toolbar.add_child(source_selector)
	device_selector = OptionButton.new()
	device_selector.focus_mode = Control.FOCUS_NONE
	device_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	device_selector.item_selected.connect(_select_device)
	toolbar.add_child(device_selector)
	calibrate_button = _button("中心校准 · 2 秒", _begin_calibration)
	toolbar.add_child(calibrate_button)
	device_status = _label("正在检查手柄…", 16, MUTED)
	root.add_child(device_status)
	var mode_row: HBoxContainer = HBoxContainer.new()
	mode_row.add_theme_constant_override("separation", 12)
	root.add_child(mode_row)
	mode_row.add_child(_label("驾驶模式", 15, MUTED))
	mode_selector = OptionButton.new()
	mode_selector.focus_mode = Control.FOCUS_NONE
	mode_selector.add_item("电子辅助 · 自动离合 / 自己换挡")
	mode_selector.add_item("全手动 · 自己控制离合和换挡")
	mode_selector.item_selected.connect(_change_assistance)
	mode_row.add_child(mode_selector)
	ecu_label = _label("RT 油门 / LT 前刹 / LB 降挡 / RB 升挡", 15, CYAN)
	ecu_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mode_row.add_child(ecu_label)
	sound_check = CheckButton.new()
	sound_check.focus_mode = Control.FOCUS_NONE
	sound_check.text = "换挡声"
	sound_check.button_pressed = true
	mode_row.add_child(sound_check)
	var binding_row: HBoxContainer = HBoxContainer.new()
	binding_row.add_theme_constant_override("separation", 12)
	root.add_child(binding_row)
	binding_row.add_child(_label("控制布局", 15, MUTED))
	layout_selector = OptionButton.new()
	layout_selector.focus_mode = Control.FOCUS_NONE
	layout_selector.add_item("离合优先 · LT 离合 / 右摇杆↓前刹", 1)
	layout_selector.add_item("前刹优先 · LT 前刹 / 右摇杆↓离合", 0)
	layout_selector.add_item("上推离合 · LT 前刹 / 右摇杆↑离合", 2)
	layout_selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout_selector.item_selected.connect(func(index: int) -> void: _change_layout(layout_selector.get_item_id(index)))
	binding_row.add_child(layout_selector)
	feedback_check = CheckButton.new()
	feedback_check.focus_mode = Control.FOCUS_NONE
	feedback_check.text = "振动反馈"
	feedback_check.button_pressed = true
	feedback_check.toggled.connect(_set_feedback_enabled)
	binding_row.add_child(feedback_check)
	feedback_slider = HSlider.new()
	feedback_slider.focus_mode = Control.FOCUS_NONE
	feedback_slider.min_value = 0.0
	feedback_slider.max_value = 1.0
	feedback_slider.step = 0.05
	feedback_slider.value = feedback_gain
	feedback_slider.custom_minimum_size.x = 100
	feedback_slider.value_changed.connect(_change_feedback_gain)
	binding_row.add_child(feedback_slider)
	feedback_value = _label("55%", 15)
	binding_row.add_child(feedback_value)
	feedback_button = _button("试震动 · 0.4秒", _test_vibration)
	binding_row.add_child(feedback_button)

	var settings: HBoxContainer = HBoxContainer.new()
	settings.add_theme_constant_override("separation", 12)
	root.add_child(settings)
	settings.add_child(_label("转向死区", 15, MUTED))
	steer_slider = HSlider.new()
	steer_slider.focus_mode = Control.FOCUS_NONE
	steer_slider.min_value = 0.0
	steer_slider.max_value = 0.30
	steer_slider.step = 0.01
	steer_slider.value = model.steer_deadzone
	steer_slider.custom_minimum_size.x = 120
	steer_slider.value_changed.connect(_change_steer_deadzone)
	settings.add_child(steer_slider)
	steer_value = _label("8%", 15)
	steer_value.custom_minimum_size.x = 44
	settings.add_child(steer_value)
	settings.add_child(_label("后刹死区", 15, MUTED))
	rear_slider = HSlider.new()
	rear_slider.focus_mode = Control.FOCUS_NONE
	rear_slider.min_value = 0.0
	rear_slider.max_value = 0.45
	rear_slider.step = 0.01
	rear_slider.value = model.rear_deadzone
	rear_slider.custom_minimum_size.x = 120
	rear_slider.value_changed.connect(_change_rear_deadzone)
	settings.add_child(rear_slider)
	rear_value = _label("15%", 15)
	rear_value.custom_minimum_size.x = 44
	settings.add_child(rear_value)
	rear_check = CheckButton.new()
	rear_check.focus_mode = Control.FOCUS_NONE
	rear_check.text = "左 Y 后刹：开"
	rear_check.button_pressed = true
	rear_check.toggled.connect(_toggle_rear)
	settings.add_child(rear_check)
	clutch_check = CheckButton.new()
	clutch_check.focus_mode = Control.FOCUS_NONE
	clutch_check.text = "换挡要求离合"
	clutch_check.button_pressed = true
	clutch_check.toggled.connect(_toggle_clutch_requirement)
	settings.add_child(clutch_check)
	_spacer(settings)

	var body: HBoxContainer = HBoxContainer.new()
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)
	var left: VBoxContainer = _card(body, "左摇杆专项  /  转向 × 后刹")
	left.get_parent().get_parent().size_flags_stretch_ratio = 1.2
	var axis_legend: Label = _label("左右 = 转向     向下 = 后刹     向上留空", 16, MUTED)
	left.add_child(axis_legend)
	stick_plot = Plot.new()
	stick_plot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(stick_plot)
	raw_label = _label("RAW  X +0.000   Y +0.000", 18, CYAN)
	left.add_child(raw_label)
	var steer_row: HBoxContainer = HBoxContainer.new()
	left.add_child(steer_row)
	steer_row.add_child(_label("左转 −", 15, MUTED))
	steer_bar = _progress(BLUE, 14)
	steer_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	steer_bar.value = 0.5
	steer_row.add_child(steer_bar)
	steer_row.add_child(_label("+ 右转", 15, MUTED))
	steer_number = _label("0%", 16)
	steer_number.custom_minimum_size.x = 68
	steer_row.add_child(steer_number)
	left_detail = _label("青点：原始位置   绿点：实测外圈   橙线：后刹起效阈值", 14, MUTED)
	left_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(left_detail)

	var right: VBoxContainer = _card(body, "四项连续控制")
	_add_channel(right, "throttle", "油门", "RT", CYAN)
	_add_channel(right, "front", "前刹", "LT", ORANGE)
	_add_channel(right, "rear", "后刹", "左摇杆 ↓", BLUE)
	_add_channel(right, "clutch", "离合拉入", "右摇杆 ↓ · 0% 结合 / 100% 分离", PINK)
	var separator: HSeparator = HSeparator.new()
	right.add_child(separator)
	var gear_row: HBoxContainer = HBoxContainer.new()
	right.add_child(gear_row)
	gear_label = _label("N", 48, CYAN)
	gear_label.custom_minimum_size.x = 75
	gear_row.add_child(gear_label)
	var rpm_column: VBoxContainer = VBoxContainer.new()
	rpm_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gear_row.add_child(rpm_column)
	rpm_label = _label("1,400 RPM  /  0.0 km/h", 20)
	rpm_column.add_child(rpm_label)
	rpm_bar = _progress(ORANGE, 10)
	rpm_bar.max_value = 11000
	rpm_column.add_child(rpm_bar)
	rpm_response_label = _label("收油及时响应 · 接近怠速稳转", 13, MUTED)
	rpm_column.add_child(rpm_response_label)
	power_label = _label("N · 真空挡，变速箱未连接", 16, ORANGE)
	power_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(power_label)
	shift_label = _label(model.last_shift, 15, MUTED)
	shift_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(shift_label)
	binding_hint = _label("LB 降挡 / N入1   RB 升挡 / N入2   两键保持选 N", 15, INK)
	binding_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(binding_hint)
	var rear_test_row: HBoxContainer = HBoxContainer.new()
	right.add_child(rear_test_row)
	rear_test_row.add_child(_button("后刹单测 · 30 km/h", _start_rear_test))
	rear_test_status = _label("松 RT，再下拉左摇杆", 14, BLUE)
	rear_test_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rear_test_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rear_test_row.add_child(rear_test_status)

	var guided: VBoxContainer = _card(root, "")
	var guided_heading: HBoxContainer = HBoxContainer.new()
	guided.add_child(guided_heading)
	stage_title = _label("左摇杆优先 · 6 项引导测试 / 约 76 秒", 21)
	guided_heading.add_child(stage_title)
	_spacer(guided_heading)
	start_button = _button("开始专项  /  A", _start_or_next)
	guided_heading.add_child(start_button)
	stop_button = _button("结束并保存", _stop_and_save)
	stop_button.disabled = true
	guided_heading.add_child(stop_button)
	stage_hint = _label("连接手柄，松开摇杆与扳机做中心校准。先测默认布局，再关闭“左 Y 后刹”做转向对照；调节死区后可重新测试。", 17, MUTED)
	stage_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guided.add_child(stage_hint)
	stage_progress = _progress(CYAN, 7)
	guided.add_child(stage_progress)
	stats_label = _label("误刹、转向串扰、斜向共同输出与四轴变化级数，将在测试中记录。", 15, MUTED)
	stats_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	guided.add_child(stats_label)
	var feedback_row: HBoxContainer = HBoxContainer.new()
	guided.add_child(feedback_row)
	feedback_row.add_child(_label("你的手感评价", 15, MUTED))
	comfort_selector = OptionButton.new()
	comfort_selector.focus_mode = Control.FOCUS_NONE
	for feedback: String in ["尚未评价", "顺手", "容易误刹", "转向受限", "同时控制困难"]:
		comfort_selector.add_item(feedback)
	feedback_row.add_child(comfort_selector)
	feedback_row.add_child(_button("保存当前记录", _save_snapshot))
	report_status = _label("记录保存在 D 盘项目的 recordings 文件夹", 14, MUTED)
	report_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	report_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback_row.add_child(report_status)
	var footer: Label = _label("振动是触感提示，不会改变摇杆弹簧阻力。键盘演示：← → 转向 / ↓ 后刹 / W 油门 / S 前刹 / C 离合 / Q E 换挡（一起保持选 N）/ 空格开始。", 13, MUTED)
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(footer)

func _add_channel(parent: Node, key: String, title: String, binding: String, color: Color) -> void:
	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 5)
	parent.add_child(column)
	var row: HBoxContainer = HBoxContainer.new()
	column.add_child(row)
	row.add_child(_label(title, 18))
	var binding_label: Label = _label("  " + binding, 14, MUTED)
	row.add_child(binding_label)
	_spacer(row)
	var number: Label = _label("0%", 20, color)
	row.add_child(number)
	var bar: ProgressBar = _progress(color, 12)
	column.add_child(bar)
	channels[key] = {"number": number, "bar": bar, "binding": binding_label}

func _process(delta: float) -> void:
	delta = minf(delta, 0.10)
	elapsed += delta
	refresh_clock += delta
	frames += 1
	if refresh_clock >= 0.5:
		refresh_clock = 0.0
		_refresh_devices()
	var focused: bool = get_window().has_focus()
	if focused != last_focus:
		suppress_buttons = true
		last_focus = focused
	_read_inputs()
	controls = model.process_axes(raw_axes)
	if suppress_buttons:
		model.suppress_current_buttons(buttons)
		queued_presses.clear()
		suppress_buttons = false
	else:
		_apply_queued_presses()
	var gear_before: int = model.gear
	var edges: Array[String] = model.consume_buttons(buttons, controls, delta)
	if "start" in edges:
		_start_or_next()
	model.step_drivetrain(delta, controls)
	_update_rear_test(delta)
	if model.gear != gear_before and not testing and source_mode != 2 and sound_check.button_pressed:
		gear_audio.play_shift(gear_before, model.gear)
	_update_haptics(delta)
	if calibrating:
		_update_calibration(delta)
	stick_plot.steer_deadzone = model.steer_deadzone
	stick_plot.rear_deadzone = model.rear_deadzone
	stick_plot.center_point = Vector2(model.centers[0], model.centers[1])
	stick_plot.rear_enabled = model.rear_enabled
	stick_plot.add_sample(Vector2(float(raw_axes[0]), float(raw_axes[1])), delta)
	_update_display()
	if recording:
		_update_recording(delta)
	if not capture_done and not capture_path.is_empty() and elapsed > 1.5:
		capture_done = true
		_capture_viewport()
	if smoke_test and frames >= 120:
		_write_probe()
		print("INPUT_LAB_SMOKE_OK " + JSON.stringify({"engine": Engine.get_version_info().string, "device_count": device_ids.size(), "source": _source_name(), "project": root_path, "user_data": OS.get_user_data_dir()}))
		get_tree().quit(0)

func _input(event: InputEvent) -> void:
	if not get_window().has_focus():
		return
	var action: String = _event_action(event)
	if not action.is_empty():
		queued_presses[action] = true

func _event_action(event: InputEvent) -> String:
	if source_mode == 0 and event is InputEventJoypadButton:
		if event.device != device_id or not event.pressed:
			return ""
		return {JOY_BUTTON_RIGHT_SHOULDER: "up", JOY_BUTTON_LEFT_SHOULDER: "down", JOY_BUTTON_A: "start"}.get(event.button_index, "")
	if source_mode == 1 and event is InputEventKey:
		if not event.pressed or event.echo:
			return ""
		var code: Key = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		return {KEY_E: "up", KEY_Q: "down", KEY_SPACE: "start"}.get(code, "")
	return ""

func _apply_queued_presses() -> void:
	for action: String in queued_presses:
		# Preserve a real down edge even if up already arrived in this frame.
		buttons[action] = true
		model.previous_buttons[action] = false
	queued_presses.clear()

func _read_inputs() -> void:
	raw_axes = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	buttons = {"up": false, "down": false, "start": false}
	if source_mode == 0:
		if device_id < 0 or not Input.get_connected_joypads().has(device_id) or not get_window().has_focus():
			return
		for axis: int in range(6):
			raw_axes[axis] = Input.get_joy_axis(device_id, axis as JoyAxis)
		buttons = {
			"up": Input.is_joy_button_pressed(device_id, JOY_BUTTON_RIGHT_SHOULDER),
			"down": Input.is_joy_button_pressed(device_id, JOY_BUTTON_LEFT_SHOULDER),
			"start": Input.is_joy_button_pressed(device_id, JOY_BUTTON_A),
		}
	elif source_mode == 1:
		if not get_window().has_focus():
			return
		var keyboard_front: float = float(Input.is_physical_key_pressed(KEY_S))
		var keyboard_clutch: float = float(Input.is_physical_key_pressed(KEY_C))
		var keyboard_ry: float = keyboard_clutch if model.layout == 0 else (-keyboard_clutch if model.layout == 2 else keyboard_front)
		var keyboard_lt: float = keyboard_clutch if model.layout == 1 else keyboard_front
		raw_axes = [
			float(Input.is_physical_key_pressed(KEY_RIGHT)) - float(Input.is_physical_key_pressed(KEY_LEFT)),
			float(Input.is_physical_key_pressed(KEY_DOWN)),
			0.0, keyboard_ry,
			keyboard_lt, float(Input.is_physical_key_pressed(KEY_W)),
		]
		buttons = {
			"up": Input.is_physical_key_pressed(KEY_E),
			"down": Input.is_physical_key_pressed(KEY_Q),
			"start": Input.is_physical_key_pressed(KEY_SPACE),
		}
	else:
		raw_axes = [
			sin(elapsed * 0.8) * 0.68, maxf(0.0, cos(elapsed * 0.8)) * 0.65,
			0.0, (sin(elapsed * 0.62) + 1.0) * 0.48,
			(sin(elapsed * 0.55 + 1.2) + 1.0) * 0.35, (sin(elapsed * 0.37) + 1.0) * 0.45,
		]
		buttons["up"] = fmod(elapsed, 4.0) < 0.12
		buttons["down"] = fmod(elapsed + 1.5, 7.0) < 0.12

func _start_rear_test() -> void:
	if not model.assist_enabled:
		rear_test_status.text = "请先切到电子辅助模式单测"
		return
	if recording:
		_finish_run("rear_brake_test_started")
	if source_mode == 0 and (device_id < 0 or not Input.get_connected_joypads().has(device_id)):
		rear_test_status.text = "先连接手柄"
		return
	if source_mode == 2:
		rear_test_status.text = "请用实体手柄或键盘测试"
		return
	if float(controls.get("throttle", 0.0)) > 0.02:
		rear_test_status.text = "先完全松开 RT，再点单测"
		return
	if not model.rear_enabled:
		rear_check.button_pressed = true
	model.reset_drivetrain()
	model.gear = 2
	model.speed_kph = 30.0
	model.rpm = model.linked_rpm(2)
	rear_test_elapsed = 0.0
	rear_test_peak = 0.0
	rear_test_active = true
	rear_test_status.text = "已设 2 挡 / 30 km/h，松 RT、LT，下拉左摇杆"

func _update_rear_test(delta: float) -> void:
	if not rear_test_active:
		return
	if source_mode == 0 and (device_id < 0 or not Input.get_connected_joypads().has(device_id)):
		rear_test_active = false
		rear_test_status.text = "手柄断开，请连接后重新单测"
		return
	if not get_window().has_focus() and not testing:
		rear_test_active = false
		rear_test_status.text = "窗口失焦，请激活测试窗口后重测"
		return
	rear_test_elapsed += delta
	rear_test_peak = maxf(rear_test_peak, float(controls["rear"]))
	if float(controls["throttle"]) > 0.02 or float(controls["front"]) > 0.02 or float(controls["clutch"]) > 0.08:
		rear_test_active = false
		rear_test_status.text = "混入油门、前刹或离合，请松开后重测"
	elif model.gear != 2 or model.pending_gear >= 0:
		rear_test_active = false
		rear_test_status.text = "挡位已改变，请重新单测"
	elif model.speed_kph < 0.1:
		rear_test_active = false
		rear_test_status.text = "已停车 %.1f 秒 · 后刹峰值 %.0f%%" % [rear_test_elapsed, rear_test_peak * 100.0]
	elif rear_test_elapsed > 20.0:
		rear_test_active = false
		rear_test_status.text = "本轮结束 · 后刹峰值 %.0f%%，可重测" % (rear_test_peak * 100.0)
	else:
		rear_test_status.text = "后刹 %.0f%% · %.1f km/h · %.1f 秒" % [float(controls["rear"]) * 100.0, model.speed_kph, rear_test_elapsed]

func _update_display() -> void:
	raw_label.text = "RAW  X %+.3f   Y %+.3f     /     RX %+.2f  RY %+.2f" % [raw_axes[0], raw_axes[1], raw_axes[2], raw_axes[3]]
	steer_bar.value = (float(controls["steer"]) + 1.0) * 0.5
	steer_number.text = "%+.0f%%" % (float(controls["steer"]) * 100.0)
	for key: String in channels:
		channels[key]["bar"].value = float(controls[key])
		channels[key]["number"].text = "%.0f%%" % (float(controls[key]) * 100.0)
	if not model.rear_enabled:
		channels["rear"]["number"].text = "已关闭"
	gear_label.text = "N" if model.gear == 0 else str(model.gear)
	rpm_label.text = "%d RPM  /  %.1f km/h" % [roundi(model.rpm), model.speed_kph]
	rpm_response_label.text = "转速变化 %+.0f RPM/秒 · %s" % [model.rpm_rate, "收油断油" if model.overrun_fuel_cut else "怠速保护开启"]
	rpm_bar.value = model.rpm
	shift_label.text = model.last_shift
	power_label.text = model.power_state
	if model.assist_enabled:
		ecu_label.text = "油门请求 %.0f%% → ECU %.0f%% · 电子离合 %.0f%%" % [float(controls["throttle"]) * 100.0, model.ecu_throttle * 100.0, model.effective_clutch * 100.0]
	else:
		ecu_label.text = "全手动离合 · 挡位由你选择"
	feedback_button.disabled = testing or source_mode != 0 or device_id < 0 or calibrating
	calibrate_button.disabled = source_mode != 0 or device_id < 0 or recording or calibrating
	start_button.disabled = (source_mode == 0 and device_id < 0) or calibrating
	if calibrating:
		device_status.text = "中心校准中 %.1f 秒 · 请完全松开摇杆和扳机" % maxf(0.0, 2.0 - calibration_time)
		device_status.add_theme_color_override("font_color", ORANGE)
	elif source_mode != 0:
		device_status.text = "● " + ("键盘演示：只能验证逻辑，不能判断连续性或实体手感。" if source_mode == 1 else "自动回放：全部为生成的数据，不是你的实体手柄测量。")
		device_status.add_theme_color_override("font_color", ORANGE)
	elif device_id < 0:
		device_status.text = "○ 尚未检测到实体手柄 · 接上 USB / 蓝牙手柄后会自动识别"
		device_status.add_theme_color_override("font_color", MUTED)
	elif not get_window().has_focus():
		device_status.text = "○ 测试窗口未激活 · 输入已清零，引导计时暂停"
		device_status.add_theme_color_override("font_color", ORANGE)
	else:
		var rumble_description: String = "震动能力待确认"
		if Input.has_method("has_joy_vibration"):
			rumble_description = "驱动报告支持震动" if bool(Input.call("has_joy_vibration", device_id)) else "驱动未报告震动支持"
		device_status.text = "● " + Input.get_joy_name(device_id) + "   /   " + rumble_description + " · 振动不等于物理阻力"
		device_status.add_theme_color_override("font_color", CYAN)

func _refresh_devices() -> void:
	var found: Array[int] = []
	for id: int in Input.get_connected_joypads():
		found.append(id)
	if found == device_ids and device_selector.item_count > 0:
		return
	var old_device: int = device_id
	if recording and source_mode == 0 and not found.has(device_id):
		_finish_run("device_disconnected")
	device_ids = found
	device_selector.clear()
	if found.is_empty():
		device_selector.add_item("等待手柄连接")
		device_selector.disabled = true
		device_id = -1
	else:
		device_selector.disabled = source_mode != 0
		for id: int in found:
			device_selector.add_item("%s  /  #%d" % [Input.get_joy_name(id), id])
			device_selector.set_item_metadata(device_selector.item_count - 1, id)
		device_id = old_device if found.has(old_device) else found[0]
		device_selector.select(found.find(device_id))
	if old_device != device_id:
		model.centers.assign([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		_reset_powertrain()
		calibrating = false
		suppress_buttons = true
		stick_plot.clear_history()
		_clear_session()

func _on_joy_connection_changed(_id: int, _connected: bool) -> void:
	_refresh_devices()
	_write_probe()

func _select_device(index: int) -> void:
	_stop_haptics()
	if recording:
		_finish_run("device_changed")
	device_id = int(device_selector.get_item_metadata(index))
	model.centers.assign([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_reset_powertrain()
	suppress_buttons = true
	calibrating = false
	stick_plot.clear_history()
	_clear_session()

func _set_source(index: int) -> void:
	_stop_haptics()
	if recording:
		_finish_run("source_changed")
	source_mode = index
	model.centers.assign([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	_reset_powertrain()
	suppress_buttons = true
	calibrating = false
	stick_plot.clear_history()
	device_selector.disabled = index != 0 or device_id < 0
	_clear_session()

func _reset_powertrain() -> void:
	model.reset_drivetrain()
	if model.assist_enabled:
		model.prepare_assisted_start()

func _clear_session() -> void:
	queued_presses.clear()
	rear_test_active = false
	rear_test_status.text = "松 RT，再下拉左摇杆"
	_reset_stats()
	session_elapsed = 0.0
	phase_results.clear()
	recorded_samples.clear()
	session_device.clear()
	frozen_report.clear()
	left_envelope.clear()
	saved_report = ""
	stick_plot.show_target = false
	stage_title.text = "左摇杆优先 · 6 项引导测试 / 约 76 秒"
	stage_hint.text = "先测默认布局，再关闭“左 Y 后刹”做转向对照。改变输入源或设备后单独记录，避免混合数据。"
	if model.assist_enabled:
		stage_hint.text = "直接 RT 加油起步，RB 升挡、LB 降挡；程序自动离合，不必捏离合。保持每次升降挡的转速变化与短促反馈。A 可开始左摇杆专项记录。"
	stage_progress.value = 0.0
	start_button.text = "开始专项  /  A"
	stats_label.text = "误刹、转向串扰、斜向共同输出与四轴变化级数，将在测试中记录。"

func _change_layout(layout: int) -> void:
	if recording:
		_finish_run("layout_changed")
	_stop_haptics()
	model.layout = 0 if model.assist_enabled else clampi(layout, 0, 2)
	model.effective_clutch = 0.0
	if model.layout == 1:
		channels["front"]["binding"].text = "  右摇杆 ↓"
		channels["clutch"]["binding"].text = "  LT · 0% 结合 / 100% 分离"
	else:
		channels["front"]["binding"].text = "  LT"
		channels["clutch"]["binding"].text = "  右摇杆 ↓ 可选接管，不必操作" if model.assist_enabled else "  右摇杆 %s · 0%% 结合 / 100%% 分离" % ("↑" if model.layout == 2 else "↓")
	for index: int in range(layout_selector.item_count):
		if layout_selector.get_item_id(index) == model.layout:
			layout_selector.select(index)
	model.previous_buttons.clear()
	suppress_buttons = true
	_clear_session()

func _change_assistance(index: int) -> void:
	if recording:
		_finish_run("assistance_changed")
	_stop_haptics()
	var enabled: bool = index == 0
	if enabled and not model.assist_enabled and mode_initialized:
		manual_layout = model.layout
	model.set_assistance(enabled)
	_change_layout(0 if enabled else manual_layout)
	if enabled and model.speed_kph < 1.0:
		model.effective_clutch = 1.0
		model.ecu_clutch_target = 1.0
	layout_selector.disabled = enabled
	clutch_check.disabled = enabled
	clutch_check.text = "电子离合自动配合" if enabled else "换挡要求离合"
	mode_selector.select(index)
	binding_hint.text = "LB 降挡   RB 升挡 · 挡位由你选择" if enabled else "LB 降挡 / N入1   RB 升挡 / N入2   两键保持选 N"
	mode_initialized = true

func _stop_haptics() -> void:
	if vibrating_device >= 0:
		Input.stop_joy_vibration(vibrating_device)
	vibrating_device = -1
	feedback_test_remaining = 0.0
	feedback_clock = 0.0

func _test_vibration() -> void:
	if source_mode != 0 or device_id < 0 or testing:
		return
	feedback_check.button_pressed = true
	feedback_test_remaining = 0.4
	feedback_clock = 1.0

func _set_feedback_enabled(enabled: bool) -> void:
	if recording:
		_finish_run("feedback_mode_changed")
	feedback_enabled = enabled
	if not enabled:
		_stop_haptics()

func _change_feedback_gain(value: float) -> void:
	if recording:
		_finish_run("feedback_gain_changed")
	feedback_gain = value
	feedback_value.text = "%.0f%%" % (value * 100.0)

func _update_haptics(delta: float) -> void:
	var eligible: bool = not testing and source_mode == 0 and device_id >= 0 and Input.get_connected_joypads().has(device_id) and get_window().has_focus() and feedback_enabled and not calibrating
	if not eligible:
		if vibrating_device >= 0:
			_stop_haptics()
		return
	if Input.has_method("has_joy_vibration") and not bool(Input.call("has_joy_vibration", device_id)):
		_stop_haptics()
		return
	feedback_clock += delta
	var test_active: bool = feedback_test_remaining > 0.0
	feedback_test_remaining = maxf(0.0, feedback_test_remaining - delta)
	if feedback_clock < 0.08:
		return
	feedback_clock = 0.0
	var strength: Vector2 = Feedback.strength(model.rpm, controls["throttle"], controls["front"], controls["rear"], model.clutch_slip, model.shift_pulse, feedback_gain)
	if test_active:
		strength = Vector2(0.45, 0.35) * feedback_gain
	Input.start_joy_vibration(device_id, strength.x, strength.y, 0.16)
	vibrating_device = device_id

func _change_steer_deadzone(value: float) -> void:
	if recording:
		_finish_run("settings_changed")
	model.steer_deadzone = value
	steer_value.text = "%.0f%%" % (value * 100.0)

func _change_rear_deadzone(value: float) -> void:
	if recording:
		_finish_run("settings_changed")
	model.rear_deadzone = value
	rear_value.text = "%.0f%%" % (value * 100.0)

func _toggle_rear(value: bool) -> void:
	if recording:
		_finish_run("layout_changed")
	model.rear_enabled = value
	rear_check.text = "左 Y 后刹：开" if value else "左 Y 后刹：关"
	report_status.text = "左 Y 后刹已开启" if value else "转向基线：左 Y 后刹已关闭；原始 Y 数据仍保留"

func _toggle_clutch_requirement(value: bool) -> void:
	if recording:
		_finish_run("settings_changed")
	model.require_clutch = value

func _begin_calibration() -> void:
	if source_mode != 0 or device_id < 0 or recording:
		return
	calibrating = true
	calibration_time = 0.0
	calibration_rows.clear()

func _update_calibration(delta: float) -> void:
	if device_id < 0:
		calibrating = false
		return
	if not get_window().has_focus():
		return
	calibration_time += delta
	calibration_rows.append(raw_axes.duplicate())
	if calibration_time < 2.0:
		return
	calibrating = false
	var averages: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	for row: Array in calibration_rows:
		for axis: int in range(6):
			averages[axis] += float(row[axis]) / float(calibration_rows.size())
	var max_deviation: float = 0.0
	for row: Array in calibration_rows:
		for axis: int in range(6):
			max_deviation = maxf(max_deviation, absf(float(row[axis]) - averages[axis]))
	if max_deviation > 0.12 or absf(averages[0]) > 0.25 or absf(averages[1]) > 0.25 or absf(averages[3]) > 0.25 or averages[4] > 0.20 or averages[5] > 0.20:
		report_status.text = "校准未接受：检测到偏移过大或操作变化，请完全松开后重试"
		return
	model.centers = averages
	stick_plot.clear_history()
	report_status.text = "中心校准完成：LX %+.3f / LY %+.3f · 不放大斜向行程" % [averages[0], averages[1]]

func _start_or_next() -> void:
	if calibrating or (source_mode == 0 and device_id < 0):
		return
	if recording:
		_advance_stage("manual_next")
		return
	rear_test_active = false
	recording = true
	stage_index = 0
	stage_elapsed = 0.0
	session_elapsed = 0.0
	recorded_samples.clear()
	phase_results.clear()
	_reset_stats()
	model.reset_measurement_counters()
	model.suppress_current_buttons(buttons)
	session_device = _device_description()
	comfort_selector.select(0)
	stop_button.disabled = false
	start_button.text = "下一项  /  A"
	saved_report = ""
	frozen_report.clear()
	left_envelope.clear()
	report_status.text = "正在记录 · " + _source_name() + " · 修改布局或死区将结束本轮，防止混合数据"
	_update_stage()

func _update_stage() -> void:
	stage_title.text = STAGES[stage_index]["name"]
	stage_hint.text = STAGES[stage_index]["hint"]
	if stage_index == 5 and model.assist_enabled:
		stage_hint.text = "保持 RT 加油，RB 升挡；松开 RT 后 LB 降挡，程序会配合断动力与补油。你选择挡位，不必操作离合。停车后可用两换挡键保持选 N。"
	stage_progress.value = 0.0
	stick_plot.clear_history()

func _update_recording(delta: float) -> void:
	if source_mode != 2 and not get_window().has_focus():
		return
	stage_elapsed += delta
	session_elapsed += delta
	var duration: float = float(STAGES[stage_index]["seconds"])
	stage_progress.value = minf(stage_elapsed / duration, 1.0)
	stage_title.text = "%s   /   %.0f 秒" % [STAGES[stage_index]["name"], maxf(0.0, duration - stage_elapsed)]
	stick_plot.show_target = stage_index == 2
	if stage_index == 2:
		var sign_x: float = -1.0 if stage_elapsed < duration * 0.5 else 1.0
		var requested_x: float = sign_x * (0.60 * (1.0 - model.steer_deadzone) + model.steer_deadzone)
		var requested_y: float = 0.50 * (1.0 - model.rear_deadzone) + model.rear_deadzone
		stick_plot.target = Vector2(Model.uncentered_axis(requested_x, model.centers[0]), Model.uncentered_axis(requested_y, model.centers[1]))
	_accumulate_stats(delta)
	sample_clock += delta
	if sample_clock >= 1.0 / 60.0:
		sample_clock -= 1.0 / 60.0
		recorded_samples.append([
			snappedf(session_elapsed, 0.0001), stage_index + 1,
			raw_axes[0], raw_axes[1], raw_axes[2], raw_axes[3], raw_axes[4], raw_axes[5],
			controls["steer"], controls["rear"], controls["clutch"], controls["front"], controls["throttle"],
			model.gear, snappedf(model.rpm, 0.1), snappedf(model.speed_kph, 0.01),
			model.effective_clutch, model.transmitted_torque, model.power_state,
			model.ecu_throttle, model.ecu_clutch_target, model.ecu_state,
			model.rpm_rate, model.engine_loss_torque, model.idle_support_torque, model.overrun_fuel_cut,
		])
	stats_label.text = "纯转向误刹 %s  /  纯后刹转向串扰 %s  /  斜向共同输出峰值 %.0f%%  /  四项同时保持 %.1f 秒" % [
		_percent_text(session_stats["accidental_brake_seconds"], session_stats["steering_seconds"]),
		_percent_text(session_stats["accidental_steer_seconds"], session_stats["braking_seconds"]),
		float(session_stats["combined_peak"]) * 100.0, session_stats["all_four_seconds"],
	]
	if stage_elapsed >= duration:
		_advance_stage("timer")

func _advance_stage(reason: String) -> void:
	if stage_index == 3:
		left_envelope.assign(stick_plot.envelope)
	phase_results.append({"stage": stage_index + 1, "name": STAGES[stage_index]["name"], "elapsed_seconds": stage_elapsed, "end_reason": reason})
	stage_index += 1
	if stage_index >= STAGES.size():
		_finish_run("completed", false)
	else:
		stage_elapsed = 0.0
		_update_stage()

func _reset_stats() -> void:
	session_stats = {
		"sample_frames": 0, "steering_seconds": 0.0, "accidental_brake_seconds": 0.0,
		"braking_seconds": 0.0, "accidental_steer_seconds": 0.0, "combined_peak": 0.0,
		"target_hold_seconds": 0.0, "all_four_seconds": 0.0,
		"raw_left_min_x": 0.0, "raw_left_max_x": 0.0, "raw_left_min_y": 0.0, "raw_left_max_y": 0.0,
		"peaks": {"throttle": 0.0, "front": 0.0, "rear": 0.0, "clutch": 0.0},
		"levels": {"throttle": {}, "front": {}, "rear": {}, "clutch": {}},
	}
	sample_clock = 0.0

func _accumulate_stats(delta: float) -> void:
	session_stats["sample_frames"] += 1
	var steer: float = absf(float(controls["steer"]))
	var rear: float = float(controls["rear"])
	if stage_index == 0 and steer > 0.20:
		session_stats["steering_seconds"] += delta
		if rear > 0.05:
			session_stats["accidental_brake_seconds"] += delta
	if stage_index == 1 and rear > 0.20:
		session_stats["braking_seconds"] += delta
		if steer > 0.10:
			session_stats["accidental_steer_seconds"] += delta
	if stage_index == 2:
		var target_x: float = -0.60 if stage_elapsed < float(STAGES[stage_index]["seconds"]) * 0.5 else 0.60
		if absf(float(controls["steer"]) - target_x) < 0.12 and absf(rear - 0.50) < 0.12:
			session_stats["target_hold_seconds"] += delta
	session_stats["combined_peak"] = maxf(float(session_stats["combined_peak"]), minf(steer, rear))
	session_stats["raw_left_min_x"] = minf(float(session_stats["raw_left_min_x"]), float(raw_axes[0]))
	session_stats["raw_left_max_x"] = maxf(float(session_stats["raw_left_max_x"]), float(raw_axes[0]))
	session_stats["raw_left_min_y"] = minf(float(session_stats["raw_left_min_y"]), float(raw_axes[1]))
	session_stats["raw_left_max_y"] = maxf(float(session_stats["raw_left_max_y"]), float(raw_axes[1]))
	var all_active: bool = true
	for key: String in ["throttle", "front", "rear", "clutch"]:
		var strength: float = float(controls[key])
		session_stats["peaks"][key] = maxf(float(session_stats["peaks"][key]), strength)
		if strength > 0.01:
			session_stats["levels"][key][clampi(ceili(strength * 20.0), 1, 20)] = true
		if strength < 0.10:
			all_active = false
	if all_active:
		session_stats["all_four_seconds"] += delta

func _safe_percent(numerator: float, denominator: float) -> float:
	return numerator / denominator * 100.0 if denominator > 0.001 else 0.0

func _percent_text(numerator: float, denominator: float) -> String:
	return "%.1f%%" % _safe_percent(numerator, denominator) if denominator > 0.5 else "—（有效输入不足）"

func _stop_and_save() -> void:
	if recording:
		_finish_run("user_stopped")

func _finish_run(reason: String, append_current: bool = true) -> void:
	if append_current and stage_index < STAGES.size():
		phase_results.append({"stage": stage_index + 1, "name": STAGES[stage_index]["name"], "elapsed_seconds": stage_elapsed, "end_reason": reason})
	recording = false
	stick_plot.show_target = false
	stop_button.disabled = true
	start_button.text = "重新测试  /  A"
	stage_title.text = "测试结束 · " + ("已完成全部六项" if reason == "completed" else "已保存当前进度")
	stage_hint.text = "请选手感评价后再点“保存当前记录”。可改变后刹死区，或关闭“左 Y 后刹”做对照；程序只给数据，顺手与否由你实际试用判断。"
	_save_report(reason)

func _save_snapshot() -> void:
	if recording:
		_finish_run("user_snapshot")
	else:
		if session_device.is_empty():
			session_device = _device_description()
		_save_report("snapshot")

func _save_report(reason: String) -> void:
	var output_dir: String = root_path.path_join(".runtime/test-recordings" if testing else "recordings")
	DirAccess.make_dir_recursive_absolute(output_dir)
	var timestamp: String = Time.get_datetime_string_from_system(true).replace(":", "-")
	var prefix: String = "gamepad" if source_mode == 0 else ("keyboard" if source_mode == 1 else "replay")
	if saved_report.is_empty():
		saved_report = output_dir.path_join("%s_%s_%d" % [prefix, timestamp, Time.get_ticks_msec()])
	var level_counts: Dictionary = {}
	for key: String in session_stats["levels"]:
		level_counts[key] = session_stats["levels"][key].size()
	var report: Dictionary = {
		"schema_version": 4, "created_utc": Time.get_datetime_string_from_system(true),
		"drivetrain_calibration": "v0.4_road_prototype_not_bmw_oem",
		"engine_version": Engine.get_version_info().string, "source": _source_name(),
		"is_physical_gamepad_measurement": source_mode == 0 and int(session_stats["sample_frames"]) > 0,
		"completion": reason, "duration_seconds": session_elapsed, "device": session_device,
		"project_directory": root_path, "godot_user_directory": OS.get_user_data_dir(),
		"settings": {"assist_enabled": model.assist_enabled, "automatic_gear_selection": false, "layout_id": model.layout, "steer_deadzone": model.steer_deadzone, "rear_deadzone": model.rear_deadzone, "rear_enabled": model.rear_enabled, "require_clutch": model.require_clutch, "centers": model.centers, "feedback_enabled": feedback_enabled, "feedback_gain": feedback_gain, "shift_sound_enabled": sound_check.button_pressed},
		"layout": {"LX": "steer", "LY_positive": "rear_brake", "RY": "front_brake_positive" if model.layout == 1 else ("clutch_pull_negative" if model.layout == 2 else "clutch_pull_positive"), "LT": "clutch_pull" if model.layout == 1 else "front_brake", "RT": "throttle", "LB": "downshift", "RB": "upshift", "neutral": "hold_both_shift_keys_0.45s_at_low_speed_in_1_or_2"},
		"stages": phase_results, "statistics": session_stats.duplicate(true),
		"left_stick_outer_envelope_72_sectors": left_envelope,
		"observed_nonzero_levels_of_20": level_counts,
		"shift_inputs": {"up_presses": model.shift_up_count, "down_presses": model.shift_down_count, "neutral_selections": model.neutral_count, "completed": model.completed_shifts, "rejected": model.blocked_shift_count, "final_gear": model.gear},
		"subjective_comfort": comfort_selector.get_item_text(comfort_selector.selected),
		"interpretation": "Raw axes are not radially normalized. The reference circle does not assume a circular physical gate. No active samples means no conclusion; generated and keyboard input do not validate hardware or comfort.",
	}
	if not frozen_report.is_empty():
		report = frozen_report.duplicate(true)
		report["subjective_comfort"] = comfort_selector.get_item_text(comfort_selector.selected)
	report["statistics"].erase("levels")
	var json_file: FileAccess = FileAccess.open(saved_report + ".json", FileAccess.WRITE)
	if json_file == null:
		report_status.text = "保存失败：" + error_string(FileAccess.get_open_error())
		return
	json_file.store_string(JSON.stringify(report, "\t"))
	json_file.close()
	frozen_report = report.duplicate(true)
	var csv: FileAccess = FileAccess.open(saved_report + ".csv", FileAccess.WRITE)
	if csv == null:
		report_status.text = "JSON 已保存，CSV 打开失败"
		return
	csv.store_csv_line(PackedStringArray(["seconds", "stage", "raw_lx", "raw_ly", "raw_rx", "raw_ry", "raw_lt", "raw_rt", "steer", "rear", "clutch_pull", "front", "throttle", "gear", "rpm_demo", "kph_demo", "clutch_effective", "clutch_torque_nm", "power_state", "ecu_throttle", "ecu_clutch_target", "ecu_state", "rpm_per_second", "engine_loss_nm", "idle_support_nm", "overrun_fuel_cut"]))
	for row: Array in recorded_samples:
		var strings: PackedStringArray = PackedStringArray()
		for item: Variant in row:
			strings.append(str(item))
		csv.store_csv_line(strings)
	csv.close()
	report_status.text = "已保存 recordings/" + saved_report.get_file() + ".json / .csv"
	_save_preferences()

func _source_name() -> String:
	return ["physical_gamepad", "keyboard_demo", "generated_replay"][source_mode]

func _device_description() -> Dictionary:
	if source_mode != 0 or device_id < 0:
		return {"name": _source_name(), "physical": false}
	var info: Dictionary = Input.get_joy_info(device_id)
	return {
		"name": Input.get_joy_name(device_id), "guid": Input.get_joy_guid(device_id),
		"vendor_id": info.get("vendor_id", 0), "product_id": info.get("product_id", 0),
		"recognized_mapping": Input.is_joy_known(device_id), "physical": true,
	}

func _write_probe() -> void:
	var devices: Array[Dictionary] = []
	for id: int in Input.get_connected_joypads():
		devices.append({"id": id, "name": Input.get_joy_name(id), "guid": Input.get_joy_guid(id), "recognized_mapping": Input.is_joy_known(id)})
		if Input.has_method("has_joy_vibration"):
			devices[-1]["vibration_supported"] = bool(Input.call("has_joy_vibration", id))
	var probe: Dictionary = {
		"engine_version": Engine.get_version_info().string, "executable": OS.get_executable_path(),
		"project": root_path, "user_data": OS.get_user_data_dir(), "devices": devices,
		"renderer": ProjectSettings.get_setting("rendering/renderer/rendering_method"),
		"assist_enabled": model.assist_enabled, "automatic_gear_selection": false, "layout_id": model.layout,
	}
	var file: FileAccess = FileAccess.open(root_path.path_join(".runtime/device-probe.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify(probe, "\t"))
		file.close()

func _load_preferences() -> void:
	if testing:
		return
	var file: FileAccess = FileAccess.open(root_path.path_join(".runtime/preferences.json"), FileAccess.READ)
	if file == null:
		return
	var saved: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if saved is Dictionary:
		manual_layout = clampi(int(saved.get("manual_layout", saved.get("layout_id", 1))), 0, 2)
		_change_assistance(0 if bool(saved.get("assist_enabled", true)) else 1)
		steer_slider.value = clampf(float(saved.get("steer_deadzone", 0.08)), 0.0, 0.30)
		rear_slider.value = clampf(float(saved.get("rear_deadzone", 0.15)), 0.0, 0.45)
		rear_check.button_pressed = bool(saved.get("rear_enabled", true))
		clutch_check.button_pressed = bool(saved.get("require_clutch", true))
		feedback_check.button_pressed = bool(saved.get("feedback_enabled", true))
		feedback_slider.value = clampf(float(saved.get("feedback_gain", 0.55)), 0.0, 1.0)
		sound_check.button_pressed = bool(saved.get("shift_sound_enabled", true))

func _save_preferences() -> void:
	if testing:
		return
	var file: FileAccess = FileAccess.open(root_path.path_join(".runtime/preferences.json"), FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({"assist_enabled": model.assist_enabled, "manual_layout": manual_layout if model.assist_enabled else model.layout, "layout_id": model.layout, "steer_deadzone": model.steer_deadzone, "rear_deadzone": model.rear_deadzone, "rear_enabled": model.rear_enabled, "require_clutch": model.require_clutch, "feedback_enabled": feedback_enabled, "feedback_gain": feedback_gain, "shift_sound_enabled": sound_check.button_pressed}))
		file.close()

func _capture_viewport() -> void:
	await RenderingServer.frame_post_draw
	var image: Image = get_viewport().get_texture().get_image()
	if image:
		DirAccess.make_dir_recursive_absolute(capture_path.get_base_dir())
		image.save_png(capture_path)

func _exit_tree() -> void:
	_stop_haptics()
	if recording:
		_finish_run("window_closed")
	_save_preferences()
