"""Build the editable real-bike-inspired meshes and their Godot contact rigs."""

import argparse
import math
import sys
from dataclasses import dataclass
from pathlib import Path

import bpy
from mathutils import Vector

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_contact_bikes import empty_at, guard_shell, join_small_parts, mesh_part
from build_east_bikes import box
from build_street_650 import MODELS, cylinder, loft, material, reflected, solid, tube


@dataclass(frozen=True)
class Spec:
    wheelbase: float
    seat: float
    rake: float
    front: tuple[float, float, float]
    rear: tuple[float, float, float]
    fork_top: float
    fork_half: float
    grip: tuple[float, float, float]
    peg: tuple[float, float, float]
    front_disc: float
    rear_disc: float
    paint: str
    accent: str
    rim: str
    fork: str


SPECS = {
    "bmw_s1000rr": Spec(
        1.456, .832, 23.6, (.060, .300, .216), (.095, .320, .216), .969, .109,
        (.306, -.421, .963), (.235, .325, .367), .160, .110,
        "EDF4FD", "D71B41", "222F42", "C2A06C",
    ),
    "yamaha_mt07": Spec(
        1.395, .805, 24.3, (.060, .300, .216), (.090, .315, .216), .962, .103,
        (.344, -.378, 1.035), (.240, .305, .340), .149, .1225,
        "44566A", "5BE0DF", "4FC6CD", "343942",
    ),
    "honda_crf1100l": Spec(
        1.575, .850, 27.5, (.045, .348, .267), (.075, .334, .229), 1.061, .101,
        (.377, -.361, 1.124), (.265, .296, .540), .155, .128,
        "DC2133", "F2F1E3", "C7A15A", "D3A852",
    ),
}

LATERAL = (1, 0, 0)
FORWARD = (0, -1, 0)
ROAD_FENDER_GAP = .016


def finishes(spec):
    return {
        "paint": material("Clearcoated body paint", spec.paint, .21, .26, .23),
        "accent": material("Inlaid livery", spec.accent, .17, .30, .19),
        "blue": material("Deep racing blue", "244EAA", .29, .29, .23),
        "rim": material("Anodized rim", spec.rim, .52, .29),
        "fork": material("Hard anodized fork", spec.fork, .63, .29),
        "dark": material("Grain molded graphite", "262D36", .08, .47),
        "frame": material("Powdercoated frame", "353D47", .32, .44),
        "case": material("Bead blasted engine alloy", "66696C", .55, .42),
        "steel": material("Machined stainless", "B7C3CD", .71, .27),
        "titanium": material("Brushed titanium", "9C8370", .73, .39),
        "heat": material("Heat stained header collars", "786077", .64, .37),
        "rubber": material("Silica tire carcass", "27292A", .0, .80),
        "groove": material("Tire cuts and seals", "181C20", .0, .86),
        "seat": material("Textured black vinyl", "2C3139", .0, .67),
        "seam": material("Saddle piping", "77828B", .06, .56),
        "white_led": material("Cool white LED", "C6EAFF", .02, .24, .18, 2.0),
        "red_led": material("Red light guide", "FC2A40", .02, .22, .28, 1.3),
        "amber": material("Amber signal optic", "EE8C39", .06, .28, .18, .6),
        "optic": material("Blue projector glass", "6ECAE8", .42, .16, .48, .23),
        "lcd": material("Polarized TFT glass", "15333E", .21, .23, .5),
        "mirror": material("Tinted mirror silver", "768A9B", .78, .16, .22),
        "screen": material("Tinted polycarbonate", "507F9D", .0, .19, .34),
    }


def rotate_faces(rings, sides):
    return [(band * sides + step, band * sides + (step + 1) % sides,
             (band + 1) * sides + (step + 1) % sides, (band + 1) * sides + step)
            for band in range(rings - 1) for step in range(sides)]


def around_axle(center, across, radius, angle):
    return (center[0] + across, center[1] + radius * math.sin(angle),
            center[2] + radius * math.cos(angle))


def turned(name, center, profile, mat, parent, sides=80):
    vertices = [around_axle(center, across, radius, math.tau * step / sides)
                for across, radius in profile for step in range(sides)]
    return mesh_part(name, vertices, rotate_faces(len(profile), sides), mat, parent)


def beam(name, start, end, radius, mat, parent, sides=12):
    start, end = Vector(start), Vector(end)
    direction = (end - start).normalized()
    across = direction.cross(Vector((1, 0, 0)))
    if across.length_squared < .01:
        across = direction.cross(Vector((0, 1, 0)))
    across.normalize()
    up = direction.cross(across)
    vertices = [point + radius * (math.cos(step * math.tau / sides) * across
                                  + math.sin(step * math.tau / sides) * up)
                for point in (start, end) for step in range(sides)]
    faces = rotate_faces(2, sides) + [tuple(reversed(range(sides))), tuple(range(sides, 2 * sides))]
    obj = mesh_part(name, vertices, faces, mat, parent)
    for face in obj.data.polygons:
        face.use_smooth = sides > 8 and len(face.vertices) == 4
    return obj


def bolt(name, center, axis, radius, mat, parent, depth=.006):
    delta = Vector(axis).normalized() * depth / 2
    return beam(name, Vector(center) - delta, Vector(center) + delta, radius, mat, parent, 6)


def point_on_line(start, direction, height):
    return Vector(start) + Vector(direction) * ((height - start[2]) / direction[2])


def tread(name, hub, width, radius, trail, mats, wheel):
    vertices, faces = [], []
    lanes = (-.66, -.33, 0, .33, .66) if trail else (-.65, -.29, .29, .65)
    count = 38 if trail else 32
    for row, lane in enumerate(lanes):
        for step in range(count):
            angle = math.tau * (step + .36 * row) / count
            start = len(vertices)
            half_span = .044 if trail else .023
            half_lane = .148 if trail else .131
            for depth in ((-.016, 0.0) if trail else (-.002, .0008)):
                for lateral, circum in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    fraction = lane + lateral * half_lane
                    rise = radius - width * (1 - math.sqrt(1 - fraction * fraction))
                    steer = (.009 if trail else .061) * lateral * (1 if lane < 0 else -1)
                    vertices.append(around_axle(hub, width * fraction, rise + depth,
                                                angle + circum * half_span + steer))
            faces.extend(tuple(start + index for index in face) for face in
                         ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4),
                          (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)))
    obj = mesh_part(name, vertices, faces, mats["rubber" if trail else "groove"], wheel)
    for face in obj.data.polygons:
        face.use_smooth = False


