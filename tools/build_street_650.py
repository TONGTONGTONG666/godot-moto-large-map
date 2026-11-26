"""Build the editable STREET 650 redesign, its game GLB, and a studio preview.

Run with Blender in background mode: blender -b -t 8 -P tools/build_street_650.py
Bike faces -Y in Blender. Keep the original wheel/steering node names for Godot.
"""
import math
import sys
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree


PROJECT = Path(__file__).resolve().parents[1]
MODELS = PROJECT / "assets" / "models"
RUNTIME = PROJECT / ".runtime"


def color(hex_rgb):
    srgb = (int(hex_rgb[i:i + 2], 16) / 255 for i in (0, 2, 4))
    return tuple(v / 12.92 if v < .04045 else ((v + .055) / 1.055) ** 2.4 for v in srgb)


def material(name, swatch, metal=0, rough=.4, coat=0, glow=0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    rgb = color(swatch)
    mat.diffuse_color = (*rgb, 1)
    shader = mat.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*rgb, 1)
    shader.inputs["Metallic"].default_value = metal
    shader.inputs["Roughness"].default_value = rough
    shader.inputs["Coat Weight"].default_value = coat
    shader.inputs["Coat Roughness"].default_value = .15
    if glow:
        shader.inputs["Emission Color"].default_value = (*rgb, 1)
        shader.inputs["Emission Strength"].default_value = glow
    return mat


def use(obj, mat, parent):
    obj.data.materials.clear()
    obj.data.materials.append(mat)
    if parent:
        transform = obj.matrix_world.copy()
        obj.parent = parent
        obj.matrix_world = transform
    return obj


def bevel(obj, amount, segments=3):
    modifier = obj.modifiers.new("Machined edges", "BEVEL")
    modifier.width = amount
    modifier.segments = segments
    normals = obj.modifiers.new("Face-weighted normals", "WEIGHTED_NORMAL")
    normals.keep_sharp = True


def cylinder(name, center, radius, depth, mat, parent, axis=(0, 0, 1), sides=32, edge=.001):
    rotation = Vector(axis).to_track_quat("Z", "Y").to_euler()
    bpy.ops.mesh.primitive_cylinder_add(vertices=sides, radius=radius, depth=depth,
                                        location=center, rotation=rotation)
    obj = bpy.context.object
    obj.name = name
    if sides > 8:
        for face in obj.data.polygons:
            face.use_smooth = len(face.vertices) == 4
    if edge:
        bevel(obj, edge, 2)
    return use(obj, mat, parent)


def solid(name, points, depth, mat, parent, edge=0):
    """Make an extruded panel from a clockwise or counterclockwise world outline."""
    normal = (Vector(points[1]) - Vector(points[0])).cross(Vector(points[2]) - Vector(points[1]))
    if normal.dot(Vector(depth)) > 0:
        points = list(reversed(points))
    size = len(points)
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(points + [Vector(p) + Vector(depth) for p in points], [],
                     [tuple(range(size)), tuple(reversed(range(size, size * 2)))] +
                     [(i, i + size, (i + 1) % size + size, (i + 1) % size) for i in range(size)])
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if edge:
        bevel(obj, edge)
    return use(obj, mat, parent)


def tube(name, points, radius, mat, parent, smooth=False):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 12
    curve.bevel_depth = radius
    curve.bevel_resolution = 3 if smooth else 2
    curve.use_fill_caps = True
    spline = curve.splines.new("BEZIER" if smooth else "POLY")
    if smooth:
        spline.bezier_points.add(len(points) - 1)
        for item, xyz in zip(spline.bezier_points, points):
            item.co = xyz
            item.handle_left_type = item.handle_right_type = "AUTO"
    else:
        spline.points.add(len(points) - 1)
        for item, xyz in zip(spline.points, points):
            item.co = (*xyz, 1)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    return use(obj, mat, parent)


def reflected(outline, sign):
    return [(x * sign, y, z) for x, y, z in outline]


