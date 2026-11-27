extends Control

signal requested_close
signal requested_equip(index: int)
signal requested_purchase(index: int)
signal requested_paint(index: int, id: String)
signal requested_upgrade(index: int, key: String)
signal requested_custom_style(index: int, slot: String, value: String)
signal requested_tune(index: int, final_scale: float, suspension_stiff: float)
signal requested_test_route
signal requested_redeem(code: String)
signal preview_profile_changed(profile: Dictionary)
signal preview_throttle_changed(value: float)

enum View { BROWSE, PURCHASE, PAINT, UPGRADE, REDEEM, TUNE }

const Profiles = preload("res://scripts/bike_profiles.gd")
const Visual = preload("res://scripts/detailed_bike.gd")
const Economy = preload("res://scripts/ride_economy.gd")
const Model = preload("res://scripts/control_model.gd")
const STUDIO_FLOOR = preload("res://assets/garage/studio_floor.gdshader")

const ACCENT := Color("#63dccb")
const INK := Color("#e7efef")
const MUTED := Color("#a6b6bc")
const BACKDROP := Color("#0c1014")
const SURFACE := Color("#151c22")
const EDGE := Color("#304048")
const DEFAULT_TILT := 0.28
const DECK_HEIGHT := 0.068
const STICK_ENGAGE := 0.60
const STICK_RELEASE := 0.32
const REPEAT_DELAY := 0.38
const REPEAT_INTERVAL := 0.16
const FILTERS := ["全部", "已拥有", "入门 · < $6,000", "进阶 · $6,000–9,999",
	"高阶 · $10,000–14,999", "旗舰 · $15,000+"]
const UPGRADE_KEYS := ["tires", "brakes", "engine"]
const WORKSHOP_TABS := [View.PAINT, View.UPGRADE, View.TUNE]
const WORKSHOP_TITLES := ["喷漆", "改装", "深改调校"]
const TUNE_ROWS := [
	["custom_livery", "涂装拉花"],
	["custom_rim_paint", "轮毂撞色"],
	["exhaust_tone", "排气声浪"],
	["final_drive_scale", "变速箱齿比"],
	["suspension_stiff", "悬挂软硬"],
]
const KEYPAD := ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "提交"]
const CODE_LIMIT := 16
const KIND_LABELS := {
	"street": "街车", "sport": "跑车", "adv": "探险", "dirt": "越野",
	"city": "轻型街车", "touring": "旅行", "motard": "滑胎", "cruiser": "巡航",
}
const ROAD_TEST_ROWS := [
	["zero_to_100_s", "0–100 km/h", "%.2f s"],
	["brake_100_to_0_m", "制动 · 铺装", "%.1f m"],
	["loose_brake_100_to_0_m", "制动 · 松散路面", "%.1f m"],
]
const OEM_ROWS := [
	["model_year", "年款 / 市场", "%d"],
	["displacement_cc", "排量", "%d cc"],
	["power_kw", "最大功率", "%.0f kW"],
	["torque_nm", "峰值扭矩", "%.0f Nm"],
	["wet_mass_kg", "整备质量", "%.0f kg"],
	["wheelbase_mm", "轴距", "%d mm"],
	["seat_height_mm", "座高", "%d mm"],
	["tank_l", "油箱", "%.1f L"],
	["transmission", "变速箱", "%s"],
]
const GAME_ROWS := [
	["limit", "限速", "%.0f km/h"],
	["torque", "峰值扭矩", "%.0f Nm"],
	["redline", "红线转速", "%.0f rpm"],
	["mass", "质量 · 含骑手", "%.0f kg"],
	["wheelbase", "轴距", "%.3f m"],
	["grip", "铺装抓地", "%.2f m/s²"],
	["front_brake", "前制动设定", "%.2f m/s²"],
	["rear_brake", "后制动设定", "%.2f m/s²"],
	["dirt", "越野抓地系数", "%.2f"],
]

var economy: RefCounted
var _open_when_ready := false
var _equipped_index := 0
var _selected_index := 0
var _view := View.BROWSE
var _filter := 0
var _visible_indices: Array[int]
var _choice := 0
var _choices: Array[Button]
var _code := ""
var _message := ""
var _awaiting_decision := false
var _preview_index := -1
var _preview_delay := -1.0
var _turn_target := 0.0
var _tilt_target := DEFAULT_TILT
var _tilt := DEFAULT_TILT
var _bike_height := 1.2
var _bike_radius := 1.1
var _dragging := false
var _left_stick := Vector2.ZERO
var _right_stick := Vector2.ZERO
var _step_direction := 0
var _step_repeat := 0.0
var _scroll_remainder := 0.0
var _joy_device := -1
var _preview_trigger := 0.0
var _preview_key_held := false
var _preview_throttle := 0.0
var _tune_draft: Dictionary
var _tune_saved: Dictionary
var _tune_summary: Label
var _tune_nudges: Array[Button]
var _return_from_tune := View.BROWSE

var _font := SystemFont.new()
var _bold := SystemFont.new()
var _mono := SystemFont.new()
var _outer: MarginContainer
var _spec_panel: PanelContainer
var _stage: Control
var _studio: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _preview: Visual
var _loading: Label
var _counter: Label
var _audition_hint: Label
var _category: Label
var _model_name: Label
var _description: Label
var _audio_source: Label
var _compare_head: HBoxContainer
var _reference_name: Label
var _comparison: ScrollContainer
var _metrics: VBoxContainer
var _roster: ScrollContainer
var _cards: Array[Button]
var _equip: Button
var _back: Button
var _wallet: PanelContainer
var _balance: Label
var _status: Label
var _test_route: Button

var _selection_info: Label
var _contract_recommendation: Label
var _code_display: Label
var _filter_button: Button
var _filter_prev: Button
var _roster_prev: Button
var _roster_next: Button
var _workshop_button: Button
var _redeem_button: Button
var _action_shortcuts: HBoxContainer

func _init() -> void:
	hide()
	process_mode = Node.PROCESS_MODE_ALWAYS

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_build_studio()
	resized.connect(_fit_layout)
	visibility_changed.connect(_sync_visibility)
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_fit_layout()
	_sync_visibility()
	if _open_when_ready:
		open_garage(_equipped_index)

func open_garage(current_index: int) -> void:
	_equipped_index = clampi(current_index, 0, Profiles.ALL.size() - 1)
	_clear_input()
	if _equip == null:
		_open_when_ready = true
		return
	_open_when_ready = false
	_view = View.BROWSE
	_filter = 0
	_message = ""
	_update_roster()
	_audition_hint.visible = preview_throttle_changed.has_connections()
	show()
	_reset_view(true)
	_select(_equipped_index, true)
	_equip.grab_focus()
	_reveal_selection.call_deferred()

func close_garage() -> void:
	_open_when_ready = false
	_view = View.BROWSE
	_code = ""
	hide()

func refresh_economy(message: String) -> void:
	_awaiting_decision = false
	_message = message
	if _equip == null or not is_visible_in_tree():
		return
	if _view == View.PURCHASE and _owns(_selected_index):
		_view = View.BROWSE
	if _view == View.TUNE:
		_reset_tune_draft()
	_update_roster()
	_update_specs()
	_sync_preview_paint()
	if _view == View.TUNE:
		_reveal_choice.call_deferred()
	preview_profile_changed.emit(_effective(_selected_index))

func set_test_route(bike_name: String) -> void:
	if _test_route == null:
		return
	_test_route.visible = not bike_name.is_empty()
	_test_route.text = "View / F11  用新配置导航试车"
	_test_route.tooltip_text = bike_name

