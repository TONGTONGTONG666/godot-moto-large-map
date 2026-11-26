extends RefCounted

static func cafe(put: Callable) -> void:
	var wood := Color("#977054")
	var frame := Color("#424b46")
	put.call("round", Vector3(0,1.24,0),Vector3(.066,2.48,.066),frame)
	put.call("cone", Vector3(0,2.32,0),Vector3(2.82,.50,2.82),Color("#ab6c50"))
	put.call("round", Vector3(0,2.075,0),Vector3(2.82,.075,2.82),Color("#ddd0ad"))
	put.call("round", Vector3(0,.75,0),Vector3(1.05,.075,1.05),wood)
	put.call("round", Vector3(0,.08,0),Vector3(.46,.13,.46),frame)
	for side: float in [-1.,1.]:
		put.call("box",Vector3(side*.84,.43,0),Vector3(.44,.065,.44),wood)
		put.call("box",Vector3(side*1.04,.66,0),Vector3(.064,.44,.44),wood)
		for leg: float in [-.16,.16]:
			put.call("box",Vector3(side*.84,.216,leg),Vector3(.33,.42,.043),frame)

static func hydrant(put: Callable) -> void:
	var red := Color("#a3382d")
	var white := Color("#d9d8be")
	put.call("round",Vector3(0,.07,0),Vector3(.38,.14,.38),red.darkened(.18))
	put.call("round",Vector3(0,.37,0),Vector3(.244,.59,.244),red)
	put.call("box",Vector3(0,.47,0),Vector3(.42,.135,.135),red)
	for side: float in [-1.,1.]:
		put.call("box",Vector3(.221*side,.47,0),Vector3(.064,.16,.16),white)
	put.call("round",Vector3(0,.625,0),Vector3(.30,.064,.30),white)
	put.call("cone",Vector3(0,.71,0),Vector3(.27,.12,.27),red)

static func bin(put: Callable) -> void:
	put.call("round",Vector3(0,.47,0),Vector3(.48,.89,.48),Color("#50635c"))
	put.call("round",Vector3(0,.93,0),Vector3(.53,.084,.53),Color("#36413e"))
	put.call("round",Vector3(0,.977,0),Vector3(.29,.012,.29),Color("#192320"))