def rotor(hub, plane, radius, trail, mats, wheel, rear):
    sides = 96
    vertices, faces = [], []
    tracks = (.71, .77, .83, .91, 1.0)
    for step in range(sides):
        angle = math.tau * step / sides
        tip = 1 - .012 * (1 + math.cos(12 * angle)) if trail else 1
        for band, track in enumerate(tracks):
            vertices.append(around_axle(hub, plane, radius * track * tip,
                                        angle + .022 * (band % 2)))
    for step in range(sides):
        following = (step + 1) % sides
        for band in range(len(tracks) - 1):
            if (band == 1 and step % 8 in (1, 2)) or (band == 2 and step % 8 in (4, 5)):
                continue
            faces.append((5 * step + band, 5 * following + band,
                          5 * following + band + 1, 5 * step + band + 1))
    disk = mesh_part("Perforated brake rotor", vertices, faces, mats["steel"], wheel)
    disk.modifiers.new("Steel rotor thickness", "SOLIDIFY").thickness = .004
    count = 6 if rear else 8
    for step in range(count):
        angle = math.tau * step / count
        root = around_axle(hub, plane * .62, .042, angle - .18)
        crown = around_axle(hub, plane, radius * .734, angle)
        beam("Floating carrier arm", root, crown, .009, mats["frame"], wheel)
        bolt("Rotor bobbin", crown, LATERAL, .006, mats["steel"], wheel, .009)


def road_spokes(model_id, hub, half, rim, mats, wheel):
    stars = 5
    split = .198 if model_id == "bmw_s1000rr" else .117
    for index in range(stars):
        angle = math.tau * index / stars
        for branch in (-1, 1):
            fork = .51 if model_id == "bmw_s1000rr" else .30
            outline = [(.042, -.13), (rim * fork, -.075), (rim - .006, branch * split - .035),
                       (rim - .006, branch * split + .035), (rim * fork, .085), (.042, .13)]
            face = [around_axle(hub, half * .33, rad, angle + sweep) for rad, sweep in outline]
            solid("Sculpted cast wheel spoke", face, (-half * .66, 0, 0), mats["rim"], wheel, .002)


def wire_spokes(hub, half, rim, mats, wheel):
    for step in range(36):
        angle = math.tau * step / 36
        side = 1 if step % 2 == 0 else -1
        cross = 1 if step % 4 < 2 else -1
        start = around_axle(hub, side * half * .60, .047, angle + cross * .285)
        end = around_axle(hub, -side * half * .40, rim - .007, angle)
        beam("Cross-laced steel spoke", start, end, .0025, mats["steel"], wheel, 8)
        neck = Vector(end).lerp(Vector(start), .075)
        beam("Swaged spoke nipple", neck, end, .0045, mats["titanium"], wheel, 8)


def wheel_mesh(model_id, dims, hub, wheel, mats, is_front):
    half, radius, rim = dims
    trail = model_id == "honda_crf1100l"
    bead = [(-half * .68, rim - .008), (-half * .88, rim + .009),
            (-half, radius - half * .55)]
    shoulder = [(half * fraction, radius - half * (1 - math.sqrt(1 - fraction * fraction))
                 - (.007 if trail else .0005)) for fraction in (-.93, -.77, -.52, -.27, 0, .27, .52, .77, .93)]
    profile = bead + shoulder + [(-width, rad) for width, rad in reversed(bead)]
    turned("Radial tire", hub, profile + [profile[0]], mats["rubber"], wheel, 112)
    tread("Staggered tread blocks" if trail else "Directional tread cuts",
          hub, half, radius, trail, mats, wheel)
    lip = half * (.72 if trail else .78)
    hoop = [(-lip, rim - .012), (-lip, rim + .005), (-lip + .008, rim + .006),
            (-lip + .012, rim - .004), (lip - .012, rim - .004), (lip - .008, rim + .006),
            (lip, rim + .005), (lip, rim - .012), (-lip, rim - .012)]
    turned("Alloy rim barrel", hub, hoop, mats["rim"], wheel)
    for side in (-1, 1):
        strip = lip * side
        turned("Rim edge", hub, [(strip + side * .001, rim - .008), (strip + side * .001, rim - .004),
                                 (strip, rim - .004), (strip, rim - .008), (strip + side * .001, rim - .008)],
               mats["accent" if model_id == "bmw_s1000rr" else "rim"], wheel)
    cylinder("Wheel hub", hub, .049 if trail else .052, half * 1.55, mats["case"], wheel, LATERAL)
    if trail:
        wire_spokes(hub, half, rim, mats, wheel)
    else:
        road_spokes(model_id, hub, half, rim, mats, wheel)
    spec = SPECS[model_id]
    for side in (-1, 1) if is_front else (-1,):
        plane = side * (half + .009) if is_front else -half + .014
        rotor(hub, plane, spec.front_disc if is_front else spec.rear_disc, trail, mats, wheel, not is_front)
    marker = empty_at("FrontTireSection" if is_front else "RearTireSection", wheel, hub)
    marker.location = (half, 0, radius)


def caliper(hub, side, disc_radius, across, mats, hardware):
    where = around_axle(hub, across * side, disc_radius - .007, math.radians(58))
    housing = loft("Radial caliper casting", [
        (where[1] - .037, .015, where[2] - .014, where[2] + .017),
        (where[1] - .019, .025, where[2] - .023, where[2] + .030),
        (where[1] + .025, .022, where[2] - .022, where[2] + .030),
        (where[1] + .041, .014, where[2] - .010, where[2] + .017),
    ], mats["dark"], hardware)
    housing.location.x += where[0]
    for shift in (-.019, .019):
        bolt("Radial mount bolt", (where[0] + side * .022, where[1] + shift, where[2] + .008),
             LATERAL, .0058, mats["steel"], hardware)
    return Vector(where)