func handle_input(event: InputEvent) -> bool:
	if not is_visible_in_tree() or _equip == null:
		return false
	if event is InputEventJoypadMotion:
		_joy_device = event.device
		match event.axis:
			JOY_AXIS_LEFT_X:
				_left_stick.x = event.axis_value
				_update_stick_selection()
			JOY_AXIS_LEFT_Y:
				var previous := _left_stick.y
				_left_stick.y = event.axis_value
				if (_view in WORKSHOP_TABS or _view == View.REDEEM) and absf(previous) < STICK_ENGAGE \
						and absf(_left_stick.y) >= STICK_ENGAGE:
					_vertical(1 if _left_stick.y > 0.0 else -1, 0)
			JOY_AXIS_RIGHT_X:
				_right_stick.x = event.axis_value
			JOY_AXIS_RIGHT_Y:
				_right_stick.y = event.axis_value
			JOY_AXIS_TRIGGER_RIGHT:
				_preview_trigger = clampf((event.axis_value - 0.06) / 0.94, 0.0, 1.0)
				_update_preview_throttle()
		return true
	if event is InputEventJoypadButton:
		_joy_device = event.device
		if event.pressed:
			match event.button_index:
				JOY_BUTTON_A:
					if _view == View.REDEEM:
						_press_keypad(_choice)
					else:
						_confirm_action()
				JOY_BUTTON_B:
					_back_action()
				JOY_BUTTON_DPAD_LEFT:
					_horizontal(-1)
				JOY_BUTTON_DPAD_RIGHT:
					_horizontal(1)
				JOY_BUTTON_DPAD_UP:
					_vertical(-1, 72)
				JOY_BUTTON_DPAD_DOWN:
					_vertical(1, 72)
				JOY_BUTTON_LEFT_SHOULDER:
					_shoulder(-1)
				JOY_BUTTON_RIGHT_SHOULDER:
					_shoulder(1)
				JOY_BUTTON_Y:
					_workshop_shortcut()
				JOY_BUTTON_LEFT_STICK:
					_tune_shortcut()
				JOY_BUTTON_X:
					_redeem_shortcut()
				JOY_BUTTON_RIGHT_STICK:
					_reset_view()
				JOY_BUTTON_BACK:
					if _view == View.BROWSE and _test_route.visible:
						requested_test_route.emit()
		return true
	if event is InputEventKey:
		return _handle_key(event)
	return false

func _handle_key(event: InputEventKey) -> bool:
	var key := event.keycode if event.keycode != KEY_NONE else event.physical_keycode
	if _view == View.REDEEM and event.pressed and not event.echo:
		if key == KEY_BACKSPACE or key == KEY_DELETE:
			_code_key("⌫")
			return true
		if event.unicode >= 48 and event.unicode <= 57:
			_code_key(String.chr(event.unicode))
			return true
		if key >= KEY_0 and key <= KEY_9:
			_code_key(str(key - KEY_0))
			return true
		if key >= KEY_KP_0 and key <= KEY_KP_9:
			_code_key(str(key - KEY_KP_0))
			return true
	match key:
		KEY_LEFT, KEY_RIGHT:
			if event.pressed:
				_horizontal(-1 if key == KEY_LEFT else 1)
		KEY_UP, KEY_DOWN, KEY_PAGEUP, KEY_PAGEDOWN:
			if event.pressed:
				var up := key == KEY_UP or key == KEY_PAGEUP
				var distance := roundi(_comparison.size.y * 0.8) if key in [KEY_PAGEUP, KEY_PAGEDOWN] else 52
				_vertical(-1 if up else 1, distance)
		KEY_ENTER, KEY_KP_ENTER:
			if event.pressed and not event.echo:
				_confirm_action()
		KEY_Q, KEY_E:
			if event.pressed and not event.echo:
				_shoulder(-1 if key == KEY_Q else 1)
		KEY_Y:
			if event.pressed and not event.echo:
				_workshop_shortcut()
		KEY_T:
			if _view not in WORKSHOP_TABS and _view != View.BROWSE:
				return false
			if event.pressed and not event.echo:
				_tune_shortcut()
		KEY_X:
			if event.pressed and not event.echo:
				_redeem_shortcut()
		KEY_HOME:
			if event.pressed and not event.echo:
				_reset_view()
		KEY_F11:
			if event.pressed and not event.echo and _view == View.BROWSE and _test_route.visible:
				requested_test_route.emit()
		KEY_SPACE:
			if not preview_throttle_changed.has_connections():
				return false
			_preview_key_held = event.pressed
			_update_preview_throttle()
		KEY_ESCAPE:
			if event.pressed and not event.echo:
				_back_action()
		_:
			return false
	return true

func _process(delta: float) -> void:
	if _step_direction != 0 and _view in [View.BROWSE, View.REDEEM]:
		_step_repeat -= delta
		if _step_repeat <= 0.0:
			_step(_step_direction)
			_step_repeat = REPEAT_INTERVAL
	var scroll := _axis_strength(_left_stick.y, 0.55)
	if scroll != 0.0 and _view == View.BROWSE:
		_scroll_remainder += scroll * delta * 420.0
		var pixels := int(_scroll_remainder)
		_scroll_remainder -= pixels
		_scroll_specs(pixels)
	if not _dragging:
		_turn_target = wrapf(_turn_target - _axis_strength(_right_stick.x, 0.18) * delta * 2.5, -PI, PI)
		_tilt_target = clampf(_tilt_target + _axis_strength(_right_stick.y, 0.18) * delta, 0.08, 0.55)
	var smooth := 1.0 - exp(-delta * 15.0)
	var turn := lerp_angle(_pivot.rotation.y, _turn_target, smooth)
	var tilt := lerpf(_tilt, _tilt_target, smooth)
	if absf(angle_difference(turn, _turn_target)) < 0.001:
		turn = _turn_target
	if absf(tilt - _tilt_target) < 0.001:
		tilt = _tilt_target
	if not is_equal_approx(turn, _pivot.rotation.y) or not is_equal_approx(tilt, _tilt):
		_pivot.rotation.y = turn
		_tilt = tilt
		_frame_bike()
	if _preview_delay >= 0.0:
		_preview_delay -= delta
		if _preview_delay <= 0.0:
			_preview_delay = -1.0
			_load_preview()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_input()

func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if not connected and device == _joy_device:
		_clear_input()

func _sync_visibility() -> void:
	var active := is_visible_in_tree()
	set_process(active)
	if active:
		_draw_studio.call_deferred()
	else:
		_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_clear_input()
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and is_ancestor_of(focused):
			focused.release_focus()

func _clear_input() -> void:
	_dragging = false
	_left_stick = Vector2.ZERO
	_right_stick = Vector2.ZERO
	_step_direction = 0
	_step_repeat = 0.0
	_scroll_remainder = 0.0
	_joy_device = -1
	_preview_trigger = 0.0
	_preview_key_held = false
	_update_preview_throttle()
	if _stage != null:
		_stage.mouse_default_cursor_shape = Control.CURSOR_DRAG

func _update_preview_throttle() -> void:
	var value := 1.0 if _preview_key_held else _preview_trigger
	if not is_equal_approx(value, _preview_throttle):
		_preview_throttle = value
		preview_throttle_changed.emit(value)