def collision_sampler(obj):
    bpy.context.view_layer.update()
    evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    mesh = evaluated.data
    return BVHTree.FromPolygons([evaluated.matrix_world @ v.co for v in mesh.vertices],
                                [tuple(face.vertices) for face in mesh.polygons])


def remove_original_tank(obj):
    mesh = bmesh.new()
    mesh.from_mesh(obj.data)
    faces = [face for face in mesh.faces if all(
        -.49 < v.co.y < .075 and v.co.z > .79 for v in face.verts)]
    bmesh.ops.delete(mesh, geom=faces, context="FACES")
    mesh.to_mesh(obj.data)
    mesh.free()
    obj.data.update()


def loft(name, rings, mat, parent):
    """Smooth a closed shell through transverse profiles (Y, width, bottom, top)."""
    around = 24
    vertices = []
    for y, width, bottom, top in rings:
        for i in range(around):
            theta = math.tau * i / around
            sx, sz = math.cos(theta), math.sin(theta)
            # Broad shoulders with a rounded crown and an inset lower edge.
            x = width * math.copysign(abs(sx) ** .76, sx) * (1 if sz >= 0 else 1 + .13 * sz)
            z = (top + bottom) / 2 + (top - bottom) / 2 * math.copysign(abs(sz) ** .63, sz)
            vertices.append((x, y, z))
    faces = [tuple(range(around))]
    for start in range(0, around * (len(rings) - 1), around):
        for i in range(around):
            j = (i + 1) % around
            faces.append((start + i, start + i + around, start + j + around, start + j))
    faces.append(tuple(reversed(range(len(vertices) - around, len(vertices)))))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for face in mesh.polygons:
        face.use_smooth = True
    smooth = obj.modifiers.new("Form smoothing", "SUBSURF")
    smooth.levels = 2
    smooth.render_levels = 2
    return use(obj, mat, parent)


def tyre_tread(pairs, rubber):
    """Encode swept sipes in a shared tangent-space normal map."""
    width, height = 1024, 256
    u, v = np.meshgrid(np.arange(width) / width, np.arange(height) / height)
    shoulder = np.abs(2 * v - 1)
    phase = u * 32 - .60 * shoulder - .33 * shoulder**2 + .14 * (v > .5)
    line = abs(np.mod(phase + .5, 1) - .5)
    groove = np.exp(-(line / .065)**4) * np.clip((shoulder - .06) * 14, 0, 1)
    groove *= np.clip((.91 - shoulder) * 23, 0, 1)
    groove += .38 * np.exp(-((np.mod(u * 32 + .37 + .25 * shoulder, 1) - .5) / .06)**4) \
        * np.clip((shoulder - .49) * 20, 0, 1) * np.clip((.93 - shoulder) * 15, 0, 1)
    depth = -.004 * groove
    du = (np.roll(depth, -1, 1) - np.roll(depth, 1, 1)) * width / 2.0
    dv = (np.roll(depth, -1, 0) - np.roll(depth, 1, 0)) * height / 2.0
    nx, ny = -.9 * du, -4 * dv
    normal_length = np.sqrt(nx**2 + ny**2 + 1)
    data = np.stack((.5 + .5 * nx / normal_length, .5 + .5 * ny / normal_length,
                     .5 + .5 / normal_length, np.ones_like(u)), axis=-1).astype(np.float32)
    image = bpy.data.images.new("650 · directional tread normal", width, height)
    image.colorspace_settings.name = "Non-Color"
    image.pixels.foreach_set(data.ravel())
    image.pack()
    nodes = rubber.node_tree.nodes
    tex = nodes.new("ShaderNodeTexImage")
    tex.image = image
    normal = nodes.new("ShaderNodeNormalMap")
    normal.inputs["Strength"].default_value = .42
    rubber.node_tree.links.new(tex.outputs["Color"], normal.inputs["Color"])
    rubber.node_tree.links.new(normal.outputs["Normal"], nodes.get("Principled BSDF").inputs["Normal"])
    for obj, y, z, half_width in pairs:
        uv = obj.data.uv_layers.active
        if uv is None:
            uv = obj.data.uv_layers.new()
        points = [obj.matrix_world @ vert.co for vert in obj.data.vertices]
        coords = [(math.atan2(p.z - z, p.y - y) / math.tau % 1.0,
                   .5 + .49 * p.x / half_width) for p in points]
        for face in obj.data.polygons:
            values = [coords[obj.data.loops[i].vertex_index] for i in face.loop_indices]
            seam = max(p[0] for p in values) - min(p[0] for p in values) > .5
            for i, (angle, across) in zip(face.loop_indices, values):
                uv.data[i].uv = (angle + int(seam and angle < .5), across)