def fork_and_controls(model_id, spec, axis, hub, steering, hardware, body, mats):
    trail = model_id == "honda_crf1100l"
    sport = model_id == "bmw_s1000rr"
    for side in (-1, 1):
        leg = Vector(hub) + Vector((side * spec.fork_half, 0, 0))
        lower_seal = hub[2] + (.265 if trail else .241)
        at = lambda height: point_on_line(leg, axis, height)
        beam("Lower fork lug", at(hub[2] - .016), at(hub[2] + .100),
             .033 if trail else .030, mats["case"], hardware, 20)
        beam("Chromed telescoping stanchion", at(hub[2] + .061), at(lower_seal + .160),
             .019 if trail else .018, mats["steel"], hardware, 24)
        beam("Outer fork tube", at(lower_seal), at(spec.fork_top + .017),
             .026 if trail else .024, mats["fork"], steering, 28)
        beam("Fork dust seal", at(lower_seal - .009), at(lower_seal + .016),
             .028 if trail else .025, mats["groove"], steering, 20)
        bolt("Preload adjuster", at(spec.fork_top + .020), axis, .016, mats["steel"], steering)
        center = caliper(hub, side, spec.front_disc, spec.front[0] + .016, mats, hardware)
        beam("Caliper fork bracket", at(hub[2] + .092), center, .013, mats["case"], hardware)
        bolt("Recessed front axle nut", (leg.x + side * .031, leg.y, leg.z), LATERAL,
             .017, mats["steel"], hardware, .009)
        for height in (.112, .168):
            angle = .02
            crown = spec.front[1] + (.023 if trail else .018)
            tube("Fender stay", [at(hub[2] + height), (side * spec.fork_half, hub[1] - .008, hub[2] + height + .060),
                                around_axle(hub, side * (spec.front[0] + .004), crown, angle)],
                 .0042, mats["dark"], hardware)
    for height in (spec.fork_top - .176, spec.fork_top - .013):
        middle = point_on_line(hub, axis, height)
        box("Upper triple clamp" if height > spec.fork_top - .10 else "Lower triple clamp",
            (0, middle.y + .018, height), (spec.fork_half * 2.48, .080, .030),
            mats["frame"], steering, .012)
    pivot = steering.matrix_world.translation
    beam("Steering head bearing sleeve", pivot - axis * .161, pivot + axis * .010,
         .039, mats["frame"], body, 24)
    if not sport:
        mount = point_on_line(hub, axis, spec.fork_top)
        box("Bar riser saddle", (0, mount.y + .017, mount.z + .033), (.120, .067, .061),
            mats["frame"], steering, .009)
    for side in (-1, 1):
        clamp = point_on_line(hub, axis, spec.fork_top - (.035 if sport else -.051))
        x, y, z = spec.grip
        start = (side * (spec.fork_half if sport else .037), clamp.y, clamp.z)
        middle = (side * (x - .101), y - .033, z + .012)
        inner = (side * (x - .056), y - .008, z + .002)
        outer = (side * (x + .061), y + .010, z - .003)
        tube("Clip-on handlebar" if sport else "Tapered handlebar", [start, middle, inner, outer],
             .012, mats["steel" if sport else "frame"], steering, True)
        beam("Molded grip", inner, outer, .017, mats["seat"], steering, 24)
        for step in range(5):
            anchor = Vector(inner).lerp(Vector(outer), (step + 1) / 6)
            tangent = (Vector(outer) - Vector(inner)).normalized()
            beam("Grip rib", anchor - tangent * .001, anchor + tangent * .001, .0178,
                 mats["groove"], steering, 16)
        bolt("Bar-end weight", outer, LATERAL, .016, mats["case"], steering, .014)
        empty_at("GripLeft" if side > 0 else "GripRight", steering, (side * x, y, z))
        box("Switch cluster", (side * (x - .073), y - .017, z + .003),
            (.039, .043, .047), mats["dark"], steering, .009)
        box("Starter or high-beam switch", (side * (x - .073), y + .006, z + .014),
            (.021, .007, .013), mats["accent"], steering, .002)
        tube("Hand lever", [middle, (side * (x - .023), y - .061, z - .017),
                            (side * (x + .044), y - .051, z - .020)], .005, mats["steel"], steering, True)
        if trail:
            tube("Handguard frame", [middle, (side * (x - .035), y - .085, z - .024),
                                     (side * (x + .061), y - .070, z - .026), outer],
                 .009, mats["frame"], steering, True)
            solid("Molded handguard", reflected([(x - .062, y - .078, z - .033),
                  (x + .063, y - .067, z - .036), (x + .048, y - .075, z + .023),
                  (x - .041, y - .080, z + .030)], side), (0, .013, 0), mats["dark"], steering, .005)


def chain_drive(hub, pivot, side, radius, mats, swingarm, wheel):
    countershaft = Vector((side, pivot[1], pivot[2]))
    sprocket = Vector((side, hub[1], hub[2]))
    counter_radius = .038
    forward = (sprocket - countershaft).normalized()
    above = Vector((0, -forward.z, forward.y))
    slope = (counter_radius - radius) / (sprocket - countershaft).length
    normal_upper = forward * slope + above * math.sqrt(1 - slope * slope)
    normal_lower = forward * slope - above * math.sqrt(1 - slope * slope)
    upper_angle = math.atan2(normal_upper.z, normal_upper.y)
    lower_angle = math.atan2(normal_lower.z, normal_lower.y)

    def arc(center, rim, start, end, samples):
        return [center + Vector((0, rim * math.cos(angle), rim * math.sin(angle)))
                for angle in (start + index * (end - start) / samples for index in range(samples + 1))]

    run = (arc(sprocket, radius, upper_angle, lower_angle, 28) +
           arc(countershaft, counter_radius, lower_angle, upper_angle - math.tau, 18))
    chain = tube("Continuous roller chain plates", run, .0045, mats["frame"], swingarm)
    chain.data.splines[0].use_cyclic_u = True
    next_pin = 0
    for start, end in zip(run, run[1:] + run[:1]):
        length = (end - start).length
        while next_pin < length:
            center = start.lerp(end, next_pin / length)
            bolt("Chain roller pin", center, LATERAL, .0035, mats["case"], swingarm, .013)
            next_pin += .016
        next_pin -= length
    for center, rim, parent in ((countershaft, counter_radius, swingarm), (sprocket, radius, wheel)):
        cylinder("Hardened chain sprocket", center, rim - .0025, .008, mats["case"], parent, LATERAL, 48, .001)
        for index in range(6):
            angle = math.tau * index / 6
            bolt("Sprocket carrier nut", around_axle(center, .007, rim * .60, angle),
                 LATERAL, .0045, mats["steel"], parent)


