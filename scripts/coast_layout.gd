extends RefCounted
## Shared metre-scale layout used by the editable map baker and runtime queries.
static func road_height(z: float) -> float:
	return 12.0 + 3.0 * sin(z / 110.0)

static func bend(z: float) -> float:
	return 22.0*sin(z/55.0)*(1.0-smoothstep(220.0,340.0,absf(z)))

static func mapped_x(x: float,z: float) -> float:
	return x + bend(z)*smoothstep(40.0,180.0,x)

static func road_point(angle: float) -> Vector3:
	var z: float = 555.0*sin(angle)
	return Vector3(mapped_x(450.0*cos(angle),z),road_height(z),z)

static func trail_x(angle: float) -> float:
	var rise := cos(angle*PI/1.1)
	return -(450.0-28.0*rise)*cos(angle)

static func height_at(x: float, z: float) -> float:
	var unbent_x: float = x-bend(z)*smoothstep(40.0,180.0,x)
	var radius: float = Vector2(unbent_x / 450.0, z / 555.0).length()
	var inland: float = (1.0 - radius) * 480.0
	var ridges: float = 18.0 + 9.0 * sin(z / 73.0 + x / 90.0) + 5.0 * sin(x / 37.0 - z / 48.0)
	var detail: float = (sin(x*.18)*cos(z*.15)*.65 + sin(x*.057+z*.09)*1.6)
	var hill: float = smoothstep(10.0, 66.0, inland) * ridges
	var shore: float = smoothstep(7.0, 40.0, -inland)
	var natural: float = road_height(z) + hill + detail * smoothstep(9.0, 26.0, absf(inland)) - shore * 19.0
	if x < -320.0 and absf(z) < 555.0*sin(.55):
		var angle := asin(z/555.0)
		var edge := absf(x-trail_x(angle))
		var weight := (1.0-smoothstep(3.5, 12.0, edge))*(1.0-smoothstep(.48, .55, absf(angle)))
		var rise := cos(angle*PI/1.1)
		var grade := road_height(z)+rise*rise*(8.0+1.4*sin(z/27.0))
		natural = lerpf(natural, grade, weight)
	# Blend the inland town into surrounding hills; keep the coastal road unchanged.
	var city_distance: float = maxf(absf(x-315.0)-85.0,absf(z+160.0)-70.0)
	var city_weight: float = 1.0-smoothstep(0.0,25.0,city_distance)
	return lerpf(natural,road_height(-140.0),city_weight)