def project_text(text, y, z, size, side, surface, mat, parent):
    font = bpy.data.curves.new(text, "FONT")
    font.body = text
    font.size = size
    font.align_x = "CENTER"
    font.align_y = "CENTER"
    font.resolution_u = 5
    obj = bpy.data.objects.new("Oil tank lettering " + text, font)
    bpy.context.collection.objects.link(obj)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    for vertex in obj.data.vertices:
        local_y = y + vertex.co.x * side
        local_z = z + vertex.co.y
        hit, *_ = surface.ray_cast((side * .4, local_y, local_z), (-side, 0, 0))
        if hit is None:
            raise ValueError(f"Oil tank lettering {text} fell outside the panel at {local_y}, {local_z}")
        vertex.co = hit + Vector((side * .0012, 0, 0))
    obj.data.update()
    use(obj, mat, parent)


def add_parts():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(MODELS / "street_ride.glb"))
    body = bpy.data.objects["Body"]
    steer = bpy.data.objects["Steering"]
    front = bpy.data.objects["FrontWheel"]
    rear = bpy.data.objects["RearWheel"]
    originals = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    paint = material("Lagoon pearl · clear-coated paint", "218D81", .55, .23, .72)
    graphite = material("Graphite powder coat", "232A2D", .45, .41)
    dark = material("Graphite anodised aluminium", "192323", .57, .35)
    steel = material("Satin machined stainless", "A0A9A3", .73, .30)
    bronze = material("Champagne anodised aluminium", "B89157", .69, .32, .22)
    trim = material("Warm silver graphics", "E2D5AF", .35, .37)
    lens = material("Smoked projector optic", "293E43", .44, .17, .56)
    mirror_glass = material("StreetMirrorGlass", "293E43", .44, .17, .56)
    white = material("DRL · soft white", "D0FFF6", .08, .22, 0, 2.0)
    projector = material("Projector · ice white", "DCF1FF", .09, .19, 0, 1.1)
    ruby = material("Tail light · ruby", "FD1729", .07, .24, .2, 2.1)
    rubber = material("Moulded tyre rubber", "25292B", .04, .77)
    saddle = material("Soft-touch saddle upholstery", "181F22", 0, .64)
    stitch = material("Warm grey saddle thread", "A49980", 0, .69)

    replacements = {
        "body_16": paint, "fender_16": paint, "body_17": graphite,
        "steer_10": bronze, "body_10": bronze,
        "front_3": steel, "rear_3": steel, "front_19": dark, "rear_19": dark,
        "front_18": rubber, "rear_18": rubber, "body_13": ruby,
    }
    for obj in originals:
        if obj.name in replacements:
            obj.data.materials[0] = replacements[obj.name]
        if obj.name.startswith("lamp_") or obj.name == "steer_8":
            bpy.data.objects.remove(obj, do_unlink=True)
    remove_original_tank(bpy.data.objects["body_16"])
    tank = loft("Sculpted tank shell", [
        (-.452, .068, .919, .984), (-.430, .110, .881, 1.029),
        (-.381, .157, .839, 1.061), (-.292, .188, .816, 1.071),
        (-.150, .195, .818, 1.062), (-.045, .154, .835, 1.029),
        (.033, .103, .843, .973), (.077, .086, .848, .938),
        (.096, .063, .858, .921),
    ], paint, body)
    seat = loft("Contoured split saddle", [
        (.024, .076, .849, .931), (.057, .103, .825, .915),
        (.135, .139, .815, .904), (.247, .150, .820, .899),
        (.334, .144, .836, .907), (.393, .132, .850, .946),
        (.458, .130, .864, .952), (.587, .116, .874, .956),
        (.656, .093, .887, .958), (.682, .069, .899, .951),
    ], saddle, body)
    tank_shape = collision_sampler(tank)
    seat_shape = collision_sampler(seat)
    tyre_tread([(bpy.data.objects["front_18"], -.72, .30, .060),
                (bpy.data.objects["rear_18"], .72, .315, .090)], rubber)

    # A metal ring surrounds a slightly proud, recessed locking fuel cap.
    hit, *_ = tank_shape.ray_cast((0, -.12, 1.4), (0, 0, -1))
    if hit is not None:
        z = hit.z + .001
        cylinder("Fuel cap bezel", (0, -.12, z), .045, .008, dark, body)
        cylinder("Brushed fuel cap", (0, -.12, z + .007), .035, .007, steel, body)
        cylinder("Cap lock", (0, -.12, z + .011), .011, .003, dark, body)
        for i in range(5):
            angle = math.tau * i / 5
            p = (.039 * math.cos(angle), -.12 + .039 * math.sin(angle), z + .004)
            cylinder("Recessed fuel cap screw", p, .0024, .002, steel, body, sides=8, edge=0)

    for side in (-1, 1):
        # Lettering is projected onto the actual curved fairing.
        project_text("650", -.148, .985, .045, side, tank_shape, trim, body)
        for index in range(24):
            y = .093 + index * .022
            path = []
            for dy in (0.0, .009):
                hit, *_ = seat_shape.ray_cast((.098 * side, y + dy, 1.2), (0, 0, -1))
                if hit is not None:
                    path.append(tuple(hit + Vector((0, 0, .001))))
            if len(path) == 2:
                tube("Saddle topstitch", path, .00065, stitch, body)
    for y in (.151, .197, .243, .289, .460, .505, .550, .595):
        path = []
        for i in range(17):
            x = (i - 8) * .009
            hit, *_ = seat_shape.ray_cast((x, y - .55 * abs(x)**1.2, 1.2), (0, 0, -1))
            if hit is not None:
                path.append(tuple(hit + Vector((0, 0, .0015))))
        tube("Saddle welt", path, .00135, saddle, body)

    # The dial surfaces and its attachment point share the fork's transform.
    dashboard = [(-.067, -.469, 1.112), (.067, -.469, 1.112),
                 (.064, -.399, 1.095), (-.064, -.399, 1.095)]
    solid("Instrument bezel", dashboard, (0, 0, -.017), graphite, steer, .004)
    screen = [(-.056, -.460, 1.111), (.056, -.460, 1.111),
              (.054, -.405, 1.098), (-.054, -.405, 1.098)]
    solid("Instrument screen", screen, (0, 0, -.009), lens, steer, .002)
    dial = bpy.data.objects.new("StreetDial", None)
    bpy.context.collection.objects.link(dial)
    dial.parent = steer
    dial.location = steer.matrix_world.inverted() @ Vector((0, -.431, 1.107))
    for side in (-1, 1):
        bpy.ops.mesh.primitive_uv_sphere_add(segments=32, ring_count=12,
                                             location=(.428 * side, -.243, 1.26))
        optic = bpy.context.object
        optic.name = "Tinted mirror glass"
        for vertex in optic.data.vertices:
            vertex.co.x *= .072
            vertex.co.y *= .006
            vertex.co.z *= .040
        for face in optic.data.polygons:
            face.use_smooth = True
        mirror_uv = optic.data.uv_layers.active
        mirror_side = optic.data.uv_layers.new(name="MirrorSide")
        for loop in optic.data.loops:
            vert = optic.data.vertices[loop.vertex_index]
            mirror_uv.data[loop.index].uv = (.5 + vert.co.x / .144, .5 + vert.co.z / .080)
            mirror_side.data[loop.index].uv = (float(side > 0), .5)
        use(optic, mirror_glass, steer)

    # A twin-projector lamp sits in a shallow metal housing. All parts turn with the fork.
    hood = [(-.106, -.642, .904), (-.083, -.642, .963), (.083, -.642, .963),
            (.106, -.642, .904), (.078, -.642, .824), (-.078, -.642, .824)]
    solid("Twin projector headlamp housing", hood, (0, .09, 0), dark, steer, .011)
    brow = [(-.085, -.654, .929), (-.071, -.654, .951), (.071, -.654, .951),
            (.085, -.654, .929), (.069, -.654, .847), (-.069, -.654, .847)]
    solid("Headlamp optic surround", brow, (0, .02, 0), lens, steer, .005)
    for side in (-1, 1):
        tube("Signature running light", reflected([
            (.013, -.669, .940), (.065, -.669, .940), (.085, -.669, .916),
            (.062, -.669, .855)], side), .0036, white, steer)
        cylinder("Projector outer lens", (side * .034, -.668, .897), .021, .012,
                 steel, steer, axis=(0, 1, 0), sides=32)
        cylinder("Projector glass", (side * .034, -.675, .897), .0178, .006,
                 lens, steer, axis=(0, 1, 0), sides=32)
        cylinder("Projector LED", (side * .034, -.679, .897), .0105, .004,
                 projector, steer, axis=(0, 1, 0), sides=24)

    for side in (-1, 1):
        # Die-cast side scoops add a readable edge to the radiator.
        scoop = reflected([(.175, -.405, .882), (.177, -.523, .822),
                            (.181, -.484, .699), (.190, -.403, .683),
                            (.197, -.429, .773)], side)
        solid("Radiator side shroud", scoop, (.023 * side, .003, 0), graphite, body, .005)
        tube("Anodised radiator edge", reflected([
            (.198, -.407, .877), (.200, -.522, .819), (.203, -.487, .720)], side),
            .0022, bronze, body)
        for y, z in [(-.44, .84), (-.44, .716)]:
            cylinder("Radiator shroud fastener", (.206 * side, y, z), .0048, .003,
                     steel, body, axis=(1, 0, 0), sides=8, edge=.0005)
        # Tone-on-tone rim pinstripes and rotor bobbins follow the spinning wheels.
        for wheel, axial, y, z in [(front, .059, -.72, .30), (rear, .080, .72, .315)]:
            rim = [(side * axial, y + .213 * math.cos(i * math.tau / 96),
                    z + .213 * math.sin(i * math.tau / 96)) for i in range(97)]
            tube("Wheel rim pinstripe", rim, .0016, bronze, wheel)
        for i in range(8):
            angle = i * math.tau / 8
            p = (.085 * side, -.72 + .109 * math.cos(angle), .30 + .109 * math.sin(angle))
            cylinder("Floating front rotor rivet", p, .006, .006, bronze, front,
                     axis=(1, 0, 0), sides=12)
        tube("Split tail light", reflected([
            (.01, .798, .917), (.060, .799, .915), (.109, .745, .924)], side),
            .0042, ruby, body)

    # A replaceable footpeg plate and its hardware are separate editable pieces.
    for side in (-1, 1):
        plate = reflected([(.154, .13, .512), (.167, .355, .496), (.181, .315, .395),
                           (.183, .228, .373), (.163, .204, .428)], side)
        solid("Machined rearset plate", plate, (.009 * side, 0, 0), dark, body, .004)
        for x, y, z in [(.177, .18, .478), (.181, .312, .472), (.187, .25, .404)]:
            cylinder("Rearset hex fastener", (x * side, y, z), .007, .006, steel,
                     body, axis=(1, 0, 0), sides=6, edge=.0007)

    source = bpy.context.scene
    source.unit_settings.system = "METRIC"
    source["source_credit"] = "Base mesh: Innerscene CC0 1.0, see ../street-source.json. STREET 650 refinement: Coast Ride."
    bpy.ops.file.pack_all()
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(MODELS / "blender_source" / "street_650_lagoon.blend"))
    return (body, steer, front, rear)


