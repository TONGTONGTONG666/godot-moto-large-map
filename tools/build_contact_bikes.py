"""Finish the eight editable CC0-based bikes and export the axle rigs for Godot.

Run in Blender background mode: blender -b -t 6 -P tools/build_contact_bikes.py
An optional list of bike identifiers after -- limits the export.
"""

import math
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_east_bikes import box
from build_street_650 import MODELS, collision_sampler, color, cylinder, material, solid, tube, tyre_tread, use
from steering_clearance import make_clearance


# Paint and trim, front/rear arc limits, inside clearance front/rear (metres).
# The wide ADV and enduro clearances leave room for the lugs and loose dirt.
FINISH = {
    "street":  ("218D81", "B89157", (-74, 61), (-48, 14), .015, .022),
    "sport":   ("B9192E", "D3DEE8", (-79, 51), (-44, 6), .014, .018),
    "adv":     ("D9CA9C", "C8AF75", (-73, 63), (-50, 10), .030, .028),
    "dirt":    ("258D89", "E2DCAB", (-80, 72), (-44, 16), .082, .032),
    "city":    ("317E76", "DBCBA4", (-70, 59), (-54, 13), .018, .024),
    "touring": ("2E4B73", "C3D4DD", (-76, 66), (-45, 9), .022, .023),
    "motard":  ("74449D", "D0DF76", (-78, 58), (-48, 14), .027, .028),
    "cruiser": ("7D2939", "D7B789", (-75, 69), (-53, 71), .024, .027),
}
COCKPITS = {
    "sport": (-.460, 1.074, .081), "adv": (-.465, 1.145, .082),
    "dirt": (-.385, 1.115, .058), "city": (-.470, 1.053, .071),
    "touring": (-.462, 1.207, .091), "motard": (-.395, 1.080, .061),
    "cruiser": (-.495, .952, .068),
}


def empty_at(name, parent, point):
    node = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(node)
    node.parent = parent
    node.location = parent.matrix_world.inverted() @ Vector(point)
    return node


def mesh_part(name, vertices, faces, mat, parent):
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    editable = bmesh.new()
    editable.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(editable, faces=list(editable.faces))
    editable.to_mesh(mesh)
    editable.free()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for face in mesh.polygons:
        face.use_smooth = True
    return use(obj, mat, parent)


def tyre_size(wheel):
    tyre = next(obj for obj in wheel.children if obj.type == "MESH"
                and any("rubber" in mat.name.lower() for mat in obj.data.materials))
    inverse = wheel.matrix_world.inverted()
    points = [inverse @ tyre.matrix_world @ v.co for v in tyre.data.vertices]
    return tyre, max(abs(p.x) for p in points), max(math.hypot(p.y, p.z) for p in points)


def guard_shell(name, parent, hub, half_width, radius, arc, clearance, mat):
    """A double-sided shell outside the tire's swept envelope."""
    vertices, faces = [], []
    span, across = 34, 8
    stride = across + 1
    layer = (span + 1) * stride
    for thick in (0.0, .0045):
        for step in range(span + 1):
            t = step / span
            angle = math.radians(arc[0] + (arc[1] - arc[0]) * t)
            width = half_width + .012 - .024 * abs(2 * t - 1) ** 4
            for index in range(across + 1):
                side = 2 * index / across - 1
                offset = radius + clearance + thick + .008 * (1 - side * side)
                vertices.append((hub.x + side * width,
                                 hub.y + offset * math.sin(angle),
                                 hub.z + offset * math.cos(angle)))
    for i in range(span):
        for j in range(across):
            base = i * stride + j
            quad = (base, base + 1, base + stride + 1, base + stride)
            faces.extend((quad, tuple(layer + k for k in reversed(quad))))
    edge = list(range(stride))
    edge += [i * stride + across for i in range(1, span + 1)]
    edge += [span * stride + i for i in range(across - 1, -1, -1)]
    edge += [i * stride for i in range(span - 1, 0, -1)]
    faces.extend((a, b, b + layer, a + layer) for a, b in zip(edge, edge[1:] + edge[:1]))
    part = mesh_part(name, vertices, faces, mat, parent)
    # The inner wall is held outside the rotating wheel at every sampled angle.
    assert min(math.hypot(y - hub.y, z - hub.z) - radius for _, y, z in vertices) > clearance - .0001
    return part