func _update_stick_selection() -> void:
	var value := _left_stick.x
	if absf(value) <= STICK_RELEASE or (value * _step_direction < 0.0 and absf(value) < STICK_ENGAGE):
		_step_direction = 0
	elif absf(value) >= STICK_ENGAGE:
		var direction := 1 if value > 0.0 else -1
		if direction != _step_direction:
			_step_direction = direction
			_step_repeat = REPEAT_DELAY
			_horizontal(direction)

func _axis_strength(value: float, deadzone: float) -> float:
	return signf(value) * maxf(0.0, absf(value) - deadzone) / (1.0 - deadzone)

func _on_stage_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		_stage.mouse_default_cursor_shape = Control.CURSOR_MOVE if _dragging else Control.CURSOR_DRAG
		_stage.accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_turn_target = wrapf(_turn_target - event.relative.x * 0.01, -PI, PI)
		_tilt_target = clampf(_tilt_target + event.relative.y * 0.004, 0.08, 0.55)
		_stage.accept_event()

func _owns(index: int) -> bool:
	return economy == null or economy.owns(Profiles.ALL[index])

func _effective(index: int) -> Dictionary:
	var profile := Profiles.ALL[index]
	return economy.effective_profile(profile) if economy != null and _owns(index) else profile

func _price(index: int) -> int:
	return economy.price(Profiles.ALL[index]) if economy != null else int(Profiles.ALL[index].price_usd)

func _money(amount: int) -> String:
	var text := str(amount)
	for offset: int in range(text.length() - 3, 0, -3):
		text = text.insert(offset, ",")
	return "$" + text

func _tier(price: int) -> int:
	if price < 6000:
		return 2
	if price < 10000:
		return 3
	return 4 if price < 15000 else 5

func _update_roster() -> void:
	_visible_indices.clear()
	for index: int in Profiles.ALL.size():
		var price := _price(index)
		var owned := _owns(index)
		var card := _cards[index]
		card.visible = _filter == 0 or (_filter == 1 and owned) or (price > 0 and _filter == _tier(price))
		card.disabled = _view != View.BROWSE
		if card.visible:
			_visible_indices.append(index)
		var marker := "已装备" if index == _equipped_index else ("免费" if price == 0 else _money(price))
		if economy != null and owned and index != _equipped_index and price > 0:
			marker = "已拥有"
		card.text = "%s\n%s" % [_short_name(Profiles.ALL[index]), marker]
	_filter_button.text = "%s   ›" % FILTERS[_filter]
	_back.text = "B   返回骑行" if _view == View.BROWSE else "B   返回选车"
	for button: Button in [_filter_button, _filter_prev, _roster_prev, _roster_next]:
		button.disabled = _view != View.BROWSE
	_wallet.visible = economy != null
	if economy != null:
		_balance.text = _money(int(economy.balance))
	_counter.text = "%02d / %02d" % [_visible_indices.find(_selected_index) + 1, _visible_indices.size()]

func _horizontal(direction: int) -> void:
	match _view:
		View.BROWSE: _step(direction)
		View.PAINT, View.UPGRADE: _cycle_workshop()
		View.TUNE: _adjust_tune(_choice, direction)
		View.REDEEM: _choose(_choice - _choice % 3 + posmod(_choice % 3 + direction, 3))

func _vertical(direction: int, pixels: int) -> void:
	match _view:
		View.BROWSE: _scroll_specs(direction * pixels)
		View.PAINT, View.UPGRADE, View.TUNE:
			if not _choices.is_empty():
				_choose(posmod(_choice + direction, _choices.size()))
		View.REDEEM: _choose(posmod(_choice + direction * 3, KEYPAD.size()))

func _shoulder(direction: int) -> void:
	if _view == View.TUNE:
		_set_view(View.UPGRADE if direction < 0 else View.PAINT)
	elif _view in [View.PAINT, View.UPGRADE]:
		_cycle_workshop()
	elif _view == View.BROWSE:
		for step: int in range(1, FILTERS.size()):
			_filter = posmod(_filter + direction, FILTERS.size())
			_update_roster()
			if not _visible_indices.is_empty():
				break
		var next := _selected_index if _selected_index in _visible_indices else _visible_indices[0]
		_select(next, true)

func _step(direction: int) -> void:
	if _view == View.BROWSE and not _visible_indices.is_empty():
		_select(_visible_indices[posmod(_visible_indices.find(_selected_index) + direction, _visible_indices.size())])

func _select(index: int, force: bool = false) -> void:
	if _view != View.BROWSE:
		return
	if index == _selected_index and not force:
		return
	if index != _selected_index:
		_message = ""
	_cards[_selected_index].set_pressed_no_signal(false)
	_selected_index = index
	_cards[index].set_pressed_no_signal(true)
	_counter.text = "%02d / %02d" % [_visible_indices.find(index) + 1, _visible_indices.size()]
	_update_specs()
	_reveal_selection.call_deferred()
	var available := _preview_index == index
	if _preview != null:
		_preview.visible = available
	_loading.text = "正在加载车辆…"
	_loading.visible = not available
	_preview_delay = -1.0 if available else (0.0 if force else 0.19)
	_draw_studio()
	_sync_preview_paint()
	preview_profile_changed.emit(_effective(index))

func _reveal_selection() -> void:
	if is_visible_in_tree() and _cards[_selected_index].visible:
		_roster.ensure_control_visible(_cards[_selected_index])

func _scroll_specs(pixels: int) -> void:
	if pixels != 0:
		_comparison.scroll_vertical += pixels

func _set_view(next: View) -> void:
	if next == View.TUNE and (economy == null or not _owns(_selected_index) or _awaiting_decision):
		return
	var restore_audition := _view == View.TUNE and next != View.TUNE
	if next == View.TUNE and _view != View.TUNE:
		_return_from_tune = _view
	_view = next
	_choice = 0
	_message = ""
	if next == View.PAINT:
		var current: String = economy.paint_id(Profiles.ALL[_selected_index])
		var paints: Array = economy.PAINTS
		for index: int in paints.size():
			if paints[index].id == current:
				_choice = index
				break
	elif next == View.REDEEM:
		_code = ""
	elif next == View.TUNE:
		_reset_tune_draft()
	_update_roster()
	_update_specs()
	_sync_preview_paint()
	if restore_audition:
		preview_profile_changed.emit(_effective(_selected_index))
	if not _equip.disabled:
		_equip.grab_focus()

func _cycle_workshop() -> void:
	_set_view(View.UPGRADE if _view == View.PAINT else View.PAINT)

func _workshop_shortcut() -> void:
	if _view in WORKSHOP_TABS:
		_set_view(View.BROWSE)
	elif _view == View.BROWSE and economy != null and _owns(_selected_index):
		_set_view(View.PAINT)

func _tune_shortcut() -> void:
	if _view == View.TUNE:
		_set_view(_return_from_tune)
	elif _view in WORKSHOP_TABS or _view == View.BROWSE:
		_set_view(View.TUNE)

func _redeem_shortcut() -> void:
	if _view == View.REDEEM:
		_confirm_action()
	elif _view == View.BROWSE and economy != null:
		_set_view(View.REDEEM)

func _back_action() -> void:
	if _view == View.BROWSE:
		requested_close.emit()
	else:
		_set_view(View.BROWSE)

func _choose(index: int) -> void:
	if index >= 0 and index < _choices.size():
		_choice = index
		_update_action()
		_sync_preview_paint()
		_reveal_choice.call_deferred()

func _reveal_choice() -> void:
	if _choice < _choices.size() and is_visible_in_tree():
		_comparison.ensure_control_visible(_choices[_choice])

func _press_keypad(index: int) -> void:
	_code_key(KEYPAD[index])