def export_game(pivots):
    # The editable project keeps individual parts. The game needs one mesh per
    # pivot and material, so extra bolts and stitches don't cost one draw each.
    for pivot in pivots:
        groups = {}
        for part in list(pivot.children):
            if part.type in {"MESH", "CURVE"}:
                groups.setdefault(part.data.materials[0], []).append(part)
        for mat, parts in groups.items():
            if len(parts) == 1 and parts[0].type == "MESH":
                continue
            bpy.ops.object.select_all(action="DESELECT")
            for part in parts:
                part.select_set(True)
            bpy.context.view_layer.objects.active = parts[0]
            bpy.ops.object.convert(target="MESH")
            bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
            bpy.ops.object.join()
            bpy.context.object.name = mat.name if mat.name == "StreetMirrorGlass" else f"{pivot.name} · {mat.name}"
    bpy.ops.export_scene.gltf(filepath=str(MODELS / "street_650_lagoon.glb"),
                             export_format="GLB", export_apply=True, export_yup=True)


def look_at(obj, point):
    obj.rotation_euler = (Vector(point) - obj.location).to_track_quat("-Z", "Y").to_euler()


def area(name, position, aim, watts, hue, size, width):
    light = bpy.data.lights.new(name, "AREA")
    light.shape = "RECTANGLE"
    light.energy = watts
    light.color = hue
    light.size, light.size_y = size, width
    obj = bpy.data.objects.new(name, light)
    bpy.context.collection.objects.link(obj)
    obj.location = position
    look_at(obj, aim)