def tread_blocks(wheel, hub, half_width, radius, rubber, kind):
    rows = (-.64, 0, .64)
    count = 29 if kind == "dirt" else 39
    relief = .0075 if kind == "dirt" else .0045
    verts, faces = [], []
    for row, factor in enumerate(rows):
        for index in range(count):
            theta = (index + row * .33) / count * math.tau
            center = radius - abs(factor) * .008
            start = len(verts)
            for radial in (center - .0095, center + relief):
                for angular, lateral in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                    angle = theta + angular * .024 + .007 * lateral * (-1) ** row
                    verts.append((hub.x + half_width * (factor + .22 * lateral),
                                  hub.y + radial * math.cos(angle), hub.z + radial * math.sin(angle)))
            for face in ((0, 3, 2, 1), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5),
                         (2, 3, 7, 6), (3, 0, 4, 7)):
                faces.append(tuple(start + i for i in face))
    blocks = mesh_part("Staggered tread blocks", verts, faces, rubber, wheel)
    for face in blocks.data.polygons:
        face.use_smooth = False
    return radius + relief


def ring(name, parent, hub, x, radius, width, mat):
    vertices, faces = [], []
    count = 80
    for i in range(count):
        angle = math.tau * i / count
        for edge in (radius - width * .5, radius + width * .5):
            vertices.append((x, hub.y + edge * math.cos(angle), hub.z + edge * math.sin(angle)))
        j = (i + 1) % count
        faces.append((2 * i, 2 * i + 1, 2 * j + 1, 2 * j))
    obj = mesh_part(name, vertices, faces, mat, parent)
    # Give the stripe a thin edge so it reads from either side of the rim.
    obj.modifiers.new("Machined edge", "SOLIDIFY").thickness = .0014