func _code_key(key: String) -> void:
	if _awaiting_decision:
		return
	match key:
		"提交":
			_confirm_action()
			return
		"⌫":
			_code = _code.left(maxi(0, _code.length() - 1))
		_:
			if _code.length() < CODE_LIMIT:
				_code += key
	_message = ""
	_update_action()

func _transaction(index: int, cost: int) -> bool:
	if economy == null or index < 0 or cost <= 0 or int(economy.balance) < cost:
		return false
	_awaiting_decision = true
	_update_action()
	return true

func _confirm_action() -> void:
	if _equip.disabled or _awaiting_decision:
		return
	var index := _selected_index
	var selected := Profiles.ALL[index]
	match _view:
		View.BROWSE:
			if _owns(index):
				requested_equip.emit(index)
			elif _price(index) > 0:
				_set_view(View.PURCHASE)
		View.PURCHASE:
			if requested_purchase.has_connections() and not _owns(index) and _transaction(index, _price(index)):
				requested_purchase.emit(index)
		View.PAINT:
			var paint: Dictionary = economy.PAINTS[_choice]
			if requested_paint.has_connections() and _owns(index) and paint.id != economy.paint_id(selected) \
					and _transaction(index, int(economy.PAINT_COST)):
				requested_paint.emit(index, paint.id)
		View.UPGRADE:
			var key: String = UPGRADE_KEYS[_choice]
			if requested_upgrade.has_connections() and _owns(index) and _transaction(index, int(economy.upgrade_cost(selected, key))):
				requested_upgrade.emit(index, key)
		View.TUNE:
			_confirm_tune()
		View.REDEEM:
			if requested_redeem.has_connections() and not _code.is_empty():
				_awaiting_decision = true
				_update_action()
				requested_redeem.emit(_code)

func _reset_tune_draft() -> void:
	_tune_saved = _effective(_selected_index)
	_tune_draft = _tune_saved.duplicate()

func _adjust_tune(index: int, direction: int) -> void:
	if _view != View.TUNE or _awaiting_decision:
		return
	_choice = index
	var slot: String = TUNE_ROWS[index][0]
	if Economy.CUSTOM_STYLES.has(slot):
		var options: Array = Economy.CUSTOM_STYLES[slot]
		var next := posmod(_style_option_index(slot) + direction, options.size())
		_tune_draft[slot] = options[next].id
		_sync_preview_paint()
		if slot == "exhaust_tone":
			preview_profile_changed.emit(_tune_draft.duplicate())
	else:
		var limits := Economy.FINAL_DRIVE_RANGE if slot == "final_drive_scale" else Economy.SUSPENSION_RANGE
		var step := .01 if slot == "final_drive_scale" else .05
		_tune_draft[slot] = clampf(snappedf(float(_tune_draft[slot]) + direction * step, .01),
			snappedf(limits.x, .01), snappedf(limits.y, .01))
	_message = ""
	_update_action()
	_reveal_choice.call_deferred()

func _style_option_index(slot: String) -> int:
	var options: Array = Economy.CUSTOM_STYLES[slot]
	for index: int in options.size():
		if options[index].id == _tune_draft[slot]:
			return index
	return 0

func _confirm_tune() -> void:
	var index := _selected_index
	var profile := Profiles.ALL[index]
	var slot: String = TUNE_ROWS[_choice][0]
	_awaiting_decision = true
	_update_action()
	if Economy.CUSTOM_STYLES.has(slot):
		var value: String = _tune_draft[slot]
		if requested_custom_style.has_connections():
			requested_custom_style.emit(index, slot, value)
		else:
			refresh_economy(economy.set_custom_style(profile, slot, value))
	else:
		var final_scale: float = _tune_draft.final_drive_scale
		var stiffness: float = _tune_draft.suspension_stiff
		if requested_tune.has_connections():
			requested_tune.emit(index, final_scale, stiffness)
		else:
			refresh_economy(economy.set_tune(profile, final_scale, stiffness))

func _sync_preview_paint() -> void:
	if _preview == null or _preview_index != _selected_index:
		return
	var spec := _tune_draft if _view == View.TUNE else _effective(_selected_index)
	var paint := str(spec.get("custom_paint", ""))
	if _view == View.PAINT and _choice < economy.PAINTS.size():
		paint = str(economy.PAINTS[_choice].color)
	_preview.set_paint(paint)
	_preview.apply_custom_style(spec)
	_draw_studio()

func _reset_view(immediate: bool = false) -> void:
	_turn_target = 0.0
	_tilt_target = DEFAULT_TILT
	if immediate:
		_pivot.rotation.y = 0.0
		_tilt = DEFAULT_TILT
		_frame_bike()

func _build_ui() -> void:
	_font.font_names = PackedStringArray(["Segoe UI", "Microsoft YaHei UI", "Noto Sans CJK SC"])
	_bold.font_names = _font.font_names
	_bold.font_weight = 700
	_mono.font_names = PackedStringArray(["Consolas", "Liberation Mono", "Microsoft YaHei UI"])
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_outer = MarginContainer.new()
	add_child(_outer)
	_outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var page := _column(_outer, 14)
	var header := _row(page, 11)
	var accent_bar := ColorRect.new()
	accent_bar.color = ACCENT
	accent_bar.custom_minimum_size = Vector2(4, 25)
	accent_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_child(accent_bar)
	var title := _label(header, "车库", 32, INK, _bold)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_wallet = _panel(header, SURFACE, EDGE, 4, 9)
	_balance = _label(_wallet, "", 16, ACCENT, _mono)
	_wallet.tooltip_text = "钱包余额"
	_back = _button(header, "B   返回骑行", 113, 42)
	_back.tooltip_text = "返回 · B / Esc"
	_back.pressed.connect(_back_action)

	var body := _row(page, 14)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var showroom := _column(body, 10)
	showroom.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var stage_frame := _panel(showroom, Color("#10171c"), EDGE, 1, 1)
	stage_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage = Control.new()
	_stage.custom_minimum_size = Vector2(220, 180)
	_stage.clip_contents = true
	_stage.mouse_default_cursor_shape = Control.CURSOR_DRAG
	_stage.gui_input.connect(_on_stage_input)
	stage_frame.add_child(_stage)
	var view := SubViewportContainer.new()
	view.stretch = true
	view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.focus_mode = Control.FOCUS_NONE
	_stage.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_studio = SubViewport.new()
	_studio.own_world_3d = true
	_studio.gui_disable_input = true
	_studio.msaa_3d = Viewport.MSAA_4X
	_studio.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_studio.size_changed.connect(_draw_studio)
	view.add_child(_studio)

	var stage_top := HBoxContainer.new()
	_stage.add_child(stage_top)
	stage_top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	stage_top.offset_left = 15
	stage_top.offset_right = -15
	stage_top.offset_top = 14
	stage_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var counter_plate := _panel(stage_top, Color("#0e161be8"), EDGE, 1, 8)
	_counter = _label(counter_plate, "", 15, ACCENT, _mono)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_top.add_child(spacer)
	var reset := _button(stage_top, "复位视角", 90, 36)
	reset.tooltip_text = "复位视角 · 按下右摇杆 / Home"
	reset.pressed.connect(_reset_view)

	_loading = _label(_stage, "正在加载车辆…", 17, MUTED, _font)
	_loading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_loading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_loading.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var stage_bottom := _row(_stage, 12)
	stage_bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	stage_bottom.offset_left = 16
	stage_bottom.offset_right = -16
	stage_bottom.offset_top = -36
	stage_bottom.offset_bottom = -9
	var orbit := _label(stage_bottom, "右摇杆 / 拖动  旋转", 14, INK, _font)
	orbit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_audition_hint = _label(stage_bottom, "RT / 空格  试听引擎", 14, INK, _font)
	_audition_hint.hide()
	for hint: Label in [orbit, _audition_hint]:
		hint.add_theme_color_override("font_shadow_color", Color.BLACK)
		hint.add_theme_constant_override("shadow_offset_y", 2)

	_build_roster(showroom)
	_build_specs(body)