def render_studio():
    scene = bpy.context.scene
    bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -.003))
    floor = material("Studio floor", "202529", .12, .37)
    shader = floor.node_tree.nodes.get("Principled BSDF")
    noise = floor.node_tree.nodes.new("ShaderNodeTexNoise")
    noise.inputs["Scale"].default_value = 140
    bump = floor.node_tree.nodes.new("ShaderNodeBump")
    bump.inputs["Strength"].default_value = .18
    bump.inputs["Distance"].default_value = .008
    floor.node_tree.links.new(noise.outputs["Fac"], bump.inputs["Height"])
    floor.node_tree.links.new(bump.outputs["Normal"], shader.inputs["Normal"])
    use(bpy.context.object, floor, None)
    bpy.ops.object.camera_add(location=(3.66, -3.43, 1.93))
    scene.camera = bpy.context.object
    scene.camera.data.lens = 56
    look_at(scene.camera, (0, -.03, .69))
    if scene.world is None:
        scene.world = bpy.data.worlds.new("Studio world")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (.25, .35, .42, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = .24
    area("Main softbox", (1.7, -1.9, 3.4), (0, 0, .58), 540, (1, .89, .74), 3.1, 1.34)
    area("Cool strip", (-1.1, .65, 2.55), (0, 0, .52), 640, (.54, .82, 1), 3.8, .53)
    area("Edge light", (1.4, 1.8, 1.32), (0, 0, .55), 220, (1, .72, .39), 2.2, .58)
    area("Low silver reflector", (1.2, -1.7, .66), (0, 0, .56), 64, (.7, .86, 1), 1.9, 1.05)
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x, scene.render.resolution_y = 1440, 940
    scene.render.resolution_percentage = 100
    scene.render.filepath = str(RUNTIME / "street-650-studio.png")
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    RUNTIME.mkdir(exist_ok=True)
    export_game(add_parts())
    if "--asset-only" not in sys.argv:
        render_studio()
