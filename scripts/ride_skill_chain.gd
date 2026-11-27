extends RefCounted

const Economy = preload("res://scripts/ride_economy.gd")
const Stunts = preload("res://scripts/ride_stunts.gd")
const Dynamics = preload("res://scripts/ride_dynamics.gd")
const Traffic = preload("res://scripts/coast_traffic.gd")

const CHAIN_SECONDS := 3.0
const BREAK_SECONDS := 1.1
const BANK_SECONDS := 2.2
const STYLE_INTERVAL := .5
const SLIPSTREAM_INTERVAL := 1.0
const PASS_COOLDOWN := 3.5
const PASS_RADIUS := 3.9
const MAX_MULTIPLIER := 5.0

var total_points := 0
var multiplier := 1.0
var chain_timer := 0.0
var action_text := ""
var receipt_text := ""
var receipt_points := 0
var receipt_seconds := 0.0
var interrupted := false

var _clock := 0.0
var _style_time := 0.0
var _slipstream_time := 0.0
var _feature_time := 0.0
var _air_time := 0.0
var _landing_wait := 0.0
var _had_support := false
var _pass_ready_at: Dictionary[int, float] = {}
var _car_positions: Dictionary[int, Vector2] = {}

## slipstream 接收有效跟车时的尾流强度，脱离前车时传入 0。
func step(delta: float, economy: Economy, enabled: bool, disrupted: bool, speed: float,
		lean: float, stunt: Stunts, dynamics: Dynamics, stable_landing: bool,
		previous: Vector3, position: Vector3, traffic: Traffic = null, slipstream: float = 0.0) -> void:
	_clock += delta
	_receipt_tick(delta)
	for id: int in _pass_ready_at.keys():
		if _clock >= _pass_ready_at[id]:
			_pass_ready_at.erase(id)
	if disrupted:
		break_chain()
		return
	if not enabled:
		_clear_chain()
		return

	var front := dynamics.front_contact.grounded
	var rear := dynamics.rear_contact.grounded
	var points_at_start := total_points
	_sample_jump(delta, front, rear, stable_landing)
	if traffic != null and speed >= 50.0:
		_sample_traffic(traffic, previous, position)
	else:
		_car_positions.clear()

	var clean := front and rear and not dynamics.limited and not stunt.sliding and absf(stunt.slip) < .065
	var speeding := clean and speed >= 110.0
	var cornering := clean and absf(lean) >= deg_to_rad(21.0)
	var drifting := rear and stunt.sliding and absf(stunt.slip) >= deg_to_rad(9.0)
	var lifting := rear and stunt.lifting and stunt.pitch >= deg_to_rad(6.0)
	var drafting := clean and speed >= 55.0 and slipstream >= .4
	if drafting:
		_slipstream_time += delta
		while _slipstream_time + .000001 >= SLIPSTREAM_INTERVAL:
			_slipstream_time = maxf(0.0, _slipstream_time - SLIPSTREAM_INTERVAL)
			_award("真空尾流", 45, .1, true)
	else:
		_slipstream_time = 0.0
	if speeding or cornering or drifting or lifting:
		_style_time += delta
		while _style_time + .000001 >= STYLE_INTERVAL:
			_style_time = maxf(0.0, _style_time - STYLE_INTERVAL)
			if drifting:
				_award("动力漂移", 70, .1)
			elif lifting:
				_award("独轮翘头", 65, .1)
			else:
				if speeding:
					_award("极速疾驰", 40, .1)
				if cornering:
					_award("丝滑压弯", 45, .1)
		if total_points > 0:
			chain_timer = CHAIN_SECONDS
	else:
		_style_time = 0.0
		# 即时动作触发的这一帧保留完整的续命时间。
		if total_points == points_at_start and not drafting:
			chain_timer = maxf(0.0, chain_timer - delta)
		if total_points > 0 and chain_timer <= .000001:
			_settle(economy)

func break_chain() -> void:
	if total_points > 0:
		interrupted = true
		receipt_text = "连击中断"
		receipt_points = 0
		receipt_seconds = BREAK_SECONDS
	_clear_chain()

func _receipt_tick(delta: float) -> void:
	receipt_seconds = maxf(0.0, receipt_seconds - delta)
	_feature_time = maxf(0.0, _feature_time - delta)

func _sample_jump(delta: float, front: bool, rear: bool, stable: bool) -> void:
	if not front and not rear:
		if _had_support:
			_air_time += delta
		_landing_wait = 0.0
		return
	if front and rear:
		if _air_time + .000001 >= .20 and stable:
			_award("飞跃腾空", 180, .25, true)
		_air_time = 0.0
		_landing_wait = 0.0
	elif _air_time > 0.0:
		_landing_wait += delta
		if _landing_wait > .25 or not stable:
			_air_time = 0.0
	_had_support = true

func _sample_traffic(traffic: Traffic, previous: Vector3, position: Vector3) -> void:
	var start := Vector2(previous.x, previous.z)
	var end := Vector2(position.x, position.z)
	var direction := start.direction_to(end)
	var positions: Dictionary[int, Vector2] = {}
	for car: Dictionary in traffic.cars:
		_sample_car(car.body, start, end, direction, positions)
	if traffic.regional != null:
		for car in traffic.regional._cars:
			_sample_car(car.rig.body, start, end, direction, positions)
	_car_positions = positions

func _sample_car(body: Node3D, start: Vector2, end: Vector2, direction: Vector2,
		positions: Dictionary[int, Vector2]) -> void:
	if not body.is_visible_in_tree():
		return
	var at := Vector2(body.global_position.x, body.global_position.z)
	var id := body.get_instance_id()
	positions[id] = at
	if direction.is_zero_approx() or _pass_ready_at.has(id):
		return
	var start_gap: Vector2 = _car_positions.get(id, at) - start
	var end_gap := at - end
	var before := start_gap.dot(direction)
	var after := end_gap.dot(direction)
	if before > 0.0 and after <= 0.0:
		var separation := start_gap.lerp(end_gap, before / (before - after))
		if separation.length() < PASS_RADIUS:
			_pass_ready_at[id] = _clock + PASS_COOLDOWN
			_award("惊险擦肩", 150, .25, true)

func _award(label: String, points: int, increment: float, featured: bool = false) -> void:
	total_points += roundi(points * multiplier)
	multiplier = minf(MAX_MULTIPLIER, snappedf(multiplier + increment, .05))
	chain_timer = CHAIN_SECONDS
	if featured or _feature_time <= 0.0:
		action_text = "%s · +%d" % [label, points]
	if featured:
		_feature_time = .85

func _settle(economy: Economy) -> void:
	if total_points >= 100:
		var reward := clampi(roundi(total_points * .05), 10, 120)
		var before := economy._snapshot()
		economy.balance = mini(Economy.CASH_LIMIT, economy.balance + reward)
		var credited: int = economy.balance - before.balance
		interrupted = false
		receipt_seconds = BANK_SECONDS
		receipt_points = total_points
		receipt_text = "连击结算 · +$%d" % credited if economy._commit(before) else "连击结算 · 奖金未入账"
	_clear_chain()

func _clear_chain() -> void:
	total_points = 0
	multiplier = 1.0
	chain_timer = 0.0
	action_text = ""
	_style_time = 0.0
	_slipstream_time = 0.0
	_feature_time = 0.0
	_air_time = 0.0
	_landing_wait = 0.0
	_had_support = false
	_car_positions.clear()