func _build_roster(parent: Control) -> void:
	var navigation := _row(parent, 8)
	_filter_prev = _button(navigation, "LB  ‹", 56, 36)
	_filter_prev.tooltip_text = "上一筛选 · LB / Q"
	_filter_prev.pressed.connect(_shoulder.bind(-1))
	_filter_button = _button(navigation, "", 174, 36)
	_filter_button.tooltip_text = "下一筛选 · RB / E"
	_filter_button.pressed.connect(_shoulder.bind(1))
	var hint := _label(navigation, "← →  选车     LB / RB  筛选", 13, MUTED, _font)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	var rail := _row(parent, 8)
	_roster_prev = _button(rail, "‹", 42, 56)
	_roster_prev.add_theme_font_size_override("font_size", 25)
	_roster_prev.tooltip_text = "上一辆 · 左摇杆 / 方向键 / ←"
	_roster_prev.pressed.connect(_step.bind(-1))
	_roster = ScrollContainer.new()
	_roster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_roster.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_roster.scroll_horizontal_by_default = true
	_roster.follow_focus = true
	rail.add_child(_roster)
	_roster.get_h_scroll_bar().changed.connect(func() -> void: _reveal_selection.call_deferred())
	var strip := _row(_roster, 7)
	var group := ButtonGroup.new()
	for index in range(Profiles.ALL.size()):
		var bike_profile := Profiles.ALL[index]
		var card := _button(strip, _short_name(bike_profile), 132, 56)
		card.tooltip_text = _display_name(bike_profile)
		card.toggle_mode = true
		card.button_group = group
		card.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		card.pressed.connect(_select.bind(index))
		_cards.append(card)
	_roster_next = _button(rail, "›", 42, 56)
	_roster_next.add_theme_font_size_override("font_size", 25)
	_roster_next.tooltip_text = "下一辆 · 左摇杆 / 方向键 / →"
	_roster_next.pressed.connect(_step.bind(1))

func _build_specs(parent: Control) -> void:
	_spec_panel = _panel(parent, SURFACE, EDGE, 1, 18)
	var sections := _column(_spec_panel, 10)
	_category = _label(sections, "", 14, ACCENT, _bold)
	_model_name = _label(sections, "", 31, INK, _bold)
	_model_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_description = _label(sections, "", 14, MUTED, _font)
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_selection_info = _label(sections, "", 14, ACCENT, _bold)
	_contract_recommendation = _label(sections, "", 13, Color("#a4dbce"), _bold)
	_contract_recommendation.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rule(sections)
	_compare_head = _row(sections, 8)
	_reference_name = _label(_compare_head, "", 13, MUTED, _font)
	_reference_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_reference_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_value(_compare_head, "预览", ACCENT, _bold, 13)
	var current := _value(_compare_head, "已装备", MUTED, _bold, 13)
	current.custom_minimum_size.x += 14
	_comparison = ScrollContainer.new()
	_comparison.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_comparison.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_comparison.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_RESERVE
	_comparison.add_theme_constant_override("scrollbar_v_separation", 8)
	sections.add_child(_comparison)
	var scrollbar := _comparison.get_v_scroll_bar()
	scrollbar.add_theme_stylebox_override("scroll", _style(Color("#202a31"), Color.TRANSPARENT, 0, 3, 3))
	scrollbar.add_theme_stylebox_override("grabber", _style(Color("#44625f"), Color.TRANSPARENT, 0, 3, 3))
	scrollbar.add_theme_stylebox_override("grabber_highlight", _style(ACCENT, Color.TRANSPARENT, 0, 3, 3))
	scrollbar.add_theme_stylebox_override("grabber_pressed", _style(ACCENT, Color.TRANSPARENT, 0, 3, 3))
	var metric_margin := MarginContainer.new()
	metric_margin.add_theme_constant_override("margin_right", 8)
	metric_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_comparison.add_child(metric_margin)
	_metrics = _column(metric_margin, 10)
	var spec_footer := _row(sections, 8)
	_audio_source = _label(spec_footer, "", 12, MUTED, _font)
	_audio_source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var scroll_hint := _label(spec_footer, "↑↓ / 滚轮   滚动规格", 12, MUTED, _font)
	scroll_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	scroll_hint.hide()
	scrollbar.visibility_changed.connect(func() -> void: scroll_hint.visible = scrollbar.visible)
	_rule(sections)
	_status = _label(sections, "", 14, ACCENT, _bold)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_test_route = _button(sections, "View / F11  导航试车", 0, 36, true)
	_test_route.hide()
	_test_route.pressed.connect(func(): requested_test_route.emit())
	_action_shortcuts = _row(sections, 8)
	_workshop_button = _button(_action_shortcuts, "Y  喷漆 / 改装", 0, 38)
	_workshop_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_workshop_button.pressed.connect(_workshop_shortcut)
	_redeem_button = _button(_action_shortcuts, "X  兑换码", 0, 38)
	_redeem_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_redeem_button.pressed.connect(_redeem_shortcut)
	_equip = _button(sections, "", 0, 48, true)
	_equip.pressed.connect(_confirm_action)

func _update_specs() -> void:
	var selected := _effective(_selected_index)
	var equipped := _effective(_equipped_index)
	var comparing := _selected_index != _equipped_index
	_category.text = KIND_LABELS.get(selected.kind, selected.kind)
	if not comparing:
		_category.text += "  ·  已装备"
	_model_name.text = _display_name(selected)
	_description.text = selected.get("detail", "")
	_description.visible = _view == View.BROWSE and not _description.text.is_empty()
	_contract_recommendation.text = contract_recommendation(selected)
	_contract_recommendation.visible = _view == View.BROWSE
	_audio_source.text = "音效 · 实录采样与模拟点火" if selected.has("specs") else "音效 · 通用实录采样"
	_audio_source.visible = _view == View.BROWSE
	_compare_head.visible = comparing and _view == View.BROWSE
	_reference_name.text = "对比 " + _short_name(equipped)
	_reference_name.tooltip_text = _display_name(equipped)
	_action_shortcuts.visible = _view == View.BROWSE and economy != null
	_workshop_button.disabled = not _owns(_selected_index)
	_workshop_button.tooltip_text = "喷漆与改装 · Y" if not _workshop_button.disabled else "购车后可喷漆与改装"
	_redeem_button.tooltip_text = "输入兑换码 · X"
	var price := _price(_selected_index)
	if price > 0:
		_selection_info.text = "%d  美国 MSRP  %s" % [selected.price_model_year, _money(int(selected.price_usd))]
		if economy != null and _owns(_selected_index):
			_selection_info.text += "  ·  已拥有"
	else:
		_selection_info.text = "免费车型"
	_choices.clear()
	_tune_nudges.clear()
	_tune_summary = null
	_code_display = null
	for child in _metrics.get_children():
		_metrics.remove_child(child)
		child.queue_free()
	_comparison.scroll_vertical = 0
	if _view != View.BROWSE:
		_build_action_panel()
	else:
		_build_metric_panels(selected, equipped, comparing)
	_update_action()