def rear_running_gear(model_id, spec, pivot, hub, body, swingarm, hardware, wheel, mats):
    trail = model_id == "honda_crf1100l"
    for side in (-1, 1):
        outer = spec.rear[0] + .050
        start = (side * .134, pivot[1], pivot[2])
        center = (side * (outer + .011), hub[1] - .308, hub[2] + .048)
        end = (side * outer, hub[1], hub[2])
        tube("Box-section swingarm centerline", [start, center, end], .027 if trail else .035,
             mats["case" if trail else "frame"], swingarm, True)
        outline = [(start[0], start[1] - .050, start[2] + .039),
                   (center[0], center[1], center[2] + (.033 if trail else .055)),
                   (end[0], end[1] + .027, end[2] + .026), (end[0], end[1] + .019, end[2] - .024),
                   (center[0], center[1] + .05, center[2] - .023), (start[0], start[1] - .033, start[2] - .036)]
        solid("Pressed swingarm blade", outline, (-side * .022, 0, 0),
              mats["case" if trail else "frame"], swingarm, .007)
        bolt("Swingarm pivot cap", start, LATERAL, .024, mats["steel"], swingarm, .016)
        bolt("Rear axle adjuster nut", end, LATERAL, .020, mats["steel"], hardware, .019)
    caliper(hub, -1, spec.rear_disc, spec.rear[0] - .020, mats, hardware)
    side = spec.rear[0] + .019
    chain_drive(hub, pivot, side, .086 if trail else .081, mats, swingarm, wheel)
    box("Upper chain guide", (side, hub[1] - .186, hub[2] + .109), (.034, .255, .023),
        mats["dark"], swingarm, .006)
    box("Swingarm bridge", (0, pivot[1] + .163, pivot[2] - .024), (.261, .089, .047),
        mats["case" if trail else "frame"], swingarm, .008)
    lower_anchor = Vector((0, pivot[1] + .157, pivot[2] + .019))
    upper_anchor = Vector((0, .244 if trail else .211, spec.seat - .045))
    direction = (upper_anchor - lower_anchor).normalized()
    transverse = Vector((1, 0, 0))
    cross = direction.cross(transverse)
    shock = empty_at("RearShock", body, upper_anchor)
    shock.rotation_euler = (-direction).to_track_quat("Z", "Y").to_euler()
    empty_at("RearShockTarget", swingarm, lower_anchor)
    bpy.context.view_layer.update()
    beam("Rear shock damper body", lower_anchor.lerp(upper_anchor, .29), upper_anchor,
         .020, mats["case"], shock, 24)
    beam("Rear shock sliding rod", lower_anchor, lower_anchor.lerp(upper_anchor, .57),
         .011, mats["steel"], shock, 20)
    beam("Lower shock mounting sleeve", lower_anchor - transverse * .042, lower_anchor + transverse * .042,
         .017, mats["frame"], shock)
    beam("Upper shock mounting sleeve", upper_anchor - transverse * .096, upper_anchor + transverse * .096,
         .018, mats["frame"], shock)
    coil = []
    for step in range(127):
        amount = step / 126
        angle = amount * math.tau * 7
        coil.append(lower_anchor.lerp(upper_anchor, .27 + .65 * amount) +
                    .039 * (math.cos(angle) * transverse + math.sin(angle) * cross))
    tube("Exposed progressive rear spring", coil, .0049, mats["accent"] if trail else mats["rim"], shock)


def make_running_gear(model_id, spec, mats):
    root = bpy.data.objects.new(model_id, None)
    bpy.context.collection.objects.link(root)
    wheel_front = Vector((0, -spec.wheelbase / 2, spec.front[1]))
    wheel_rear = Vector((0, spec.wheelbase / 2, spec.rear[1]))
    rake = math.radians(spec.rake)
    axis = Vector((0, math.sin(rake), math.cos(rake)))
    head = point_on_line(wheel_front, axis, spec.fork_top - .033) + Vector((0, .029, 0))
    body = empty_at("Body", root, (0, 0, 0))
    steering = empty_at("Steering", root, head)
    bpy.context.view_layer.update()
    marker = empty_at("SteeringAxis", steering, head + axis)
    marker.location = axis
    front = empty_at("FrontWheel", steering, wheel_front)
    rear = empty_at("RearWheel", body, wheel_rear)
    front_hardware = empty_at("FrontHardware", steering, wheel_front)
    rear_hardware = empty_at("RearHardware", body, wheel_rear)
    arm_pivot = Vector((0, .156, .477 if model_id == "honda_crf1100l" else .428))
    swingarm = empty_at("RearSwingarm", body, arm_pivot)
    bpy.context.view_layer.update()
    for front_axle, wheel, hardware, hub, dims in (
        (True, front, front_hardware, wheel_front, spec.front),
        (False, rear, rear_hardware, wheel_rear, spec.rear),
    ):
        wheel_mesh(model_id, dims, hub, wheel, mats, front_axle)
        trail = model_id == "honda_crf1100l"
        gap = .024 if trail else ROAD_FENDER_GAP
        guard_shell("Front fender" if front_axle else "Rear hugger", hardware, hub, dims[0], dims[1],
                    (-67, 71) if front_axle else (-58, 17), gap, mats["paint" if front_axle else "seat"])
    fork_and_controls(model_id, spec, axis, wheel_front, steering, front_hardware, body, mats)
    rear_running_gear(model_id, spec, arm_pivot, wheel_rear, body, swingarm, rear_hardware, rear, mats)
    return body, steering, front, rear, front_hardware, rear_hardware, swingarm


def plate(name, points, side, mat, parent, thickness=.012, bevel=.004):
    return solid(name, reflected(points, side), (-side * thickness, 0, 0), mat, parent, bevel)