def set_finish(kind, paint_hex, trim_hex):
    for mat in bpy.data.materials:
        if mat.users == 0 or not mat.use_nodes:
            continue
        name = mat.name.lower()
        surface = next((node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED"), None)
        if surface is None:
            continue
        if any(word in name for word in ("enamel", "outdoor paint", "metallic blue", "fairing paint", "clear-coated paint")):
            surface.inputs["Coat Weight"].default_value = .54
            surface.inputs["Coat Roughness"].default_value = .21
            surface.inputs["Metallic"].default_value = .29
            surface.inputs["Roughness"].default_value = .29
            if kind in {"adv", "dirt"} and any(word in name for word in ("teal enamel", "blue outdoor")):
                base = surface.inputs["Base Color"]
                for link in list(base.links):
                    mat.node_tree.links.remove(link)
                base.default_value = (*color(paint_hex), 1)
        if "gold anodised" in name:
            surface.inputs["Base Color"].default_value = (*color(trim_hex), 1)
            surface.inputs["Roughness"].default_value = .33
        if any(word in name for word in ("lamp red", "red lens", "red lamp")):
            surface.inputs["Emission Color"].default_value = (*color("E82537"), 1)
            surface.inputs["Emission Strength"].default_value = .55


def cockpit(kind, parent, trims, dark):
    y, z, width = COCKPITS[kind]
    glass = material("Polarised instrument glass", "233E42", .24, .24, .52)

    def panel(w, length, lift):
        return [(-w, y-length, z+length*.28+lift), (w, y-length, z+length*.28+lift),
                (w*.92, y+length, z-length*.28+lift), (-w*.92, y+length, z-length*.28+lift)]

    solid("Instrument shell", panel(width, .044, -.003), (0, 0, -.019), dark, parent, .004)
    solid("Instrument surround", panel(width*.96, .042, .000), (0, 0, -.006), trims, parent, .002)
    solid("Instrument glass", panel(width*.86, .035, .002), (0, 0, -.004), glass, parent, .002)
    empty_at("RideDial", parent, (0, y + .005, z + .004))


def components(mesh, points):
    # Shared positions reconnect the split normals and UV seams of glTF meshes.
    links = [{vertex.index} for vertex in mesh.vertices]
    shared = {}
    for edge in mesh.edges:
        a, b = edge.vertices
        links[a].add(b)
        links[b].add(a)
    for i, point in enumerate(points):
        key = tuple(round(v, 5) for v in point)
        j = shared.setdefault(key, i)
        links[j].add(i)
        links[i].add(j)
    seen = set()
    for vertex in range(len(points)):
        if vertex in seen:
            continue
        part = {vertex}
        stack = [vertex]
        while stack:
            for linked in links[stack.pop()] - part:
                part.add(linked)
                stack.append(linked)
        seen.update(part)
        yield part


def keep_vertices(mesh, indices, keep=True):
    edit = bmesh.new()
    edit.from_mesh(mesh)
    edit.verts.ensure_lookup_table()
    bmesh.ops.delete(edit, geom=[v for v in edit.verts if (v.index in indices) != keep], context="VERTS")
    edit.to_mesh(mesh)
    edit.free()


def unsprung_parts(steering, carrier, center):
    """Move the donor's compact lower fork castings and through axle together."""
    for obj in list(steering.children):
        if obj.type != "MESH" or not obj.name.startswith("steer_"):
            continue
        mesh = obj.data
        points = [obj.matrix_world @ v.co - center for v in mesh.vertices]
        lower = set()
        for part in components(mesh, points):
            cloud = [points[i] for i in part]
            low = [min(v[i] for v in cloud) for i in range(3)]
            high = [max(v[i] for v in cloud) for i in range(3)]
            close_to_axle = (max(abs(low[0]), abs(high[0])) < .180 and
                             low[1] > -.23 and high[1] < .09 and low[2] > -.075)
            through_axle = high[2] < .024 and low[2] > -.033 and abs(high[1]) < .035 and abs(low[1]) < .035
            one_leg = low[0] > .044 or high[0] < -.044
            low_slider = one_leg and low[2] < .095 and high[2] < .395 and low[2] > -.07
            if close_to_axle and (through_axle or low_slider):
                lower.update(part)
        if not lower:
            continue
        if len(lower) == len(points):
            location = obj.matrix_world.copy()
            obj.parent = carrier
            obj.matrix_world = location
            continue
        part = obj.copy()
        part.data = mesh.copy()
        bpy.context.collection.objects.link(part)
        location = obj.matrix_world.copy()
        part.parent = carrier
        part.matrix_world = location
        part.name = "Lower fork casting"
        obj.data = mesh.copy()
        keep_vertices(part.data, lower)
        keep_vertices(obj.data, lower, False)


def lighter_rotor(wheel, hub, half_width, is_front, kind, steel, dark):
    polished = next((obj for obj in wheel.children if obj.type == "MESH" and
                     any("polished steel" in mat.name.lower() for mat in obj.data.materials)), None)
    if polished is None:
        return
    points = [polished.matrix_world @ v.co - hub for v in polished.data.vertices]
    rotor = set()
    for group in components(polished.data, points):
        limits = [math.hypot(points[i].y, points[i].z) for i in group]
        if len(group) > 120 and max(limits) > .16 and max(limits) - min(limits) > .10:
            rotor.update(group)
    if not rotor:
        return
    keep_vertices(polished.data, rotor, False)
    radius = (.136 if is_front else .112) if kind == "dirt" else (.151 if is_front else .124)
    plane = hub.x - half_width - .009
    vertices, faces = [], []
    count = 96
    for i in range(count):
        angle = math.tau * i / count
        tip = radius * (1.0 - .018 * (1.0 + math.cos(12 * angle)))
        for r in (radius - .029, radius - .024, radius - .012, tip):
            vertices.append((plane, hub.y + r * math.cos(angle), hub.z + r * math.sin(angle)))
        next_i = (i + 1) % count
        for band in range(3):
            if band == 1 and i % 8 in (2, 3, 4):
                continue
            faces.append((4 * i + band, 4 * next_i + band, 4 * next_i + band + 1, 4 * i + band + 1))
    disk = mesh_part("Vented wave rotor", vertices, faces, steel, wheel)
    disk.modifiers.new("Rotor thickness", "SOLIDIFY").thickness = .004
    for i in range(6):
        a = math.tau * i / 6
        path = [(plane + .004, hub.y + r * math.cos(a + sweep), hub.z + r * math.sin(a + sweep))
                for r, sweep in ((.030, -.13), (radius - .028, -.03))]
        tube("Rotor carrier", path, .007, dark, wheel)
        x, y, z = path[-1]
        cylinder("Floating rotor bobbin", (x-.003, y, z), .0053, .004, steel, wheel, (1, 0, 0), 10)


def finish_sport(body, dark):
    red = bpy.data.objects.get("body_11")
    fairing = bpy.data.objects.get("body_12")
    if red is not None and fairing is not None:
        transform = red.matrix_world
        points = [transform @ v.co for v in red.data.vertices]
        decal = bmesh.new()
        decal.from_mesh(red.data)
        decal.verts.ensure_lookup_table()
        unwanted = []
        for group in components(red.data, points):
            if min(abs(points[i].x) for i in group) < .10:
                continue
            if min(points[i].y for i in group) > -.58 and max(points[i].y for i in group) < .12:
                unwanted.extend(decal.verts[i] for i in group)
        bmesh.ops.delete(decal, geom=unwanted, context='VERTS')
        decal.to_mesh(red.data)
        decal.free()
        shell = bmesh.new()
        shell.from_mesh(fairing.data)
        shell.transform(fairing.matrix_world)
        paint_index = len(fairing.data.materials)
        fairing.data.materials.append(red.data.materials[0])
        planes = [((0, -.53, 0), (0, 1, 0)), ((0, .015, 0), (0, -1, 0)),
                  ((0, 0, .756), (0, -.15, 1)), ((0, 0, .801), (0, .10, -1))]
        for point, normal in planes:
            faces = [face for face in shell.faces if abs(face.calc_center_median().x) > .105
                     and -.66 < face.calc_center_median().y < .15 and face.calc_center_median().z > .54]
            edges = {edge for face in faces for edge in face.edges}
            verts = {vert for edge in edges for vert in edge.verts}
            bmesh.ops.bisect_plane(shell, geom=[*faces, *edges, *verts], dist=.00001,
                                   plane_co=point, plane_no=normal)
        for face in shell.faces:
            center = face.calc_center_median()
            if abs(center.x) > .115 and all((center - Vector(p)).dot(Vector(n)) >= 0 for p, n in planes):
                face.material_index = paint_index
        shell.transform(fairing.matrix_world.inverted())
        shell.to_mesh(fairing.data)
        shell.free()
    alloy = material("APEX graphite machined covers", "51565A", .68, .37)
    for side, center_y, height, radius in [(-1, -.229, .330, .083), (1, -.060, .345, .102)]:
        outer = .205 if side < 0 else .218
        cylinder("Crankcase flange", (side * outer, center_y, height), radius, .013, alloy, body, (1, 0, 0))
        cylinder("Recessed engine cover", (side * (outer + .008), center_y, height),
                 radius * .84, .011, dark, body, (1, 0, 0))
        for index in range(6):
            angle = index * math.tau / 6
            cylinder("Case bolt", (side * (outer + .009), center_y + radius * .92 * math.cos(angle),
                     height + radius * .92 * math.sin(angle)), .0044, .003, alloy, body, (1, 0, 0), 6)
        for index in range(5):
            box("Lower case rib", (side * .162, -.078, .236 + index * .019),
                (.014, .142, .006), alloy, body, .002)
    screen = bpy.data.objects.get("body_21")
    if screen is not None:
        inverse = screen.matrix_world.inverted()
        for vertex in screen.data.vertices:
            point = screen.matrix_world @ vertex.co
            rise = min(max((point.z - .879) / .15, 0), 1)
            point.z += .156 * rise * rise
            point.y -= .037 * rise
            vertex.co = inverse @ point
        points = [screen.matrix_world @ vertex.co for vertex in screen.data.vertices]
        rim = []
        for index in range(23):
            across = -.172 + .344 * index / 22
            candidates = [point for point in points if abs(point.x - across) < .012]
            if candidates:
                rim.append(max(candidates, key=lambda point: point.z))
        if len(rim) > 2:
            tube("Smoked bubble rolled rim", rim, .0024, dark, body)
    nose = collision_sampler(red)
    for name in ("body_7", "body_14"):
        obj = bpy.data.objects.get(name)
        if obj is not None:
            bpy.data.objects.remove(obj, do_unlink=True)
    lens = material("APEX · projector", "D6F4FF", .14, .21, .40, 1.05)
    for side in (-1, 1):
        outline = (.029, .142, .053, .118, .821, .869, .785, .830)
        optic = (.043, .132, .060, .113, .817, .859, .796, .836)
        for name, grid, offset, mat in [("Headlamp surround", outline, .002, dark),
                                       ("Inset projector lens", optic, .0038, lens)]:
            x0, x1, x2, x3, z0, z1, z2, z3 = grid
            verts, faces, valid = [], [], set()
            for row in range(7):
                v = row / 6
                for column in range(15):
                    u = column / 14
                    x = side * ((x0 + (x1-x0)*u) * (1-v) + (x2 + (x3-x2)*u) * v)
                    z = (z0 + (z1-z0)*u) * (1-v) + (z2 + (z3-z2)*u) * v
                    hit, *_ = nose.ray_cast((x, -1.05, z), (0, 1, 0), .30)
                    if hit is not None:
                        valid.add(len(verts))
                    verts.append((x, hit.y-offset if hit is not None else -.9, z))
            for row in range(6):
                for column in range(14):
                    a = row * 15 + column
                    quad = (a, a+1, a+16, a+15)
                    if set(quad) <= valid:
                        faces.append(quad if side < 0 else tuple(reversed(quad)))
            part = mesh_part(name, verts, faces, mat, body)
            part.modifiers.new("Optic depth", "SOLIDIFY").thickness = .002


def projector_module(parent, center, axis, width, height, depth, chrome, bulb, glass):
    axis = Vector(axis).normalized()
    across = axis.cross(Vector((0,0,1))).normalized()
    up = across.cross(axis)
    def dish(name, sections, finish):
        vertices = [Vector(center) + across*(width*r*math.cos(step*math.tau/32)) +
                    up*(height*r*math.sin(step*math.tau/32)) + axis*(depth*d)
                    for r,d in sections for step in range(32)]
        faces = [(row*32+i,row*32+(i+1)%32,(row+1)*32+(i+1)%32,(row+1)*32+i)
                 for row in range(len(sections)-1) for i in range(32)]
        mesh_part(name, vertices, faces, finish, parent)
    dish("Ellipsoidal reflector",[(.04,.14),(.39,.22),(.70,.40),(.93,.74),(1,1),(.95,1.05)],chrome)
    cylinder("Collimated emitter",Vector(center)+axis*depth*.38,height*.32,.003,bulb,parent,axis,24)
    dish("Formed outer lamp glass",[(1,1),(.96,1.06),(.77,1.18),(.41,1.28),(.001,1.31)],glass)


def trail_panels(kind, body, steering, paint, trim, dark):
    for side in (-1, 1):
        solid("Radiator shroud", [(side*.111, -.047, 1.021), (side*.146, -.303, .962),
              (side*.143, -.386, .860), (side*.180, -.245, .717), (side*.144, -.150, .780)],
              (side*.014, 0, 0), paint, body, .004)
        tube("Radiator shroud accent", [(side*.140, -.080, .999), (side*.161, -.299, .945),
             (side*.160, -.363, .860)], .003, trim, body)
        cylinder("Shroud fastener", (side*.178, -.256, .810), .0056, .006, dark, body,
                 (1, 0, 0), 10, .0004)
    if kind == "dirt":
        lens = material("TRAIL · trail lamp", "DBF1DE", .06, .23, .29, 1.2)
        outline = [(-.088, -.560, .945), (.088, -.560, .945),
                   (.063, -.587, .821), (-.063, -.587, .821)]
        solid("Trail lamp shroud", outline, (0, .045, 0), dark, steering, .009)
        solid("Protected LED crossbar", [(-.060, -.584, .901), (.060, -.584, .901),
              (.054, -.588, .871), (-.054, -.588, .871)], (0, .008, 0), lens, steering, .004)


def join_small_parts(pivots):
    # Preserve the assembly names and mirror UVs. The editable file retains
    # each fastener and part while the game only submits a few meshes per rig.
    for pivot in pivots:
        groups = {}
        for obj in list(pivot.children):
            if obj.type in {"MESH", "CURVE"} and len(obj.data.materials) == 1:
                mat = obj.data.materials[0]
                groups.setdefault(mat, []).append(obj)
        for mat, parts in groups.items():
            if len(parts) == 1 and parts[0].type == "MESH":
                if mat.name == "StreetMirrorGlass":
                    parts[0].name = mat.name
                continue
            bpy.ops.object.select_all(action="DESELECT")
            for part in parts:
                part.select_set(True)
            bpy.context.view_layer.objects.active = parts[0]
            bpy.ops.object.convert(target="MESH")
            if len(bpy.context.selected_objects) > 1:
                bpy.ops.object.join()
            bpy.context.object.name = mat.name if mat.name == "StreetMirrorGlass" else f"{pivot.name} · {mat.name}"


def build(kind):
    src = "street_650_lagoon" if kind == "street" else kind
    if kind in {"sport", "adv", "dirt"}:
        # Their earlier Blender files predate the steering head and hand rigs.
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.import_scene.gltf(filepath=str(MODELS / f"{kind}_ride.glb"))
    else:
        bpy.ops.wm.open_mainfile(filepath=str(MODELS / "blender_source" / f"{src}.blend"), load_ui=False)
    bpy.context.view_layer.update()
    body, steering, front, rear = [bpy.data.objects[name] for name in
                                   ("Body", "Steering", "FrontWheel", "RearWheel")]
    for obj in list(steering.children):
        if obj.name.startswith(("fender_", "Pavement front fender", "Front fender stay")):
            bpy.data.objects.remove(obj, do_unlink=True)
        elif kind != "street" and obj.name == "steer_8" and kind in {"city", "cruiser"}:
            bpy.data.objects.remove(obj, do_unlink=True)
    if kind == "cruiser":
        for obj in list(body.children):
            if obj.name.startswith(("Full rear mudguard", "Rear fender support")):
                bpy.data.objects.remove(obj, do_unlink=True)
    paint_hex, trim_hex, front_arc, rear_arc, front_gap, rear_gap = FINISH[kind]
    set_finish(kind, paint_hex, trim_hex)
    paint = material("Satin pearl · wheel guards", paint_hex, .25, .28, .60)
    trim = material("Anodised alloy · rim accent", trim_hex, .70, .30, .32)
    steel = material("CNC brake and axle hardware", "919C9E", .84, .29)
    graphite = material("Hard-coated fork and brake castings", "242C30", .45, .40)
    liner = material("Textured rear tire guard", "272D30", .12, .63)
    rubber = material("Silica-compound tire tread", "24272B", .01, .81)
    if kind != "street":
        cockpit(kind, body if kind in {"sport", "touring"} else steering, trim, graphite)
    if kind == "sport":
        finish_sport(body, graphite)
    elif kind in {"dirt", "motard"}:
        trail_panels(kind, body, steering, paint, trim, graphite)
    if kind in {"street","sport"}:
        cover = material("Headlamp optical polycarbonate","CADCE0",.03,.10,.82)
        cover.node_tree.nodes.get("Principled BSDF").inputs["Alpha"].default_value=.18
        chrome = material("Vacuum plated optical bowl","BBC4C6",.94,.17)
        emitter = material("Cool white LED","BDD9E7",.09,.19,.25,.64)
        if kind=="sport":
            visor = next(obj for obj in body.children if obj.name.startswith("Inset projector lens"))
            shell = visor.data.materials[0]
            shader=shell.node_tree.nodes.get("Principled BSDF")
            shader.inputs["Emission Strength"].default_value=.035
            shader.inputs["Base Color"].default_value=(*color("374951"),1)
            shell.name="APEX smoked optical bed"
            for visor in [obj for obj in body.children if obj.name.startswith("Inset projector lens")]:
                points=[visor.matrix_world@vertex.co for vertex in visor.data.vertices]
                center=sum(points,Vector())/len(points)
                closest=min(points,key=lambda point:(point-center).length_squared)
                side=1 if closest.x>0 else -1
                projector_module(body,closest+Vector((0,-.005,0)),(side*.31,-.86,.39),
                                 .028,.012,.010,chrome,emitter,cover)
                brow=[min(points,key=lambda point:(point.x-side*x)**2+(point.z-z)**2)
                      +Vector((0,-.003,0)) for x,z in [(.051,.819),(.080,.834),(.108,.848),(.126,.855)]]
                tube("Upper optical guide",brow,.0023,emitter,body)
        else:
            for side in (-1,1):
                projector_module(steering,(side*.034,-.681,.897),(0,-1,0),
                                 .021,.021,.009,chrome,emitter,cover)
    tread_pairs = []
    assemblies = []
    for is_front, wheel, arc, gap in ((True, front, front_arc, front_gap), (False, rear, rear_arc, rear_gap)):
        hub = wheel.matrix_world.translation.copy()
        tyre, half_width, radius = tyre_size(wheel)
        if kind in {"adv", "dirt"}:
            radius = tread_blocks(wheel, hub, half_width, radius, rubber, kind)
        elif kind != "street":
            tyre.data.materials[0] = rubber
            tread_pairs.append((tyre, hub.y, hub.z, half_width))
        marker = empty_at("FrontTireSection" if is_front else "RearTireSection", wheel, hub)
        # Godot GLTF maps Blender Z to Y. The marker stores width and radius.
        marker.location = (half_width, 0.0, radius)
        assembly = empty_at("FrontHardware" if is_front else "RearHardware", wheel.parent, hub)
        bpy.context.view_layer.update()
        assemblies.append(assembly)
        guard_shell("Front fender" if is_front else "Rear hugger", assembly, hub,
                    half_width, radius, arc, gap, paint if is_front or kind == "cruiser" else liner)
        if is_front:
            unsprung_parts(steering, assembly, hub)
        if kind in {"adv", "dirt", "touring"}:
            lighter_rotor(wheel, hub, half_width, is_front, kind, steel, graphite)
        for side in (-1, 1):
            x = hub.x + side * (half_width + .022)
            if is_front:
                top_width = hub.x + side * (half_width + .012)
                tube("Fender stay", [(x, hub.y+.005, hub.z+radius*.52),
                                     (x, hub.y-.040, hub.z+radius*.83),
                                     (top_width, hub.y-.025, hub.z+radius+gap)], .0050, graphite, assembly)
                box("Radial brake caliper", (x, hub.y+.105, hub.z+.080),
                    (.032, .081, .044), graphite, assembly, .009)
                for offset in (-.019, .019):
                    cylinder("Captive caliper bolt", (x+side*.017, hub.y+.105+offset, hub.z+.080),
                             .0055, .004, steel, assembly, (1, 0, 0), 10, .0006)
            cylinder("Flanged axle end", (x, hub.y, hub.z), .018, .015,
                     steel, assembly, (1, 0, 0), 18)
            if kind != "street":
                ring("Turned rim stripe", wheel, hub, hub.x + side * half_width * .85,
                     radius * (.64 if kind in {"adv", "dirt", "touring"} else .71), .0032, trim)
        print(f"AXLE {kind} {'front' if is_front else 'rear'} radius={radius:.4f} "
              f"half_width={half_width:.4f} fender_gap={gap:.3f}", flush=True)

    if tread_pairs:
        tyre_tread(tread_pairs, rubber)
    make_clearance(kind, body, steering)
    if kind == "sport":
        spar = bpy.data.objects["body_0"]
        inverse = spar.matrix_world.inverted()
        for vertex in spar.data.vertices:
            point = spar.matrix_world @ vertex.co
            height = min(max((point.z - .655) / .115, 0), 1)
            neck = min(max((point.y + .397) / .096, 0), 1)
            tail = min(max((.11 - point.y) / .090, 0), 1)
            point.x *= 1 - .36 * height * neck * tail
            vertex.co = inverse @ point
        yoke = bpy.data.objects["steer_17"]
        points = [yoke.matrix_world @ vertex.co for vertex in yoke.data.vertices]
        plate = set()
        for group in components(yoke.data, points):
            span = max(points[i].x for i in group) - min(points[i].x for i in group)
            if .27 < span < .31 and min(points[i].z for i in group) > 1.0:
                plate.update(group)
        assert plate, "APEX upper fork yoke not found"
        index = len(yoke.data.materials)
        yoke.data.materials.append(material("Brushed titanium", "777E84", .76, .36))
        for face in yoke.data.polygons:
            if face.vertices[0] in plate:
                face.material_index = index
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.file.pack_all()
    bpy.ops.wm.save_as_mainfile(filepath=str(MODELS / "blender_source" / f"{kind}_contact.blend"), compress=True)
    join_small_parts([body, steering, front, rear, *assemblies])
    staging = MODELS / f"{kind}_contact.tmp.glb"
    bpy.ops.export_scene.gltf(filepath=str(staging), export_format="GLB", export_apply=True, export_yup=True)
    staging.replace(MODELS / f"{kind}_contact.glb")


if __name__ == "__main__":
    chosen = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else list(FINISH)
    for bike in chosen:
        build(bike)