func _build_metric_panels(selected: Dictionary, equipped: Dictionary, comparing: bool) -> void:
	var test := Profiles.road_test_for(selected)
	var reference_test := Profiles.road_test_for(equipped) if comparing else {}
	if not test.is_empty():
		var runs := _section("游戏路测 · 原厂状态")
		_add_metrics(runs, ROAD_TEST_ROWS, test, reference_test, comparing)
		_label(runs, "直线全油门 / 100–0 km/h 全力制动", 12, MUTED, _font)

	var specs: Dictionary = selected.get("specs", {})
	if not specs.is_empty():
		var oem := _section("厂商规格")
		var reference_specs: Dictionary = equipped.get("specs", {}) if comparing else {}
		_add_metrics(oem, OEM_ROWS, specs, reference_specs, comparing)
		var links := _row(oem, 16)
		_source_link(links, "规格来源 ↗", specs.source_url)
		var price_url := str(selected.get("msrp_url", ""))
		if price_url != specs.source_url and not price_url.is_empty():
			_source_link(links, "美国 MSRP ↗", price_url)

	var game := _section("游戏设定")
	var game_values := selected.duplicate()
	var reference_values := equipped.duplicate() if comparing else {}
	game_values.merge(selected.get("chassis", {}))
	if comparing:
		reference_values.merge(equipped.get("chassis", {}))
	_add_metrics(game, GAME_ROWS, game_values, reference_values, comparing)

func _source_link(parent: Control, text: String, url: String) -> void:
	var source := LinkButton.new()
	source.text = text
	source.uri = url
	source.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	source.add_theme_font_override("font", _font)
	source.add_theme_font_size_override("font_size", 13)
	source.add_theme_color_override("font_color", ACCENT)
	parent.add_child(source)

func _build_action_panel() -> void:
	var profile := Profiles.ALL[_selected_index]
	match _view:
		View.PURCHASE:
			var panel := _section("确认购车")
			_add_hint(panel, "购买后可在车库使用、喷漆或改装。")
			var price := _price(_selected_index)
			_add_hint(panel, "车辆售价  %s" % _money(price))
			_add_hint(panel, "钱包余额  %s" % _money(int(economy.balance)))
		View.PAINT, View.UPGRADE, View.TUNE:
			var tabs := _row(_metrics, 8)
			for index: int in WORKSHOP_TABS.size():
				var mode: View = WORKSHOP_TABS[index]
				var tab := _button(tabs, WORKSHOP_TITLES[index], 0, 34, mode == _view)
				tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				if mode != _view:
					tab.pressed.connect(_set_view.bind(mode))
			_add_hint(_metrics, "T / L3 返回 · ↑↓ 选择 · ←→ 调节" if _view == View.TUNE
				else "LB / RB 切换 · ↑↓ 选择 · T / L3 深改")
			if _view == View.PAINT:
				var current: String = economy.paint_id(profile)
				for paint: Dictionary in economy.PAINTS:
					var row := _row(_metrics, 8)
					var sample := ColorRect.new()
					sample.custom_minimum_size = Vector2(21, 21)
					sample.color = Color(profile.color if str(paint.color).is_empty() else paint.color)
					sample.size_flags_vertical = Control.SIZE_SHRINK_CENTER
					sample.mouse_filter = Control.MOUSE_FILTER_IGNORE
					row.add_child(sample)
					var label := str(paint.title) + ("  ·  当前" if paint.id == current else "")
					_add_choice(row, label, 34)
			elif _view == View.UPGRADE:
				for key: String in UPGRADE_KEYS:
					var item: Dictionary = economy.UPGRADES[key]
					var level: int = economy.upgrade_level(profile, key)
					var amount: int = economy.upgrade_cost(profile, key)
					var section := _column(_metrics, 2)
					_add_choice(section, "%s  %d/%d  ·  %s" % [item.title, level, int(economy.MAX_LEVEL),
						_money(amount) if amount > 0 else "满级"], 38)
					_add_hint(section, item.description)
			else:
				_build_tune_panel()
			_reveal_choice.call_deferred()
		View.REDEEM:
			var panel := _section("兑换码")
			_code_display = _label(panel, "", 23, ACCENT, _mono)
			_code_display.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_add_hint(panel, "方向键选数字，A 输入，X 提交。键盘可直接输入数字。")
			var grid := GridContainer.new()
			grid.columns = 3
			grid.add_theme_constant_override("h_separation", 6)
			grid.add_theme_constant_override("v_separation", 6)
			panel.add_child(grid)
			for digit: String in KEYPAD:
				_add_choice(grid, digit, 36)

func _add_hint(parent: Control, text: String) -> void:
	var hint := _label(parent, text, 13, MUTED, _font)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _build_tune_panel() -> void:
	for index: int in TUNE_ROWS.size():
		var row := _row(_metrics, 5)
		var previous := _button(row, "‹", 34, 34)
		previous.pressed.connect(_adjust_tune.bind(index, -1))
		_add_choice(row, "", 34)
		var next := _button(row, "›", 34, 34)
		next.pressed.connect(_adjust_tune.bind(index, 1))
		_tune_nudges.append_array([previous, next])
	_add_hint(_metrics, "齿比  极速 ↔ 加速    悬挂  舒适 ↔ 赛道")
	_tune_summary = _label(_metrics, "", 13, MUTED, _font)
	_tune_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

func _update_tune_summary() -> void:
	var profile := Profiles.ALL[_selected_index]
	var final_scale: float = _tune_draft.final_drive_scale
	var stiffness: float = _tune_draft.suspension_stiff
	var ratios: Array = profile.get("ratios", Model.RATIOS)
	var radius := float(profile.get("rolling_radius", 0.0))
	if radius <= 0.0:
		radius = float(profile.get("tire_radius", .31))
	var top_speed: float = float(profile.redline) * TAU / 60.0 * radius * 3.6 \
		/ (float(ratios.back()) * float(profile.final) * final_scale)
	var thrust_to_weight: float = float(_tune_saved.torque) * float(ratios[1]) * float(profile.final) \
		* final_scale / (radius * float(profile.mass) * 9.80665)
	var stock_compliance := float(profile.suspension)
	var compliance := Economy.tuned_suspension(stock_compliance, stiffness)
	var support := "原厂支撑" if is_equal_approx(stiffness, 1.0) else (
		"压弯支撑更强" if stiffness > 1.0 else "颠簸过滤更柔和")
	if not is_equal_approx(stiffness, 1.0) and is_equal_approx(compliance, stock_compliance):
		support = "悬挂顺应度已到边界"
	_tune_summary.text = "最高挡红线约 %.0f km/h · 车辆限速 %.0f km/h\n1 挡理论峰值推重比 %.2f\n%s · 悬挂顺应度 %.0f%%" % [
		top_speed, float(profile.limit), thrust_to_weight, support, compliance * 100.0,
	]