def chassis(model_id, spec, body, mats):
    sport = model_id == "bmw_s1000rr"
    trail = model_id == "honda_crf1100l"
    pump_x = .183 if sport else (.159 if trail else .152)
    bottom = .306 if trail else .215
    engine_top = .702 if trail else .663
    loft("Sculpted crankcase", [(-.308, .080, bottom + .052, engine_top - .049),
                                (-.255, pump_x * .93, bottom, engine_top),
                                (-.090, pump_x, bottom - .009, engine_top - .014),
                                (.112, pump_x * .91, bottom + .066, .569),
                                (.245, .072, bottom + .105, .485)], mats["case"], body)
    loft("Cylinder bank", [(-.307, .108, .443, engine_top - .012), (-.244, pump_x - .011, .428, engine_top + .039),
                           (-.109, pump_x - .019, .444, engine_top + .041),
                           (-.055, .068, .473, engine_top + .011)], mats["dark"], body)
    if not sport:
        loft("Cast twin cylinder head", [(-.261, .117, engine_top - .034, engine_top + .050),
             (-.205, .144, engine_top - .040, engine_top + .062),
             (-.118, .138, engine_top - .052, engine_top + .060),
             (-.063, .098, engine_top - .044, engine_top + .025)], mats["frame"], body)
    radiator = .366 if sport else (.323 if trail else .342)
    radiator_y = -.312 if trail else -.335
    radiator_z = .633 if trail else .611
    radiator_h = .155 if trail else .133
    box("Radiator plenum", (0, radiator_y, radiator_z), (radiator, .042, radiator_h),
        mats["frame"], body, .012)
    for index in range(11):
        box("Radiator louver", (0, radiator_y - .024, radiator_z + (index - 5) * .010),
            (radiator * .83, .012, .003), mats["case"], body, .0008)
    for side in (-1, 1):
        crank = (side * (pump_x - .014), -.067, .459 if trail else .419)
        cover_radius = .101 if trail else (.097 if sport else .093)
        cylinder("Clutch or alternator cover", crank, cover_radius, .055,
                 mats["dark"], body, LATERAL, 40, .006)
        cap = (crank[0] + side * .031, crank[1] - .006, crank[2])
        cylinder("Cut alloy outer case ring", cap, cover_radius * .78, .011,
                 mats["case"], body, LATERAL, 36, .002)
        cylinder("Recessed engine inspection cap", (cap[0] + side * .006, cap[1], cap[2]),
                 cover_radius * .41, .012, mats["frame"], body, LATERAL, 32, .002)
        if not sport:
            for index in range(4):
                z = engine_top + index * .012 - .062
                tube("Cylinder casting rib", reflected([(pump_x - .027, -.258, z),
                     (pump_x + .008, -.218, z), (pump_x + .008, -.152, z + .008)], side),
                     .0035, mats["case"], body)
            tube("Coolant hose", reflected([(.158, radiator_y + .013, radiator_z - .021),
                 (.176, radiator_y + .077, radiator_z - .057),
                 (.157, -.174, radiator_z - .097)], side),
                 .0105, mats["groove"], body, True)
        for index in range(8):
            angle = index * math.tau / 8 + .18
            bolt("Case flange fastener", around_axle(crank, side * .027, cover_radius * .88, angle),
                 LATERAL, .0047, mats["steel"], body)
        stem_y = -.383 if trail else -.362
        beam("Chassis spar", (side * .067, stem_y, .826 if not trail else .895),
             (side * .137, .153, .440 if not trail else .482), .032 if sport else .021,
             mats["frame"], body, 16)
        beam("Rear subframe", (side * .133, .143, .482), (side * .102, .614, spec.seat + .014),
             .017 if trail else .014, mats["frame"], body)
        peg_x, peg_y, peg_z = spec.peg
        plate("Forged footrest hanger", [(peg_x - .018, peg_y, peg_z + .023),
              (peg_x - .068, peg_y - .139, peg_z + .105), (peg_x - .076, peg_y + .015, peg_z + .164),
              (peg_x - .038, peg_y + .065, peg_z + .056)], side, mats["case"], body, .018, .009)
        beam("Serrated rider footrest", (side * (peg_x - .035), peg_y, peg_z),
             (side * (peg_x + .039), peg_y, peg_z), .014, mats["frame"], body)
        for index in range(6):
            bolt("Footrest grip tooth", (side * (peg_x + .005 * index), peg_y, peg_z + .014),
                 (0, 0, 1), .0047, mats["steel"], body, .005)
        peg_end = (side * (peg_x - .019), peg_y - .146, peg_z - .013)
        tube("Manual shifter" if side == 1 else "Rear brake pedal",
             [(side * (peg_x - .070), peg_y + .024, peg_z - .010),
              (side * (peg_x - .067), peg_y - .083, peg_z - .031), peg_end], .008,
             mats["steel"], body, True)
        beam("Pedal pad", peg_end, (side * (peg_x + .007), peg_end[1], peg_end[2]),
             .010, mats["dark"], body)
    is_naked = model_id == "yamaha_mt07"
    for port_x in ((-.118, -.042, .042, .118) if sport else (-.068, .068)):
        header = [(port_x, -.284, engine_top - .079),
                  (port_x, -.282 if is_naked else -.340, .504),
                  (port_x * .93, -.252 if is_naked else -.296, bottom + .015),
                  (port_x * .72 - .019, -.174, bottom - .035),
                  (-.057, .108, bottom - .039)]
        tube("Mandrel bent header", header, .016 if sport else .021, mats["titanium"], body, True)
        beam("Heat-stained exhaust port collar", (port_x, -.292, engine_top - .083),
             (port_x, -.290 if is_naked else -.315, engine_top - .105),
             .019 if sport else .024, mats["heat"], body, 16)


def saddle(spec, is_trail, body, mats):
    z = spec.seat
    shape = [(.008 if is_trail else .079, .057, z - .093, z + .041),
             (.141, .106, z - .065, z + .011), (.247, .129, z - .054, z - .001),
             (.368, .139, z - .044, z), (.470, .123, z - .020, z + .033)]
    if is_trail:
        shape += [(.522, .129, z + .020, z + .076), (.689, .120, z + .026, z + .086),
                  (.754, .083, z + .034, z + .074)]
    else:
        shape += [(.494, .089, z - .011, z + .039)]
    loft("Contoured rider saddle", shape, mats["seat"], body)
    for side in (-1, 1):
        tube("Sewn saddle welt", [(side * half * .96, y, bottom + (top - bottom) * .55)
                                  for y, half, bottom, top in shape], .0019,
             mats["seam"], body, True)


def dash(parent, y, z, half, mats):
    def panel(scale, lift):
        return [(-half * scale, y - .042 * scale, z + lift + .01047 * scale),
                (half * scale, y - .042 * scale, z + lift + .01047 * scale),
                (half * .90 * scale, y + .042 * scale, z + lift - .01047 * scale),
                (-half * .90 * scale, y + .042 * scale, z + lift - .01047 * scale)]
    solid("TFT display shell", panel(1, 0), (0, 0, -.023), mats["dark"], parent, .005)
    solid("TFT anti-glare bezel", panel(.89, .001), (0, 0, -.008), mats["frame"], parent, .003)
    solid("TFT instrument glass", panel(.82, .002), (0, 0, -.003), mats["lcd"], parent, .002)
    empty_at("RideDial", parent, (0, y + .003, z + .006))
    for index in range(7):
        bolt("TFT shift light segment", ((index - 3) * .011, y - .033, z + .012),
             (0, .24, .97), .0022, mats["optic"], parent, .002)


def windscreen(name, sections, parent, mats):
    glass = mats["screen"]
    glass.diffuse_color = (*glass.diffuse_color[:3], .34)
    shader = glass.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Alpha"].default_value = .34
    glass.surface_render_method = "BLENDED"
    glass.use_backface_culling = False
    columns = 20
    vertices, faces = [], []
    for y, z, half, lip in sections:
        for index in range(columns + 1):
            across = 2 * index / columns - 1
            vertices.append((half * across, y + lip * across ** 2, z - .018 * across ** 4))
    for row in range(len(sections) - 1):
        for column in range(columns):
            base = row * (columns + 1) + column
            faces.append((base, base + 1, base + columns + 2, base + columns + 1))
    mesh_part(name, vertices, faces, glass, parent)
    for side in (-1, 1):
        tube("Polycarbonate edge bead", [(half * side, y + lip, z - .018) for y, z, half, lip in sections],
             .0033, mats["dark"], parent, True)


