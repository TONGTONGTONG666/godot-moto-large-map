"""Shape the upper cockpit and fixed bodywork around the existing steering axle."""

import bpy


def ramp(start, end, value):
    t = max(0.0, min(1.0, (value - start) / (end - start)))
    return t * t * (3.0 - 2.0 * t)


def reshape(obj, shape):
    if obj.type == "EMPTY":
        matrix = obj.matrix_world.copy()
        point = matrix.translation.copy()
        shape(point)
        matrix.translation = point
        obj.matrix_world = matrix
        return

    matrix = obj.matrix_world.copy()
    inverse = matrix.inverted()

    def adjust(local):
        point = matrix @ local
        shape(point)
        return inverse @ point

    if obj.type == "MESH":
        for vertex in obj.data.vertices:
            vertex.co = adjust(vertex.co)
        obj.data.update()
    elif obj.type == "CURVE":
        for spline in obj.data.splines:
            for point in spline.bezier_points:
                point.co = adjust(point.co)
            for point in spline.points:
                point.co = (*adjust(point.co.to_3d()), point.co.w)


def make_clearance(kind, body, steering):
    pivot = steering.matrix_world.translation.copy()

    # The rake, fork feet and axle stay in their original locations. The
    # street, sport and cruiser parts taper into taller upper clamps.
    upper_rise, advance = {
        "street": (.065, .035), "city": (.064, .025), "sport": (.098, .018),
        "cruiser": (.046, .016), "adv": (.024, .009), "touring": (.024, .009),
    }.get(kind, (0.0, 0.0))

    def bar(point):
        relative_height = point.z - pivot.z
        fade = ramp(-.035, .100 if kind != "sport" else .022, relative_height)
        point.y -= advance * fade
        point.z += upper_rise * fade

    def relief(point):
        distance = point.y - pivot.y
        zone = ramp(-.17, -.067, distance) * (1.0 - ramp(.035, .32, distance))
        height = ramp(pivot.z-.115, pivot.z-.020, point.z)
        strength = zone * height
        point.y += strength * {
            "street": .142, "city": .147, "cruiser": .090,
            "adv": -.080, "touring": -.080, "sport": .074,
        }.get(kind, 0.0)
        if kind in {"adv", "touring"}:
            point.x *= 1.0 - strength*.57*(1.0-ramp(.13, .28, abs(point.x)))
        if kind == "sport":
            # Sculpt the fixed fairing around the clip-ons at either lock.
            point.z -= strength * .152

    shape_parts = {
        "street": ("body_5", "body_17", "Sculpted tank shell", "Tank shoulder"),
        "city": ("body_5", "body_16", "body_17", "Tank shoulder"),
        "cruiser": ("body_5", "body_16", "body_17"),
        "adv": ("body_0",), "touring": ("body_0",),
        "sport": ("body_0", "body_11", "body_12"),
    }.get(kind, ())
    for obj in list(body.children):
        if obj.name.startswith(shape_parts):
            reshape(obj, relief)
        if kind in {"adv", "touring"} and obj.name == "body_6":
            def collar_clearance(point):
                longitudinal = point.y - pivot.y
                zone = ramp(-.28, -.16, longitudinal) * (1.0-ramp(.065, .28, longitudinal))
                height = ramp(pivot.z-.235, pivot.z-.135, point.z) * (1.0-ramp(pivot.z+.095, pivot.z+.17, point.z))
                point.x *= 1.0 - .86*zone*height
            reshape(obj, collar_clearance)
        if kind in {"adv", "touring"} and obj.name.startswith(
                ("screen_", "Curved touring screen", "Screen mount")):
            def screen_clearance(point):
                point.y -= .085 + .143 * ramp(1.002, 1.131, point.z)
            reshape(obj, screen_clearance)
        if kind == "sport" and obj.name.startswith(("Instrument ", "RideDial")):
            def instrument_clearance(point):
                point.y -= .186
            reshape(obj, instrument_clearance)

    if upper_rise > 0:
        for obj in list(steering.children):
            if obj.type in {"MESH", "CURVE"} or obj.name in {"GripLeft", "GripRight", "RideDial", "StreetDial"}:
                reshape(obj, bar)

    if kind in {"dirt", "motard"}:
        shroud = bpy.data.objects.get("steer_4")
        if shroud is not None:
            def enduro_clearance(point):
                point.y -= .125 * ramp(pivot.z-.205, pivot.z-.015, point.z)
            reshape(shroud, enduro_clearance)

    bpy.context.view_layer.update()