func _update_tune_action() -> void:
	for index: int in TUNE_ROWS.size():
		var slot: String = TUNE_ROWS[index][0]
		var title: String = TUNE_ROWS[index][1]
		var value := "×%.2f" % float(_tune_draft[slot]) if not Economy.CUSTOM_STYLES.has(slot) else \
			str(Economy.CUSTOM_STYLES[slot][_style_option_index(slot)].title)
		_choices[index].text = "%s · %s" % [title, value]
	_update_tune_summary()
	var slot: String = TUNE_ROWS[_choice][0]
	if Economy.CUSTOM_STYLES.has(slot):
		var option: Dictionary = Economy.CUSTOM_STYLES[slot][_style_option_index(slot)]
		if option.id == _tune_saved[slot]:
			_equip.text = "当前风格"
			_equip.disabled = true
		elif option.cost == 0:
			_equip.text = "A   恢复原厂 · 免费"
		else:
			_price_action("A   应用风格", option.cost)
	else:
		var changed := not is_equal_approx(_tune_draft.final_drive_scale, _tune_saved.final_drive_scale) \
			or not is_equal_approx(_tune_draft.suspension_stiff, _tune_saved.suspension_stiff)
		_equip.text = "A   保存齿比与悬挂 · 免费" if changed else "当前调校"
		_equip.disabled = not changed

func _add_choice(parent: Control, text: String, height: int) -> void:
	var index := _choices.size()
	var choice := _button(parent, text, 0, height)
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.toggle_mode = true
	choice.pressed.connect(_click_choice.bind(index))
	_choices.append(choice)

func _click_choice(index: int) -> void:
	_choose(index)
	if _view == View.REDEEM:
		_press_keypad(index)

func _update_action() -> void:
	for index: int in _choices.size():
		_choices[index].set_pressed_no_signal(index == _choice)
		_choices[index].disabled = _awaiting_decision
	for button: Button in _tune_nudges:
		button.disabled = _awaiting_decision
	_status.text = _message
	_status.visible = not _message.is_empty()
	_equip.disabled = _awaiting_decision
	_equip.tooltip_text = "确认 · A / Enter"
	if _awaiting_decision:
		_equip.text = "等待处理…"
		return
	var selected := Profiles.ALL[_selected_index]
	match _view:
		View.BROWSE:
			if _owns(_selected_index):
				_equip.text = "A   返回骑行" if _selected_index == _equipped_index else "A   使用此车"
			else:
				var price := _price(_selected_index)
				_equip.text = "A   查看购车  %s" % _money(price) if price > 0 else "暂无售价"
				_equip.disabled = price <= 0
		View.PURCHASE:
			_price_action("A   确认购买", _price(_selected_index))
		View.PAINT:
			if _choices.is_empty() or economy.PAINTS[_choice].id == economy.paint_id(selected):
				_equip.text = "当前漆色"
				_equip.disabled = true
			else:
				_price_action("A   应用喷漆", int(economy.PAINT_COST))
		View.UPGRADE:
			var key: String = UPGRADE_KEYS[_choice]
			_price_action("A   升级%s" % economy.UPGRADES[key].title, int(economy.upgrade_cost(selected, key)), "已满级")
		View.TUNE:
			_update_tune_action()
		View.REDEEM:
			_code_display.text = _code if not _code.is_empty() else "—"
			_equip.text = "X / Enter   提交兑换码"
			_equip.disabled = _code.is_empty()

func _price_action(action: String, cost: int, unavailable := "暂无售价") -> void:
	var shortfall := cost - int(economy.balance)
	_equip.disabled = cost <= 0 or shortfall > 0
	if cost <= 0:
		_equip.text = unavailable
	elif shortfall > 0:
		_equip.text = "余额不足  ·  差 %s" % _money(shortfall)
	else:
		_equip.text = "%s  %s" % [action, _money(cost)]

func _display_name(bike_profile: Dictionary) -> String:
	return String(bike_profile.get("name", bike_profile.get("model", ""))).get_slice(" · ", 0)

func _short_name(bike_profile: Dictionary) -> String:
	if bike_profile.has("short_name"):
		return bike_profile.short_name
	match String(bike_profile.get("model", "")):
		"bmw_s1000rr":
			return "S 1000 RR"
		"yamaha_mt07":
			return "MT-07"
		"honda_crf1100l":
			return "Africa Twin"
	return _display_name(bike_profile)

func _section(text: String) -> VBoxContainer:
	var section := _column(_metrics, 3)
	var heading := _panel(section, Color("#1b282e"), Color("#1b282e"), 3, 5)
	_label(heading, text, 14, INK, _bold)
	return section

func _add_metrics(section: VBoxContainer, rows: Array, selected: Dictionary, equipped: Dictionary, comparing: bool) -> void:
	for field: Array in rows:
		var key: String = field[0]
		if not selected.has(key) and not equipped.has(key):
			continue
		var row := _row(section, 8)
		row.custom_minimum_size.y = 25
		var caption := _label(row, field[1], 14, MUTED, _font)
		caption.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_value(row, _format_metric(selected, key, field[2]), ACCENT if comparing else INK, _mono, 14)
		if comparing:
			_value(row, _format_metric(equipped, key, field[2]), MUTED, _mono, 14)

func _value(parent: Control, text: String, color: Color, font: Font, pixels: int) -> Label:
	var value := _label(parent, text, pixels, color, font)
	value.custom_minimum_size.x = 96
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	return value

func _format_metric(data: Dictionary, key: String, format: String) -> String:
	if not data.has(key):
		return "—"
	var text := format % data[key]
	match key:
		"model_year":
			var market: String = data.get("market", "")
			var localized: String = {"India": "印度", "Europe": "欧洲"}.get(market, market)
			return text if localized.is_empty() else "%s · %s" % [text, localized]
		"power_kw", "torque_nm":
			var rpm_key := "power_rpm" if key == "power_kw" else "torque_rpm"
			if data.has(rpm_key):
				return "%s\n%d rpm" % [text, data[rpm_key]]
		"seat_height_mm":
			if data.has("seat_height_low_mm"):
				return "%d–%s" % [data.seat_height_low_mm, text]
		"transmission":
			if text.ends_with("-speed manual"):
				return "%s 挡手动" % text.get_slice("-", 0)
	return text

func _fit_layout() -> void:
	var compact := size.x < 1200.0 or size.y < 780.0
	var margin_x := 24 if compact else 36
	var margin_y := 18 if compact else 26
	for side: String in ["margin_left", "margin_right"]:
		_outer.add_theme_constant_override(side, margin_x)
	for side: String in ["margin_top", "margin_bottom"]:
		_outer.add_theme_constant_override(side, margin_y)
	_spec_panel.custom_minimum_size.x = 376 if compact else 438
	_model_name.add_theme_font_size_override("font_size", 28 if compact else 32)
	_reveal_selection.call_deferred()

func _label(parent: Control, text: String, pixels: int, color: Color, font: Font) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", font)
	label.add_theme_font_size_override("font_size", pixels)
	label.add_theme_color_override("font_color", color)
	parent.add_child(label)
	return label

func _button(parent: Control, text: String, minimum_width: int, height: int, primary: bool = false) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(minimum_width, height)
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_override("font", _bold)
	button.add_theme_font_size_override("font_size", 16 if primary else 14)
	button.add_theme_color_override("font_color", BACKDROP if primary else INK)
	button.add_theme_color_override("font_hover_color", BACKDROP if primary else INK)
	button.add_theme_color_override("font_focus_color", BACKDROP if primary else INK)
	button.add_theme_color_override("font_pressed_color", BACKDROP if primary else ACCENT)
	button.add_theme_color_override("font_hover_pressed_color", BACKDROP if primary else ACCENT)
	button.add_theme_stylebox_override("normal", _style(ACCENT if primary else SURFACE, EDGE, 1, 4, 12))
	button.add_theme_stylebox_override("hover", _style(Color("#a2f3e5") if primary else Color("#25343c"), ACCENT, 1, 4, 12))
	button.add_theme_stylebox_override("pressed", _style(Color("#4bb2a4") if primary else Color("#1b3537"), ACCENT, 1, 4, 12))
	var focus := _style(Color.TRANSPARENT, INK if primary else ACCENT, 2, 4, 12)
	focus.draw_center = false
	button.add_theme_stylebox_override("focus", focus)
	parent.add_child(button)
	return button