def projector(name, center, side, radius, parent, mats):
    axis = Vector((side * .12, -1, .035)).normalized()
    center = Vector(center)
    cylinder(name + " bezel", center, radius * 1.27, .022, mats["dark"], parent, axis, 36, .003)
    cylinder(name + " machined aperture", center + axis * .013, radius * 1.10, .004, mats["steel"],
             parent, axis, 32, .001)
    cylinder(name + " convex optic", center + axis * .016, radius, .007, mats["optic"],
             parent, axis, 36, .003)
    cylinder(name + " inner emitter", center + axis * .020, radius * .40, .003, mats["white_led"],
             parent, axis, 24, .001)


def mirrors(parent, y, z, reach, mount, mats):
    glasses = []
    for side in (-1, 1):
        root = Vector((side * mount[0], mount[1], mount[2]))
        beam("Threaded mirror boss", root - Vector((0, 0, .010)), root + Vector((0, 0, .022)),
             .013, mats["case"], parent)
        tube("Mirror stalk", [root, (side * (reach - .104), y + .007, z - .031),
                              (side * (reach - .050), y, z)], .009,
             mats["frame"], parent, True)
        outline = [(reach - .073, y + .004, z + .027), (reach + .039, y + .009, z + .043),
                   (reach + .066, y + .006, z + .018), (reach + .045, y, z - .029),
                   (reach - .060, y - .001, z - .019)]
        solid("Aero mirror housing", reflected(outline, side), (0, -.032, 0), mats["dark"], parent, .008)
        center = sum((Vector(point) for point in outline), Vector()) / len(outline)
        points = [tuple(center.lerp(Vector(point), .85) + Vector((0, .002, 0))) for point in outline]
        glasses.extend(reflected(points, side))
    face_size = len(glasses) // 2
    optic = mesh_part("StreetMirrorGlass", glasses,
                      [tuple(reversed(range(face_size))), tuple(range(face_size, len(glasses)))],
                      mats["mirror"], parent)
    uv = optic.data.uv_layers.new(name="MirrorUV")
    channel = optic.data.uv_layers.new(name="MirrorSide")
    for face in optic.data.polygons:
        for index in face.loop_indices:
            point = glasses[optic.data.loops[index].vertex_index]
            uv.data[index].uv = ((abs(point[0]) - reach) / .15 + .5, (point[2] - z) / .078 + .44)
            channel.data[index].uv = (float(face.index), 0.0)


def tail_light(y, z, half, body, mats):
    housing = [(-half, y, z + .015), (half, y, z + .015),
               (half * .78, y + .011, z - .023), (-half * .78, y + .011, z - .023)]
    solid("Tail lamp bezel", housing, (0, -.030, 0), mats["dark"], body, .005)
    for side in (-1, 1):
        tube("Rear LED light guide", reflected([(.009, y + .006, z - .007),
             (half * .55, y + .004, z - .001), (half * .90, y + .002, z + .007)], side),
             .004, mats["red_led"], body)
        tube("Turn signal stalk", reflected([(half * .55, y - .061, z - .065),
             (half + .056, y - .071, z - .061)], side), .008, mats["dark"], body)
        solid("Rear turn signal optic", reflected([(half + .044, y - .061, z - .055),
              (half + .082, y - .068, z - .048), (half + .079, y - .067, z - .062),
              (half + .048, y - .060, z - .066)], side), (0, -.015, 0), mats["amber"], body, .002)


def bmw_body(spec, body, steering, mats):
    loft("Sculpted superbike tank", [(-.385, .056, .781, .916), (-.301, .126, .750, .990),
         (-.190, .177, .740, 1.020), (-.079, .167, .766, 1.006), (.036, .124, .785, .939),
         (.130, .071, .790, .857)], mats["paint"], body)
    cylinder("Flush fuel cap", (0, -.185, 1.020), .042, .008, mats["case"], body)
    loft("Pointed upper front fairing", [(-.914, .067, .895, .945), (-.861, .119, .866, .973),
         (-.768, .186, .823, 1.007), (-.672, .163, .834, .995), (-.558, .114, .881, .960)],
         mats["paint"], body)
    loft("Tapered belly pan", [(-.360, .100, .271, .376), (-.293, .152, .174, .446),
         (-.091, .174, .158, .453), (.125, .141, .185, .434), (.277, .077, .247, .377)],
         mats["frame"], body)
    for side in (-1, 1):
        plate("Full superbike side fairing", [
            (.145, -.751, .894), (.180, -.684, .973), (.205, -.565, .947), (.211, -.496, .916),
            (.215, -.340, .859), (.196, -.185, .805), (.183, .047, .677),
            (.215, .050, .532), (.195, -.045, .413), (.173, -.238, .356),
            (.150, -.351, .388), (.185, -.423, .616), (.179, -.526, .746),
        ], side, mats["paint"], body, .027, .012)
        plate("Tapered inner belly fairing", [
            (.169, -.316, .383), (.199, -.172, .436), (.204, .025, .456),
            (.181, .241, .466), (.159, .270, .338), (.155, .027, .215), (.151, -.241, .229),
        ], side, mats["blue"], body, .017, .011)
        plate("Deep fairing outlet", [(.221, -.319, .782), (.223, -.141, .749),
              (.207, -.078, .674), (.205, -.125, .632), (.213, -.289, .642)],
              side, mats["dark"], body, .008, .004)
        for slit in range(3):
            shift = slit * .035
            tube("Extracting fairing gill", reflected([(.226, -.267 + shift, .748 - shift * .35),
                 (.219, -.292 + shift, .666 - shift * .15)], side), .0036, mats["steel"], body)
        plate("Angular red fairing inlay", [(.220, -.348, .825), (.207, -.164, .788),
              (.196, -.006, .700), (.197, -.010, .663), (.225, -.289, .779)],
              side, mats["accent"], body, .006, .002)
        plate("Lower blue fairing inlay", [(.217, -.276, .619), (.207, -.067, .618),
              (.202, -.068, .581), (.184, -.235, .419), (.182, -.287, .437)],
              side, mats["blue"], body, .008, .004)
        wing = [(.171, -.700, .853), (.295, -.755, .812), (.334, -.668, .773),
                (.308, -.593, .791), (.193, -.584, .844)]
        solid("Two-plane race winglet", reflected(wing, side), (0, 0, -.016), mats["frame"], body, .005)
        solid("Winglet end fence", reflected([(.312, -.719, .805), (.334, -.668, .801),
              (.309, -.596, .814), (.314, -.610, .775)], side), (-side * .010, 0, 0),
              mats["dark"], body, .003)
        eye = [(.026, -.918, .925), (.096, -.906, .961), (.162, -.849, .942),
               (.147, -.861, .909), (.043, -.917, .894)]
        solid("Twin headlamp blackout bezel", reflected(eye, side), (0, .038, 0), mats["dark"], body, .007)
        tube("Hooked white running light", reflected([(.036, -.922, .925), (.094, -.914, .946),
             (.148, -.863, .934), (.140, -.871, .916)], side), .0041, mats["white_led"], body, True)
        projector("Compact RR projector", (side * .087, -.913, .921), side, .0125, body, mats)
        bolt("Fairing quarter turn fastener", (side * .216, -.357, .824), LATERAL, .0055, mats["steel"], body)
    windscreen("Swept double-bubble screen", [(-.793, .991, .147, .021), (-.737, 1.044, .137, .025),
               (-.673, 1.104, .111, .030), (-.607, 1.146, .078, .028)], body, mats)
    dash(body, -.607, 1.010, .089, mats)
    mirrors(body, -.682, 1.066, .300, (.160, -.714, .957), mats)
    saddle(spec, False, body, mats)
    loft("Knee pocket and upper subframe cover", [(.028, .102, .641, .902), (.156, .133, .638, .860),
         (.329, .110, .699, .813), (.490, .116, .773, .873)], mats["frame"], body)
    loft("Raised narrow race tail", [(.336, .105, .741, .813), (.498, .149, .782, .918),
         (.665, .119, .824, .971), (.809, .081, .852, .964), (.887, .034, .884, .928)],
         mats["paint"], body)
    loft("Pillion insert", [(.508, .073, .885, .923), (.628, .104, .909, .960),
                            (.760, .075, .929, .965), (.800, .045, .931, .951)], mats["seat"], body)
    tail_light(.890, .900, .055, body, mats)
    tube("Titanium midpipe", [(-.057, .103, .178), (-.153, .261, .237),
         (-.239, .393, .302)], .026, mats["titanium"], body, True)
    can = loft("Brushed titanium exhaust silencer", [(.343, .033, .255, .343), (.409, .052, .247, .381),
         (.629, .060, .299, .434), (.760, .044, .329, .443)], mats["titanium"], body)
    can.location.x -= .231
    cylinder("Carbon exhaust outlet", (-.231, .769, .387), .035, .023, mats["dark"], body,
             (0, 1, .22), 32, .003)