func _style(fill: Color, border: Color, width: int, radius: int, pad: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = pad
	style.content_margin_right = pad
	style.content_margin_top = pad
	style.content_margin_bottom = pad
	return style

func _panel(parent: Control, fill: Color, border: Color, radius: int, pad: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.add_theme_stylebox_override("panel", _style(fill, border, 1, radius, pad))
	parent.add_child(panel)
	return panel

func _column(parent: Control, spacing: int) -> VBoxContainer:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", spacing)
	parent.add_child(box)
	return box

func _row(parent: Control, spacing: int) -> HBoxContainer:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", spacing)
	parent.add_child(box)
	return box

func _rule(parent: Control) -> void:
	var line := ColorRect.new()
	line.color = EDGE
	line.custom_minimum_size.y = 1
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(line)

static func contract_recommendation(profile: Dictionary) -> String:
	const Jobs := preload("res://scripts/ride_passenger_jobs.gd")
	var tags := PackedStringArray()
	if Jobs.tire_adapted(profile):
		tags.append("路况专享 · 升级胎 +10% 适配")
	elif Jobs.terrain_adapted(profile):
		tags.append("雨雪 / 山路专享 · +10% 适配")
	match profile.kind:
		"sport": tags.append("高速加急优选")
		"touring", "cruiser", "city": tags.append("平稳专车推荐")
		"street", "motard": tags.append("灵活压弯 · 短程加急")
		"adv", "dirt": tags.append("崎岖路段优选")
	return "  /  ".join(tags)

func _build_studio() -> void:
	var room := Node3D.new()
	_studio.add_child(room)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("#111413")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("#d8e7ed")
	environment.ambient_light_energy = 0.48
	environment.ssao_enabled = true
	environment.ssao_radius = .19
	environment.ssao_intensity = 1.12
	environment.ambient_light_sky_contribution = 0.0
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.10
	environment.tonemap_agx_white = 14.0
	var skylight := ProceduralSkyMaterial.new()
	skylight.sky_top_color = Color("#bac4ca")
	skylight.sky_horizon_color = Color("#565d5d")
	skylight.ground_horizon_color = skylight.sky_horizon_color
	skylight.ground_bottom_color = Color("#171b1c")
	skylight.sun_angle_max = 0.0
	environment.sky = Sky.new()
	environment.sky.sky_material = skylight
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	room.add_child(world_environment)

	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(52.0, 52.0)
	var floor_surface := ShaderMaterial.new()
	floor_surface.shader = STUDIO_FLOOR
	_mesh(room, floor_mesh, floor_surface, -0.007).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sweep := CylinderMesh.new()
	sweep.top_radius = 14.0
	sweep.bottom_radius = 14.0
	sweep.height = 16.0
	sweep.cap_top = false
	sweep.cap_bottom = false
	sweep.radial_segments = 48
	_mesh(room, sweep, floor_surface, 7.5).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_deck(room, 1.30, 0.055, 0.024, Color("#252c31"), 0.34)
	_deck(room, 1.28, 0.008, 0.055, Color("#778382"), 0.58)
	_deck(room, 1.26, 0.010, 0.063, Color("#222b2d"), 0.24)

	# 主光负责接触阴影，轮廓与低位补光只作用在独立展台。
	var key := DirectionalLight3D.new()
	key.light_color = Color("#fff0da")
	key.light_energy = 1.55
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 8.0
	key.shadow_blur = 1.24
	key.shadow_normal_bias = .55
	room.add_child(key)
	key.position = Vector3(2.2, 4.2, -2.8)
	key.look_at(Vector3.ZERO)
	_softbox(room, Vector3(-1.45, 1.85, 2.30), Color("#90d9ed"), 2.25)
	_softbox(room, Vector3(1.95, .74, 1.15), Color("#ddd9d1"), 1.25)

	_pivot = Node3D.new()
	room.add_child(_pivot)
	_camera = Camera3D.new()
	_camera.near = 0.05
	_camera.far = 55.0
	_camera.fov = 35.0
	_camera.current = true
	room.add_child(_camera)
	_stage.resized.connect(_frame_bike)
	_frame_bike()

func _softbox(parent: Node3D, position_in_room: Vector3, color: Color, energy: float) -> void:
	var light := OmniLight3D.new()
	light.position = position_in_room
	light.light_color = color
	light.light_energy = energy
	light.omni_range = 6.0
	light.omni_attenuation = 1.25
	parent.add_child(light)

func _deck(parent: Node3D, radius: float, height: float, elevation: float, color: Color, metallic: float) -> void:
	var drum := CylinderMesh.new()
	drum.top_radius = radius
	drum.bottom_radius = radius
	drum.height = height
	drum.radial_segments = 96
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = 0.69
	_mesh(parent, drum, material, elevation)

func _mesh(parent: Node3D, mesh: Mesh, material: Material, elevation: float) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position.y = elevation
	parent.add_child(instance)
	return instance

func _load_preview() -> void:
	if _preview != null:
		_pivot.remove_child(_preview)
		_preview.queue_free()
		_preview = null
	_preview_index = -1
	_pivot.rotation.y = 0.0
	var bike := Visual.new()
	bike.profile = _effective(_selected_index)
	_pivot.add_child(bike)
	bike.install_ride_cockpit()
	if bike.display_label != null:
		bike.update_dashboard(0.0, 0.0, 0)
	var bounds := _mesh_bounds(bike, AABB())
	if not bounds.has_volume():
		bike.queue_free()
		_loading.text = "车辆预览不可用"
		_draw_studio()
		return
	var center := bounds.get_center()
	bike.position = Vector3(-center.x, DECK_HEIGHT - bounds.position.y, -center.z)
	_bike_height = bounds.size.y
	_bike_radius = Vector2(bounds.size.x, bounds.size.z).length() * 0.5
	_pivot.rotation.y = _turn_target
	_preview_index = _selected_index
	_preview = bike
	_loading.hide()
	_sync_preview_paint()
	_frame_bike()

func _mesh_bounds(node: Node3D, bounds: AABB) -> AABB:
	var merged := bounds
	if node is MeshInstance3D and node.mesh != null and node.visible:
		var mesh_bounds: AABB = node.global_transform * node.get_aabb()
		merged = merged.merge(mesh_bounds) if merged.has_surface() else mesh_bounds
	for child in node.get_children():
		if child is Node3D and child.visible:
			merged = _mesh_bounds(child, merged)
	return merged

func _frame_bike() -> void:
	var aspect := _stage.size.x / maxf(_stage.size.y, 1.0)
	var target := Vector3(0.0, DECK_HEIGHT + _bike_height * 0.44, 0.0)
	var height := _bike_height * 1.25 + _bike_radius * sin(_tilt) * 1.65
	var width := _bike_radius * 2.44 / maxf(0.65, aspect)
	var distance := maxf(1.90, maxf(height, width)) / (2.0 * tan(deg_to_rad(_camera.fov * 0.5))) + 0.48
	var direction := Vector3(0.88 * cos(_tilt), sin(_tilt), -0.475 * cos(_tilt)).normalized()
	_camera.position = target + direction * distance
	_camera.look_at(target)
	_draw_studio()

func _draw_studio() -> void:
	if is_visible_in_tree():
		_studio.render_target_update_mode = SubViewport.UPDATE_ONCE