def yamaha_body(spec, body, steering, mats):
    loft("Faceted Hyper Naked tank", [(-.371, .091, .713, .869), (-.259, .168, .720, .945),
         (-.149, .186, .716, .968), (-.051, .153, .723, .946), (.110, .096, .749, .840),
         (.184, .060, .743, .804)], mats["paint"], body)
    cylinder("Tank filler assembly", (0, -.149, .968), .037, .008, mats["case"], body)
    for side in (-1, 1):
        plate("Forward air-scoop cheek", [(.154, -.388, .813), (.191, -.270, .891), (.205, -.157, .866),
              (.211, -.116, .794), (.192, -.232, .721), (.179, -.382, .730)], side, mats["dark"], body, .021, .009)
        plate("Recessed intake mouth", [(.192, -.359, .805), (.208, -.272, .841), (.218, -.215, .819),
              (.212, -.229, .785), (.199, -.354, .760)], side, mats["groove"], body, .008, .007)
        tube("Cyan air-scoop edge", reflected([(.196, -.357, .809), (.213, -.270, .856),
             (.222, -.237, .839), (.225, -.193, .826)], side), .004, mats["accent"], body, True)
        plate("Tapered rear side trim", [(.127, .241, .795), (.152, .484, .828),
              (.122, .676, .885), (.094, .716, .856), (.127, .519, .734),
              (.144, .368, .712)], side, mats["paint"], body, .022, .010)
        plate("Compact bi-LED mask half", [(.032, -.721, .914), (.117, -.686, .925),
              (.134, -.670, .878), (.098, -.695, .793), (.043, -.729, .786)],
              side, mats["frame"], steering, .033, .009)
        tube("Split LED position strip", reflected([(.045, -.730, .898), (.093, -.707, .906),
             (.119, -.689, .898), (.112, -.694, .880)], side), .0043, mats["white_led"], steering, True)
        tube("Compact front signal mount", reflected([(.089, -.630, .858), (.179, -.622, .865)], side),
             .009, mats["dark"], steering)
        solid("Front signal lens", reflected([(.156, -.644, .873), (.184, -.644, .878),
              (.203, -.636, .867), (.175, -.639, .858)], side), (0, .012, 0), mats["amber"], steering, .003)
    loft("Steering-mounted central projector nacelle", [(-.744, .036, .803, .884),
         (-.686, .082, .787, .920), (-.595, .075, .807, .918), (-.549, .034, .840, .882)], mats["dark"], steering)
    projector("Central mono projector", (0, -.744, .846), 0, .028, steering, mats)
    dash(steering, -.527, 1.021, .078, mats)
    mirrors(steering, -.374, 1.219, .308, (.270, -.399, 1.045), mats)
    saddle(spec, False, body, mats)
    loft("Compact battery and intake side cover", [(.012, .121, .486, .801), (.123, .122, .482, .809),
         (.263, .120, .557, .788), (.414, .102, .682, .813), (.467, .064, .740, .838)],
         mats["dark"], body)
    loft("Short naked bike tail", [(.331, .098, .726, .790), (.464, .131, .738, .845),
         (.620, .129, .778, .900), (.751, .083, .834, .888), (.799, .047, .843, .874)], mats["frame"], body)
    loft("Raised pillion saddle", [(.455, .067, .827, .847), (.566, .114, .835, .893),
         (.683, .104, .856, .894), (.747, .067, .868, .899)], mats["seat"], body)
    tail_light(.797, .859, .057, body, mats)
    can = loft("Underfloor compact exhaust collector", [(-.113, .064, .175, .245), (.005, .108, .149, .274),
         (.187, .128, .155, .293), (.311, .057, .167, .279)], mats["titanium"], body)
    can.location.x -= .071
    cylinder("Underbelly exhaust exit", (-.134, .302, .223), .035, .053, mats["dark"], body,
             (-.45, .87, 0), 28, .003)


def honda_body(spec, body, steering, mats):
    loft("Narrow-waisted rally tank", [(-.346, .049, .832, 1.031), (-.292, .132, .819, 1.078),
         (-.190, .175, .784, 1.084), (-.055, .149, .769, 1.019), (.071, .092, .777, .918),
         (.174, .056, .787, .843)], mats["paint"], body)
    cylinder("Rally fuel cap", (0, -.209, 1.084), .039, .008, mats["case"], body)
    loft("Rally headlight tower", [(-.969, .075, .923, 1.039), (-.914, .140, .901, 1.100),
         (-.819, .151, .893, 1.137), (-.711, .149, .897, 1.137), (-.623, .100, .952, 1.120)],
         mats["paint"], body)
    loft("High rally beak", [(-.976, .034, .889, .936), (-.880, .104, .878, .936),
         (-.749, .122, .857, .926), (-.659, .103, .855, .910)], mats["dark"], body)
    for side in (-1, 1):
        plate("Long radiator shroud", [(.146, -.757, 1.050), (.172, -.595, 1.085), (.184, -.432, 1.048),
              (.207, -.261, 1.025), (.207, -.145, .930), (.193, -.201, .780),
              (.178, -.332, .701), (.186, -.458, .813), (.173, -.585, .871), (.148, -.713, .927)],
              side, mats["paint"], body, .021, .008)
        plate("White rally shoulder graphic", [(.157, -.717, 1.009), (.186, -.549, 1.053),
              (.210, -.277, 1.015), (.217, -.195, .961), (.210, -.212, .928),
              (.190, -.526, .985), (.169, -.693, .966)], side, mats["accent"], body, .009, .004)
        plate("Blue lower shroud insert", [(.210, -.339, .932), (.216, -.185, .913), (.202, -.202, .847),
              (.190, -.297, .770), (.189, -.398, .825)], side, mats["blue"], body, .009, .005)
        plate("Radiator exhaust grille", [(.198, -.432, .933), (.204, -.291, .922), (.207, -.252, .889),
              (.192, -.356, .830), (.187, -.428, .851)], side, mats["dark"], body, .009, .004)
        for index in range(3):
            tube("Rally outlet rib", reflected([(.205, -.403 + index * .032, .912),
                 (.199, -.412 + index * .032, .857)], side), .003, mats["case"], body)
        eye = [(.019, -.976, 1.027), (.122, -.939, 1.065), (.149, -.904, 1.059),
               (.128, -.913, 1.002), (.033, -.974, .987)]
        solid("Twin rally LED shroud", reflected(eye, side), (0, .028, 0), mats["dark"], body, .007)
        tube("Angled white LED eyebrow", reflected([(.026, -.983, 1.024), (.102, -.956, 1.051),
             (.135, -.921, 1.048)], side), .0045, mats["white_led"], body, True)
        projector("Rally projector", (side * .076, -.967, 1.016), side, .019, body, mats)
        tube("Front signal stalk", reflected([(.139, -.841, 1.017), (.208, -.830, 1.024)], side),
             .009, mats["dark"], body)
        solid("Rally front turn signal", reflected([(.191, -.846, 1.034), (.237, -.844, 1.038),
              (.246, -.835, 1.024), (.192, -.838, 1.018)], side), (0, .012, 0), mats["amber"], body, .003)
        plate("Raised alloy bash plate cheek", [(.143, -.316, .350), (.181, -.218, .317),
              (.177, .154, .308), (.141, .210, .257), (.137, -.240, .250)],
              side, mats["case"], body, .026, .006)
        for y in (-.171, -.097, -.023):
            tube("Stamped skid plate flute", reflected([(.184, y, .300), (.167, y + .017, .265)],
                 side), .0046, mats["steel"], body)
        tube("Pillion grab loop", reflected([(.092, .565, .889), (.159, .661, .937),
             (.147, .792, .964), (.079, .845, .938)], side), .013, mats["case"], body, True)
        plate("Red rally subframe cover", [(.150, .102, .816), (.145, .301, .807),
              (.135, .561, .869), (.129, .578, .814), (.144, .405, .695),
              (.154, .188, .624)], side, mats["paint"], body, .020, .008)
        tube("Rally side cover infill", reflected([(.153, .176, .780), (.147, .330, .779),
             (.140, .493, .817)], side), .004, mats["accent"], body)
    loft("Stacked rally tail", [(.376, .088, .754, .862), (.519, .134, .816, .895),
         (.686, .126, .856, .930), (.813, .108, .876, .948), (.923, .069, .894, .932)],
         mats["accent"], body)
    tail_light(.925, .925, .066, body, mats)
    box("Rear luggage bridge", (0, .822, .950), (.208, .143, .025), mats["frame"], body, .008)
    saddle(spec, True, body, mats)
    windscreen("Upright rally windscreen", [(-.887, 1.094, .128, .035), (-.843, 1.170, .149, .038),
               (-.801, 1.250, .144, .037), (-.753, 1.329, .118, .033)], body, mats)
    dash(body, -.671, 1.121, .101, mats)
    mirrors(steering, -.349, 1.337, .355, (.306, -.382, 1.130), mats)
    tube("High swept exhaust link", [(-.058, .109, .269), (-.202, .232, .316), (-.227, .398, .503),
         (-.230, .542, .606)], .027, mats["titanium"], body, True)
    can = loft("High oval rally silencer", [(.405, .034, .505, .614), (.496, .069, .509, .668),
         (.727, .073, .604, .745), (.859, .052, .661, .770)], mats["titanium"], body)
    can.location.x -= .216
    cylinder("Rally silencer baffle", (-.216, .867, .717), .037, .032, mats["dark"], body, (0, 1, .35),
             36, .003)


DESIGNS = {"bmw_s1000rr": bmw_body, "yamaha_mt07": yamaha_body, "honda_crf1100l": honda_body}


def build(model_id):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    spec = SPECS[model_id]
    mats = finishes(spec)
    body, steering, front, rear, front_hardware, rear_hardware, swingarm = make_running_gear(model_id, spec, mats)
    chassis(model_id, spec, body, mats)
    DESIGNS[model_id](spec, body, steering, mats)
    bpy.context.view_layer.update()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(MODELS / "blender_source" / f"{model_id}.blend"), compress=True)
    join_small_parts([body, steering, front, rear, front_hardware, rear_hardware, swingarm])
    join_small_parts([bpy.data.objects["RearShock"]])
    staging = MODELS / f"{model_id}_contact.tmp.glb"
    bpy.ops.export_scene.gltf(filepath=str(staging), export_format="GLB", export_apply=True, export_yup=True)
    staging.replace(MODELS / f"{model_id}_contact.glb")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("model_ids", nargs="*", metavar="MODEL_ID")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    for model in args.model_ids or SPECS:
        if model not in SPECS:
            parser.error(f"unknown model ID: {model}")
        build(model)
