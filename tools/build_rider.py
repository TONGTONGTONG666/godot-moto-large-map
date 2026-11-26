"""Build the articulated rider for the demo with Blender in background mode.

Dimensions are in metres in Godot axes. The sleeves and trousers are
continuous meshes skinned across the elbow and knee. The game poses the
rigs against the handlebar and foot pegs.
"""
import argparse
from functools import partial
from math import cos, exp, pi, sin, tau
from pathlib import Path
import sys

import bpy
import numpy as np

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_street_650 import MODELS, material

SLEEVE_ELBOW = .256
SLEEVE_WRIST = SLEEVE_ELBOW + .220
TROUSER_KNEE = .360
TROUSER_ANKLE = TROUSER_KNEE + .350
HIP = (0.0, .938, .345)
SHOULDER = (.181, 1.265, .111)
GARMENT_TILE = .12


def shell(name, rings, materials, select_material, samples=24, shape=None,
          uv_repeats=(1.0, 1.0), angle_at=None):
    """Loft an oval section through each (height, width, depth, center_z)."""
    vertices = []
    faces = []
    regions = []
    for band, (height, width, depth, center_z) in enumerate(rings):
        for step in range(samples):
            angle = tau * step / samples
            if angle_at:
                angle = angle_at(height, angle)
            relief, lift = shape(height, angle) if shape else (0.0, 0.0)
            # Blender +Y maps to Godot -Z.
            vertices.append((sin(angle) * (width + relief), cos(angle) * (depth + relief) - center_z, height + lift))
    for band in range(len(rings) - 1):
        for step in range(samples):
            next_step = (step + 1) % samples
            faces.append((band * samples + step, (band + 1) * samples + step,
                          (band + 1) * samples + next_step, band * samples + next_step))
            angle = tau * (step + .5) / samples
            regions.append(select_material(band, min(angle, tau - angle)))
    faces.extend([tuple(range(samples)),
                  tuple((len(rings) - 1) * samples + i for i in reversed(range(samples)))])
    regions.extend([0, 0])
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    uv = mesh.uv_layers.new(name="Garment panels")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    for mat in materials:
        mesh.materials.append(mat)
    for face, region in zip(mesh.polygons, regions):
        face.material_index = region
        face.use_smooth = len(face.vertices) == 4
        for loop in face.loop_indices:
            band, step = divmod(mesh.loops[loop].vertex_index, samples)
            if face.use_smooth:
                unwrapped = samples if step == 0 and face.index % samples == samples - 1 else step
                height_uv = (rings[band][0] - rings[0][0]) / (rings[-1][0] - rings[0][0])
                uv.data[loop].uv = (unwrapped / samples * uv_repeats[0], height_uv * uv_repeats[1])
            else:
                angle = step * tau / samples
                uv.data[loop].uv = (.5 + .46 * sin(angle), .5 + .46 * cos(angle))
    # The export needs triangulated caps to calculate tangent-space fabric normals.
    obj.modifiers.new("Triangulate end caps", 'TRIANGULATE').min_vertices = 5
    return obj


def piping(name, points, radius, finish, parent=None, closed=False):
    curve = bpy.data.curves.new(name, 'CURVE')
    curve.dimensions = '3D'
    curve.resolution_u = 3
    curve.bevel_depth = radius
    curve.bevel_resolution = 0
    spline = curve.splines.new('BEZIER')
    spline.bezier_points.add(len(points) - 1)
    spline.use_cyclic_u = closed
    for control, (x, y, z) in zip(spline.bezier_points, points):
        control.co = (x, -z, y)
        control.handle_left_type = 'AUTO'
        control.handle_right_type = 'AUTO'
    seam = bpy.data.objects.new(name, curve)
    seam.parent = parent
    seam.data.materials.append(finish)
    bpy.context.collection.objects.link(seam)
    # Export the stitching as mesh geometry in glTF.
    bpy.ops.object.select_all(action='DESELECT')
    bpy.context.view_layer.objects.active = seam
    seam.select_set(True)
    bpy.ops.object.convert(target='MESH')
    return bpy.context.view_layer.objects.active


def crease(height, angle, center, around, width, span, slope, depth):
    arc = (angle - around + pi) % tau - pi
    across = (height - center - slope * arc) / width
    envelope = exp(-((arc / span) ** 4))
    return depth * envelope * (exp(-across ** 2) - .48 * exp(-((across - 1.1) / .78) ** 2))


def cloth_shape(folds, drape=0.0):
    def contour(height, angle):
        relief = sum(crease(height, angle, *fold) for fold in folds)
        relief += drape * sin(3 * angle + height * 17) * cos(angle - height * 11)
        return relief, .24 * relief * sin(angle + height * 18)

    return contour


def relief_maps(name, height, roughness, normal_strength):
    dx = (np.roll(height, 1, axis=1) - np.roll(height, -1, axis=1)) * normal_strength
    dy = (np.roll(height, 1, axis=0) - np.roll(height, -1, axis=0)) * normal_strength
    norm = np.sqrt(dx * dx + dy * dy + 1)
    ones = np.ones_like(height)
    normal = np.stack((.5 + dx / norm / 2, .5 + dy / norm / 2, .5 + .5 / norm, ones), axis=-1)
    packed = np.stack((ones, np.clip(roughness, 0.0, 1.0), np.zeros_like(height), ones), axis=-1)
    return make_data_image(name + " normal", normal), make_data_image(name + " roughness", packed)


def hide_grain(across, along):
    cells = 53
    scatter = np.random.default_rng(650).uniform(.12, .88, (cells, cells, 2))
    across = across * cells / tau
    along = along * cells / tau
    column = across.astype(int)
    row = along.astype(int)
    nearest = np.full_like(across, np.inf)
    second = np.full_like(across, np.inf)
    for offset_row in (-1, 0, 1):
        for offset_column in (-1, 0, 1):
            neighbor_y = row + offset_row
            neighbor_x = column + offset_column
            jitter = scatter[neighbor_y % cells, neighbor_x % cells]
            distance = (across - neighbor_x - jitter[..., 0]) ** 2 + (along - neighbor_y - jitter[..., 1]) ** 2
            second = np.minimum(second, np.maximum(nearest, distance))
            nearest = np.minimum(nearest, distance)
    return np.tanh(3.2 * (np.sqrt(second) - np.sqrt(nearest))) - .54


def garment_maps(name, weave):
    size = 384
    phase = tau * np.arange(size) / size
    across, along = np.meshgrid(phase, phase)
    dye = .58 * np.cos(3 * along - 2 * across) * np.sin(2 * along + 3 * across)
    dye += .28 * np.sin(7 * across + 4 * along) + .14 * np.cos(11 * along - 4 * across)
    if weave == "nylon":
        warp = np.cos(70 * across + .12 * np.sin(5 * along))
        weft = np.cos(66 * along + .14 * np.sin(3 * across))
        crossover = np.cos(35 * across) * np.cos(33 * along)
        relief = .31 * (warp + weft) + .33 * (warp - weft) * crossover
        tone = 1.0 + .13 * relief + .086 * dye
        roughness = .88 + .04 * dye + .048 * relief
    elif weave == "denim":
        twill = np.cos(48 * across + 32 * along + .19 * np.sin(4 * along))
        relief = .55 * twill + .23 * np.cos(80 * along) + .16 * np.cos(64 * across)
        tone = 1.0 + .14 * relief + .10 * dye
        roughness = .84 + .07 * relief
    elif weave == "flake":
        grains = np.random.default_rng(174).random(across.shape)
        relief = np.maximum(grains - .89, 0) * 5
        tone = .98 + .38 * relief
        roughness = .25 - .18 * relief
    elif weave == "rib":
        ribs = np.cos(42 * across)
        yarn = np.cos(54 * along - 1.3 * np.abs(np.sin(42 * across)))
        relief = .63 * ribs + .32 * yarn * (.68 + .32 * ribs)
        tone = 1.0 + .23 * relief + .055 * dye
        roughness = .93 + .027 * dye + .035 * relief
    else:
        relief = hide_grain(across, along) + .065 * np.sin(119 * across - 88 * along)
        tone = 1.0 + .22 * relief + .093 * dye
        roughness = .64 - .092 * relief + .046 * dye
    return (*relief_maps(name, relief, roughness, .42), tone)


def make_data_image(name, rgba, color_space='Non-Color'):
    size = rgba.shape[0]
    image = bpy.data.images.new(name, size, size)
    image.colorspace_settings.name = color_space
    image.pixels.foreach_set(rgba.astype(np.float32).ravel())
    image.pack()
    return image


def use_grain(finish, maps, intensity):
    tree = finish.node_tree
    shader = tree.nodes["Principled BSDF"]
    normal_texture = tree.nodes.new('ShaderNodeTexImage')
    normal_texture.image = maps[0]
    normal = tree.nodes.new('ShaderNodeNormalMap')
    normal.inputs["Strength"].default_value = intensity
    tree.links.new(normal_texture.outputs["Color"], normal.inputs["Color"])
    tree.links.new(normal.outputs["Normal"], shader.inputs["Normal"])
    finish_texture = tree.nodes.new('ShaderNodeTexImage')
    finish_texture.image = maps[1]
    separate = tree.nodes.new('ShaderNodeSeparateColor')
    tree.links.new(finish_texture.outputs["Color"], separate.inputs["Color"])
    tree.links.new(separate.outputs["Green"], shader.inputs["Roughness"])


def use_garment_maps(finish, maps, intensity):
    use_grain(finish, maps, intensity)
    tree = finish.node_tree
    shader = tree.nodes["Principled BSDF"]
    tint = np.array(shader.inputs["Base Color"].default_value[:3])
    linear = maps[2][..., None] * tint
    rgb = np.clip(np.where(linear < .0031308, linear * 12.92, 1.055 * linear ** (1 / 2.4) - .055), 0, 1)
    rgba = np.concatenate((rgb, np.ones((*rgb.shape[:2], 1))), axis=-1)
    color_texture = tree.nodes.new('ShaderNodeTexImage')
    color_texture.image = make_data_image(finish.name + " dye", rgba, 'sRGB')
    tree.links.new(color_texture.outputs["Color"], shader.inputs["Base Color"])


def cloth_point(rings, index, angle, contour, rise=0.0):
    height, width, depth, center_z = rings[index]
    relief, lift = contour(height, angle)
    return sin(angle) * (width + relief + rise), height + lift, -cos(angle) * (depth + relief + rise) + center_z


def profile_point(rings, contour, height, angle, rise=0.0):
    """Sample the loft between rings so a trim piece follows the garment."""
    for index, (top, *_) in enumerate(rings[1:], start=1):
        if height <= top:
            bottom = rings[index - 1][0]
            blend = max(0.0, (height - bottom) / (top - bottom))
            lower = cloth_point(rings, index - 1, angle, contour, rise)
            upper = cloth_point(rings, index, angle, contour, rise)
            return tuple(start + (end - start) * blend for start, end in zip(lower, upper))
    return cloth_point(rings, len(rings) - 1, angle, contour, rise)


def inset_panel(name, sample, center, span, thickness, finish, edge, parent=None, flexible=False,
                uv_repeats=(1.0, 1.0), corner_power=1.0):
    """Lay a rounded panel over a loft, tapering into its fabric at the edge."""
    height, angle = center
    length, width = span
    segments = 48 if flexible else 24
    layers = (
        (.19, .99), (.36, .97), (.53, .93), (.68, .86), (.80, .76),
        (.90, .63), (.97, .51), (1.0, .43), (1.01, -.32),
    ) if flexible else ((.46, .94), (.77, .74), (.93, .42), (1.0, .14))
    first_edge = len(layers) - (2 if flexible else 1)
    vertices = [sample(height, angle, thickness)]
    coordinates = [(.5, .5)]
    faces = []
    for radial, relief in layers:
        for step in range(segments):
            phase = tau * step / segments
            along = cos(phase)
            across = sin(phase)
            if corner_power != 1.0:
                along = np.copysign(abs(along) ** corner_power, along)
                across = np.copysign(abs(across) ** corner_power, across)
            across *= .92 + .08 * along
            vertices.append(sample(height + radial * length * along,
                                   angle + radial * width * across, thickness * relief))
            coordinates.append((.5 + .5 * radial * across, .5 + .5 * radial * along))
    for step in range(segments):
        following = (step + 1) % segments
        faces.append((0, 1 + step, 1 + following))
        for band in range(len(layers) - 1):
            start = 1 + band * segments
            end = start + segments
            faces.append((start + step, end + step, end + following, start + following))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata([(x, -z, y) for x, y, z in vertices], [], faces)
    uv = mesh.uv_layers.new(name="Garment panels")
    for loop in mesh.loops:
        across, along = coordinates[loop.vertex_index]
        uv.data[loop.index].uv = (across * uv_repeats[0], along * uv_repeats[1])
    mesh.materials.append(finish)
    mesh.materials.append(edge)
    for face in mesh.polygons:
        face.use_smooth = True
        face.material_index = int(face.index % len(layers) >= first_edge)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    obj.parent = parent
    return obj


def join_details(mesh, pieces):
    bpy.ops.object.select_all(action='DESELECT')
    for piece in [mesh, *pieces]:
        piece.select_set(True)
    bpy.context.view_layer.objects.active = mesh
    bpy.ops.object.join()


def make_rig(name, bones):
    armature = bpy.data.armatures.new(f"{name} bones")
    rig = bpy.data.objects.new(f"{name}Rig", armature)
    bpy.context.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode='EDIT')
    for bone_name, (across, height, aft), length in bones:
        bone = armature.edit_bones.new(bone_name)
        bone.head = (across, -aft, height)
        bone.tail = (across, -aft, height + length)
    bpy.ops.object.mode_set(mode='OBJECT')
    return rig


def skin_mesh(mesh, rig, bone_names):
    mesh.parent = rig
    skin = mesh.modifiers.new("Garment skin", 'ARMATURE')
    skin.object = rig
    return [mesh.vertex_groups.new(name=name) for name in bone_names]


def transition(low, high, value):
    weight = min(max((value - low) / (high - low), 0.0), 1.0)
    return weight * weight * (3 - 2 * weight)


def skin_limb(mesh, seams, bend, end, blend, twist_sleeve=False):
    bones = [
        ("Upper", (0.0, 0.0, 0.0), bend),
        ("Hinge", (0.0, bend, 0.0), .049),
        ("Fore", (0.0, bend, 0.0), end - bend),
    ]
    if twist_sleeve:
        for index in (1, 2):
            height = bend + (end - bend) * index / 3
            bones.append((f"ForeTwist{index}", (0.0, height, 0.0), (end - bend) / 3))
        bones.append(("Wrist", (0.0, end, 0.0), .043))
    rig = make_rig(mesh.name, bones)
    join_details(mesh, seams)
    groups = skin_mesh(mesh, rig, (bone[0] for bone in bones))
    for vertex in mesh.data.vertices:
        height = vertex.co.z
        at_hinge = transition(bend - blend, bend + .009, height)
        at_fore = transition(bend - .009, bend + blend, height)
        weights = [1 - at_hinge, at_hinge - at_fore, at_fore]
        if twist_sleeve:
            span = (end - bend) / 3
            distal = [transition(bend + .026, bend + span, height),
                      transition(bend + span, end - span, height),
                      transition(end - span, end - .008, height)]
            weights[2:] = [at_fore * (high - low) for high, low in zip([1, *distal], [*distal, 0])]
        for group, weight in zip(groups, weights):
            if weight > 0:
                group.add([vertex.index], weight, 'REPLACE')


def skin_jacket(jacket, details):
    bones = [
        ("Waist", HIP, .14),
        ("Chest", (0.0, 1.147, .161), .16),
        ("LeftShoulder", (-SHOULDER[0], *SHOULDER[1:]), .064),
        ("RightShoulder", SHOULDER, .064),
    ]
    rig = make_rig(jacket.name, bones)
    for mesh in (jacket, *details):
        waist, chest, left, right = skin_mesh(mesh, rig, (bone[0] for bone in bones))
        for vertex in mesh.data.vertices:
            across, _, height = vertex.co
            low = 1.0 - transition(.955, 1.137, height)
            shoulder = transition(.102, .209, abs(across)) * transition(1.149, 1.278, height)
            shoulder *= 1.0 - low
            for group, weight in ((waist, low), (chest, 1.0 - low - shoulder),
                                  (left if across < 0.0 else right, shoulder)):
                if weight > 0.0:
                    group.add([vertex.index], weight, 'REPLACE')


def sleeve_rig(shell_cloth, stretch, reinforcement, hem, shoulder, seam, armor, knit):
    rings = [
        (-.063,.019,.020,.008),(-.051,.034,.032,.007),(-.034,.049,.043,.004),
        (-.015,.059,.052,-.001),(.010,.065,.057,-.005),(.033,.067,.057,-.007),
        (.055,.066,.054,-.006),(.079,.063,.051,-.004),(.101,.060,.049,-.002),
        (.127,.058,.047,-.001),(.155,.055,.045,.001),(.181,.053,.043,.002),
        (.201,.051,.042,.002),(.216,.050,.042,.001),(.227,.050,.043,-.001),
        (.238,.051,.045,-.004),(.250,.051,.048,-.007),(.261,.051,.048,-.007),
        (.272,.051,.047,-.006),(.285,.050,.044,-.004),(.299,.049,.042,-.001),
        (.314,.050,.041,.001),(.329,.050,.041,.002),(.345,.048,.039,.003),
        (.360,.046,.036,.003),(.375,.044,.035,.003),(.389,.042,.034,.002),
        (.401,.041,.033,.001),(.413,.040,.032,.001),(.425,.037,.030,0),
        (.434,.038,.031,0),(.441,.038,.031,0),(.448,.0375,.0305,0),
        (.454,.036,.029,0),(.459,.0355,.0285,0),(.465,.035,.028,0),
        (.472,.034,.027,0),(.478,.033,.026,0),(.485,.031,.0245,0),
        (.492,.029,.023,0),
    ]
    folds = cloth_shape([
        (.034, 1.69, .015, 1.12, -.022, .004),
        (.065, 4.59, .024, 1.06, .028, .007),
        (.109, 2.75, .024, 1.08, .032, .004),
        (.201, 2.18, .017, 1.21, .027, .006),
        (.224, 3.59, .009, 1.41, -.022, .007),
        (.242, 2.93, .008, 1.40, .012, .008),
        (.259, 3.32, .010, 1.52, -.016, .008),
        (.279, 3.57, .012, 1.35, -.023, .008),
        (.299, 3.06, .011, 1.25, .015, .006),
        (.305, 1.31, .016, .81, -.022, .005),
        (.363, 5.66, .013, .93, -.020, .004),
        (.390, 1.66, .012, 1.14, -.020, .0045),
        (.411, 4.70, .011, 1.31, .022, .0065),
        (.431, 2.69, .009, 1.29, .014, .0062),
        (.446, .75, .007, .96, -.008, .0034),
    ], .0017)

    panel_boundary = tau / 3

    def panel_edge(height):
        return 2.17 - .52 * exp(-((height - .373) / .074) ** 4) + .12 * transition(.408, .460, height)

    def angle_at(height, angle):
        arc = min(angle, tau - angle)
        edge = panel_edge(height)
        if arc < panel_boundary:
            shifted = arc * edge / panel_boundary
        else:
            shifted = pi - (pi - arc) * (pi - edge) / (pi - panel_boundary)
        return shifted if angle <= pi else tau - shifted

    def contour(height, angle):
        relief, lift = folds(height, angle)
        if height >= .454:
            rib = .00065 * cos(24 * angle) * exp(-((height - .472) / .014) ** 4)
            return rib, .0016 * sin(2 * angle)
        arc = min(angle, tau - angle)
        seam_rise = .0014 * exp(-((arc - panel_edge(height)) / .074) ** 2)
        seam_rise *= transition(.285, .332, height) * (1.0 - transition(.415, .437, height))
        diagonal_cut = .012 * sin(angle) * exp(-((height - .314) / .036) ** 2)
        inner_elbow = max(0.0, -cos(angle)) ** 2 * exp(-((height - SLEEVE_ELBOW) / .055) ** 2)
        return relief - .0047 * inner_elbow + seam_rise, lift + diagonal_cut

    def panels(band, angle):
        height = rings[band][0]
        if height >= .454:
            return 4
        if height >= .434:
            return 2
        if height < .027 or (height < .066 and angle > 1.41):
            return 3
        if angle <= panel_boundary:
            return 0
        return 5 if height >= .314 else 1

    sleeve = shell("Sleeve", rings, [shell_cloth, stretch, hem, shoulder, knit, reinforcement], panels,
                   72, contour, (2.0, (rings[-1][0] - rings[0][0]) / GARMENT_TILE), angle_at)
    sample = partial(profile_point, rings, contour)
    seams = [inset_panel("Recessed elbow reinforcement", sample, (.246, 0), (.088, 1.10),
                         .0036, armor, hem, flexible=True, corner_power=.70)]
    seams.append(inset_panel("Shoulder abrasion panel", sample, (.033, 0), (.057, 1.45),
                             .0021, armor, shoulder, flexible=True, corner_power=.78))
    for side in (-1.0, 1.0):
        seams.append(piping("Elbow panel topstitch",
                            [sample(height, side * angle, .0014)
                             for height, angle in ((.177, .62), (.195, .95), (.231, 1.09),
                                                   (.272, 1.06), (.302, .85), (.319, .45))],
                            .00055, seam))
    seams.append(inset_panel("Sleeve adjuster", sample, (.437, 2.60),
                             (.012, .65), .0026, hem, seam, flexible=True))
    for side in (-1.0, 1.0):
        points = [sample(height, (side * panel_edge(height)) % tau, .0006)
                  for height, *_ in rings if .299 <= height <= .434]
        seams.append(piping("Bound forearm seam", points, .00074, seam))
    seams.append(piping("Rolled sleeve hem",
                        [sample(.447, tau * step / 36, .0005) for step in range(36)],
                        .0010, hem, closed=True))
    skin_limb(sleeve, seams, SLEEVE_ELBOW, SLEEVE_WRIST, .087, twist_sleeve=True)


def trouser_rig(pants, textile, seam, armor, trim):
    rings = [
        (-.029,.009,.009,-.002),(-.022,.024,.022,-.002),(-.014,.035,.034,-.002),
        (.004,.048,.046,-.002),(.032,.064,.061,-.002),(.066,.078,.072,-.002),
        (.107,.082,.075,0),(.151,.080,.073,.001),(.192,.076,.068,.003),(.232,.073,.063,.003),
        (.267,.068,.059,.002),(.292,.064,.057,.001),(.309,.063,.056,-.002),
        (.323,.062,.057,-.004),(.336,.061,.059,-.006),(.349,.061,.061,-.008),
        (.361,.061,.063,-.009),(.374,.061,.062,-.009),(.387,.060,.060,-.007),
        (.401,.059,.057,-.005),(.415,.059,.054,-.004),(.429,.059,.052,-.003),
        (.445,.059,.052,-.002),(.464,.060,.053,0),(.487,.059,.052,.002),
        (.517,.056,.049,.004),(.560,.053,.046,.005),(.601,.049,.042,.004),
        (.635,.046,.040,.002),(.655,.044,.039,0),(.673,.043,.038,.001),
        (.693,.042,.037,.002),(.711,.040,.035,.002),
    ]
    folds = cloth_shape([
        (.088, 1.55, .027, 1.25, -.050, .008),
        (.120, 4.67, .033, 1.00, .060, .007),
        (.289, .99, .024, 1.04, -.033, .007),
        (.316, 2.10, .017, 1.12, .026, .009),
        (.347, 4.25, .015, 1.26, -.028, .009),
        (.386, 2.48, .015, 1.36, .022, .011),
        (.416, 4.38, .018, 1.32, -.024, .011),
        (.451, .89, .023, 1.12, .032, .008),
        (.473, 5.36, .018, .92, -.030, .006),
        (.655, 1.14, .016, 1.24, -.027, .005),
        (.684, 4.54, .013, 1.39, .025, .006),
    ], .0025)

    def contour(height, angle):
        relief, lift = folds(height, angle)
        inner_knee = max(0.0, -cos(angle)) ** 2 * exp(-((height - TROUSER_KNEE) / .081) ** 2)
        fullness = .009 * exp(-((height - .17) / .15) ** 2) + .007 * exp(-((height - .50) / .11) ** 2)
        return relief * 1.23 + fullness - .015 * inner_knee, lift

    def panels(band, angle):
        height = rings[band][0]
        return int(.283 < height < .464 and angle > 2.49)

    leg = shell("Trouser", rings, [pants, textile], panels, 48, contour)
    sample = partial(profile_point, rings, contour)
    seams = [inset_panel("Knee abrasion panel", sample, (.367, 0), (.103, 1.14),
                         .009, armor, trim, flexible=True, corner_power=.65)]
    for side in (-1, 1):
        points = [cloth_point(rings, index, side * (1.47 + .16 * exp(-((height - TROUSER_KNEE) / .16) ** 2)),
                              contour, .0007)
                  for index, (height, *_) in enumerate(rings) if 3 <= index < len(rings) - 2]
        seams.append(piping("Trouser flat seam", points, .0012, seam))
    skin_limb(leg, seams, TROUSER_KNEE, TROUSER_ANKLE, .119)


def build_jacket(leather, textile, trim, shoulder, seam, reflector, zipper):
    rings = [
        (.909,.151,.093,.306),(.924,.170,.103,.299),(.938,.179,.111,.288),
        (.951,.181,.114,.279),(.963,.181,.116,.270),(.976,.178,.115,.264),
        (.990,.175,.113,.257),(1.009,.170,.114,.247),(1.028,.168,.115,.237),
        (1.050,.167,.117,.224),(1.074,.169,.119,.210),(1.101,.175,.125,.196),
        (1.127,.181,.129,.183),(1.154,.189,.131,.168),(1.178,.200,.131,.154),
        (1.200,.208,.126,.142),(1.222,.216,.120,.127),(1.241,.219,.113,.119),
        (1.258,.217,.107,.111),(1.275,.211,.099,.108),(1.292,.195,.090,.105),
        (1.309,.170,.082,.104),(1.326,.138,.073,.104),(1.342,.105,.066,.105),
        (1.360,.084,.061,.106),(1.378,.073,.058,.107),
    ]
    folds = cloth_shape([
        (.942, 3.16, .013, 1.36, .012, .006),
        (.961, 1.81, .016, .92, -.036, .010),
        (.977, 4.14, .015, 1.21, .029, .009),
        (.992, 2.56, .020, 1.12, -.048, .009),
        (1.019, 3.66, .021, 1.22, .047, .007),
        (1.036, 5.39, .018, .90, .043, .006),
        (1.077, .69, .025, .79, -.060, .005),
        (1.151, 2.04, .023, .96, .060, .007),
        (1.176, 4.03, .027, 1.08, -.057, .006),
        (1.209, 1.33, .020, .74, .044, .006),
        (1.266, 2.46, .019, .76, -.053, .004),
    ], .0014)

    def contour(height, angle):
        relief, lift = folds(height, angle)
        rear = max(0.0, -cos(angle))
        scapula = .009 * rear * sin(2 * angle) ** 2 * exp(-((height - 1.222) / .082) ** 2)
        spine = .004 * rear ** 10 * exp(-((height - 1.189) / .124) ** 2)
        yoke = .014 * cos(angle) * exp(-((height - 1.210) / .099) ** 2)
        flex_band = exp(-((height - 1.024 + .015 * sin(angle)) / .060) ** 6)
        pleats = .0030 * flex_band * rear ** 2.7 * cos((height - 1.024) * 331 + 1.5 * sin(angle))
        shoulder_cap = .013 * sin(angle) ** 2 * exp(-((height - 1.265) / .051) ** 2)
        hem_roll = .009 * exp(-((height - .951) / .022) ** 2)
        return relief + scapula - spine + pleats + hem_roll + shoulder_cap, lift + yoke

    def panels(band, angle):
        height = .5 * (rings[band][0] + rings[band + 1][0])
        if height < .940:
            return 1
        if 1.012 - .032 * cos(angle) < height < 1.071 - .012 * cos(angle) and angle > 1.29:
            return 1
        if 1.224 + .031 * cos(angle) < height < 1.339 and angle > .88:
            return 2
        return int(1.38 < angle < 1.94)

    refined = []
    for ring, next_ring in zip(rings, rings[1:]):
        refined.append(ring)
        if .955 < ring[0] < 1.107:
            for step in (.25, .50, .75):
                refined.append(tuple(a + (b - a) * step for a, b in zip(ring, next_ring)))
    rings = [*refined, rings[-1]]
    jacket = shell("Jacket", rings, [leather, textile, shoulder], panels, 72, contour,
                   (7.0, (rings[-1][0] - rings[0][0]) / GARMENT_TILE))
    jacket_sample = partial(profile_point, rings, contour)
    collar = shell("Stand collar", [
        (1.337,.096,.062,.100),(1.353,.091,.065,.102),(1.375,.083,.063,.104),
        (1.390,.078,.062,.105),(1.397,.074,.060,.105),
    ], [trim, textile], lambda band, angle: int(band == 3), 32,
        lambda height, angle: (0.0, -.006 * cos(angle) * ((height - 1.337) / .060)))
    collar.parent = jacket

    details = [
        collar,
        piping("Main zipper welt", [jacket_sample(at, 0.0, .0009) for at, *_ in rings if at >= .938],
               .0029, trim, jacket),
        piping("Zipper pull", [jacket_sample(1.309, -.022, .003), jacket_sample(1.326, -.020, .004),
                               jacket_sample(1.326, .022, .004), jacket_sample(1.309, .020, .003)],
               .0013, zipper, jacket, closed=True),
        piping("Bound jacket hem", [jacket_sample(.940, tau * station / 36, .0012) for station in range(36)],
               .0021, trim, jacket, closed=True),
    ]
    for height in (1.224, 1.230):
        details.append(piping("Curved back yoke seam",
                              [jacket_sample(height + .031 * cos(angle), angle, .0009)
                               for angle in [.92 + index * .185 for index in range(25)]],
                              .00105, seam, jacket))
    for height, sweep in ((1.012, -.032), (1.071, -.012)):
        points = [jacket_sample(height + sweep * cos(angle), angle, .001)
                  for angle in [1.31 + index * .19 for index in range(20)]]
        details.append(piping("Stretch panel binding", points, .00125, trim, jacket))
    for side in (-1, 1):
        details.append(inset_panel("Floating shoulder guard", jacket_sample, (1.271, side * 1.65),
                                   (.048, .63), .009, shoulder, trim, jacket))
        details.append(piping("Jacket side seam",
                              [jacket_sample(at, side * 1.41, .0008) for at, *_ in rings if .938 <= at <= 1.222],
                              .0009, seam, jacket))
        pocket = ((.990, .57), (1.009, .67), (1.050, .82), (1.101, 1.03))
        points = [jacket_sample(at, side * angle, .0011) for at, angle in pocket]
        details.append(piping("Pocket welt", points, .00225, trim, jacket))
        stitched = [jacket_sample(at, side * (angle + .045), .0008) for at, angle in pocket]
        details.append(piping("Pocket flap stitching", stitched, .00075, seam, jacket))
        details.append(inset_panel("Waist adjustment flap", jacket_sample, (.966, side * 1.62),
                                   (.013, .37), .0032, trim, seam, jacket))
        details.append(piping("Rear visibility strip",
                              [jacket_sample(1.211 + .049 * (angle - 2.31), side * angle, .0015)
                               for angle in (2.12, 2.34, 2.52, 2.72)],
                              .0017, reflector, jacket))
    skin_jacket(jacket, details)
    return jacket, details


def build_helmet(paint, visor, gasket, reflector):
    rings = [
        (1.380,.051,.064,.106),(1.388,.074,.088,.107),(1.399,.094,.111,.099),
        (1.417,.105,.132,.087),(1.440,.116,.149,.080),(1.462,.122,.155,.081),
        (1.480,.125,.152,.088),(1.501,.127,.151,.091),(1.526,.128,.151,.100),
        (1.547,.126,.150,.103),(1.563,.124,.145,.105),(1.581,.118,.134,.107),
        (1.602,.106,.117,.109),(1.621,.085,.095,.112),(1.636,.056,.064,.113),
        (1.643,.028,.031,.113),(1.646,.008,.010,.113),
    ]

    def contour(height, angle):
        arc = abs((angle + pi) % tau - pi)
        temple = sin(angle) ** 2 * exp(-(arc / 1.93) ** 6)
        sweep = .024 * exp(-((height - 1.475) / .044) ** 2)
        sweep -= .012 * exp(-((height - 1.557) / .043) ** 2)
        recess = -.004 * exp(-((height - 1.515) / .043) ** 8 - (arc / 1.49) ** 14)
        chin = .0080 * exp(-((height - 1.438) / .027) ** 2 - (arc / .68) ** 6)
        cheek = -.0044 * temple * exp(-((height - 1.438) / .023) ** 2)
        rear_shell = .025 * max(0.0, -cos(angle)) ** 3 * exp(-((height - 1.564) / .021) ** 2)
        return recess + chin + cheek + rear_shell, temple * sweep

    def panels(band, angle):
        return int(band == 0 or (band == 1 and angle > 2.10))

    helmet = shell("Helmet", rings, [paint, gasket], panels, 80, contour)
    sample = partial(profile_point, rings, contour)
    details = [
        visor_insert("Shell visor gasket", sample, 1.52, .0046, .0041, gasket, helmet),
        visor_insert("Formed visor", sample, 1.47, 0.0, .0065, visor, helmet),
        visor_insert("Inset anti-fog shield", sample, 1.27, -.0065, .0076, visor, helmet),
        inset_panel("Intercom mounting shoe", sample, (1.478,-1.94), (.023,.34), .009,
                    gasket, gasket, helmet, corner_power=.58),
        inset_panel("Intercom graphite housing", sample, (1.478,-1.94), (.019,.30), .018,
                    paint, gasket, helmet, corner_power=.55),
        inset_panel("Intercom rocker", lambda h,a,r: sample(h,a,.014+r), (1.479,-1.95),
                    (.006,.12), .005, reflector, gasket, helmet),
        inset_panel("Chin intake", sample, (1.438, 0), (.010, .39), .0028, gasket, paint, helmet),
        inset_panel("Crown intake", sample, (1.577, 0), (.011, .33), .0055, gasket, paint, helmet),
        inset_panel("Rear exhaust housing", sample, (1.557, pi), (.014, .58), .0036, paint, gasket,
                    helmet, corner_power=.63),
        inset_panel("Rear reflector", sample, (1.436, pi), (.0038, .31), .0011, reflector, gasket,
                    helmet, corner_power=.63),
    ]
    for side in (-1, 1):
        details.append(inset_panel("Visor pivot", sample, (1.516, side * 1.47),
                                   (.011, .097), .0028, gasket, paint, helmet))
        details.append(inset_panel("Rear exhaust slot", sample, (1.554, pi + side * .28),
                                   (.0058, .22), .0051, gasket, paint, helmet, corner_power=.57))
        details.append(inset_panel("Pivot fastener", lambda h,a,r: sample(h,a,r+.003),
                                   (1.516,side*1.47), (.005,.043), .0018, reflector, gasket, helmet))
    for height in (1.434,1.439,1.444):
        details.append(piping("Chin intake louvre", [sample(height, angle, .0034)
                              for angle in (-.27,-.13,0,.13,.27)], .0012, paint, helmet))
    details.append(piping("Shell base seal",
                          [sample(1.411 + .009 * sin(angle) ** 2, angle, .0008)
                           for angle in [tau * step / 48 for step in range(48)]],
                          .00165, gasket, helmet, closed=True))
    return helmet, details


def build_pack(hard, textile, trim, reflector):
    rings = [(.999,.040,.032,.378),(1.016,.084,.052,.365),(1.048,.116,.069,.348),
             (1.119,.134,.080,.303),(1.210,.142,.083,.250),(1.269,.131,.075,.219),
             (1.301,.104,.061,.203),(1.318,.060,.040,.194),(1.324,.021,.016,.194)]
    pack = shell("Backpack", rings, [hard,textile,trim],
                 lambda band,angle: 1 if angle<1.65 else int(band<1)*2, 44)
    sample = partial(profile_point,rings,lambda height,angle:(0,0))
    pieces = []
    for side in (-1,1):
        pieces.append(piping("Clamshell zip welt",[sample(row[0],side*1.80,.001)
                             for row in rings[1:-1]],.003,trim,pack))
        pieces.append(piping("Shell reflective blade",[sample(height,side*angle,.001)
                             for height,angle in [(1.092,2.68),(1.136,2.57),(1.213,2.40),(1.247,2.37)]],
                             .0023,reflector,pack))
        pieces.append(piping("Shoulder harness",[(side*x,y,z) for x,y,z in [
            (.09,1.284,.216),(.131,1.310,.145),(.147,1.298,.085),(.149,1.260,.035),
            (.131,1.192,.053),(.136,1.116,.120),(.149,1.076,.216),(.108,1.066,.327)]],
            .012,textile,pack))
    return pack,pieces


def visor_insert(name, sample, half_angle, margin, stand_off, finish, parent):
    vertices = []
    faces = []
    steps = 44
    rows = 10
    for row in range(rows + 1):
        vertical = row / rows
        for index in range(steps + 1):
            across = 2 * index / steps - 1
            corner = abs(across) ** 5
            bottom = 1.475 + .034 * corner - margin
            top = 1.556 - .030 * corner + margin
            height = bottom + (top - bottom) * vertical
            sweep = half_angle - .074 * (2 * vertical - 1) ** 2
            x, y, z = sample(height, across * sweep, stand_off)
            vertices.append((x, -z, y))
    for row in range(rows):
        for index in range(steps):
            low = row * (steps + 1) + index
            high = low + steps + 1
            faces.append((low, high, high + 1, low + 1))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(vertices, [], faces)
    mesh.materials.append(finish)
    for face in mesh.polygons:
        face.use_smooth = True
    mesh.update()
    shield = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(shield)
    shield.parent = parent
    return shield


def build_glove(leather, palm, armor, binding, thread):
    rings = [
        (-.076,.020,.017,0),(-.064,.027,.023,0),(-.052,.031,.025,0),
        (-.028,.038,.026,-.003),(.006,.043,.026,-.005),(.027,.042,.025,-.003),
        (.045,.035,.022,.004),(.055,.028,.019,.012),(.061,.015,.013,.016),
    ]
    contour = cloth_shape([(-.027, 2.7, .016, 1.0, .028, .002)])
    def panels(band, angle):
        if band < 2:
            return 1
        return 2 if angle > 1.82 else 0

    glove = shell("Glove", rings, [leather, binding, palm], panels, 32, contour,
                  (2.0, (rings[-1][0] - rings[0][0]) / GARMENT_TILE))
    sample = partial(profile_point, rings, contour)
    return glove, [inset_panel("Knuckle protector", sample, (.018, 0), (.027, 1.29),
                               .003, armor, thread, glove, uv_repeats=(.59, .45))]


def build_boot(leather, armor, trim, sole):
    rings = [
        (-.047,.043,.100,-.053),(-.044,.048,.106,-.055),(-.034,.049,.108,-.057),
        (-.030,.045,.103,-.055),(-.024,.044,.1005,-.054),(-.014,.045,.101,-.053),
        (.001,.044,.095,-.049),(.019,.043,.084,-.041),(.034,.042,.070,-.028),
        (.048,.041,.056,-.013),(.062,.040,.045,.002),(.078,.039,.042,.004),
        (.094,.038,.040,.005),(.108,.037,.039,.006),
    ]

    def contour(height, angle):
        toe = .0046 * sin(2 * angle) ** 2 * (.63 + .37 * cos(angle))
        toe *= exp(-((height + .017) / .039) ** 2)
        tread = .0009 * (cos(20 * angle) ** 4 - 1) * exp(-((height + .043) / .003) ** 2)
        return toe + tread, 0.0

    def panels(band, angle):
        height = rings[band][0]
        if band < 3:
            return 3
        if band == 3 or height >= .094:
            return 2
        return int((height < .001 and angle < .98) or (height < .078 and angle > 2.12))

    boot = shell("Boot", rings, [leather, armor, trim, sole], panels, 48, contour)
    sample = partial(profile_point, rings, contour)
    details = [inset_panel("Shift pad", sample, (.027, 0), (.026, .87), .0035, armor, trim, boot)]
    for side in (-1, 1):
        details.append(inset_panel("Malleolus protection", sample, (.071, side * 1.52),
                                   (.031, .65), .007, armor, trim, boot))
    details.append(piping("Boot welt", [cloth_point(rings, 4, tau * step / 48, contour, .0005)
                                       for step in range(0, 48, 3)],
                          .0008, trim, boot, closed=True))
    return boot, details


def main():
    arguments = argparse.ArgumentParser(description=__doc__)
    arguments.add_argument("--output", type=Path, default=MODELS)
    options = arguments.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    output = options.output.resolve()
    (output / "blender_source").mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.preferences.filepaths.save_version = 0
    leather = material("Graphite riding leather", "332C29", .0, .49, .16)
    armor = material("Satin leather protection", "252729", .025, .46, .12)
    textile = material("Stretch fabric inserts", "30363A", .0, .88)
    trim = material("Rubberized binding", "202428", .0, .84)
    shoulder = material("Waxed textile panels", "282725", .0, .58, .14)
    seam = material("Charcoal garment thread", "4A5050", .0, .86)
    reflector = material("Smoked silver reflective trim", "878777", .20, .70)
    zipper = material("Worn steel zipper", "65615A", .65, .46)
    pants = material("Slate riding trousers", "293749", .0, .84)
    helmet_paint = material("Graphite satin helmet shell", "414952", .34, .24, .87)
    use_garment_maps(helmet_paint, garment_maps("Graphite metallic flake", "flake"), .11)
    glass = material("Smoked visor", "17212C", .54, .13, .86)
    gasket = material("Visor seal and vents", "141719", .0, .66)
    sole = material("Molded boot sole", "161819", .0, .80)
    sleeve_shell = material("Storm blue sleeve nylon", "332F2D", .0, .70)
    sleeve_stretch = material("Graphite sleeve gusset", "2C3237", .0, .91)
    sleeve_panel = material("Slate forearm reinforcement", "3A4248", .0, .86)
    sleeve_hem = material("Bound charcoal sleeve hem", "2A3036", .0, .86)
    sleeve_thread = material("Slate sleeve thread", "494D50", .0, .89)
    knit = material("Smoke grey rib knit cuff", "303538", .0, .93)
    nylon_maps = garment_maps("Riding woven nylon", "nylon")
    for finish, strength in ((sleeve_shell, .56), (sleeve_stretch, .39), (sleeve_panel, .68),
                             (textile, .54)):
        use_garment_maps(finish, nylon_maps, strength)
    use_garment_maps(pants, garment_maps("Indigo diagonal twill", "denim"), .69)
    use_garment_maps(knit, garment_maps("Sleeve rib knit", "rib"), .67)

    glove_leather = material("Graphite glove leather", "272624", .0, .64)
    glove_palm = material("Reinforced palm leather", "242729", .0, .79)
    glove_armor = material("Padded knuckle leather", "343638", .04, .35, .16)
    glove_binding = material("Glove cuff binding", "282B2D", .0, .83)
    glove_thread = material("Charcoal glove thread", "535A60", .0, .89)
    glove_maps = garment_maps("Glove pebbled hide", "hide")
    for finish, strength in ((glove_leather, .92), (glove_palm, .45),
                             (leather, .57), (armor, .51), (shoulder, .42)):
        use_garment_maps(finish, glove_maps, strength)

    jacket = build_jacket(leather, textile, trim, shoulder, seam, reflector, zipper)
    pack = build_pack(material("Molded graphite luggage", "333C41", .18, .36, .31), textile, trim, reflector)
    shell("Seat", [
        (.836,.106,.075,.351),(.866,.153,.101,.338),(.896,.174,.116,.326),
        (.925,.180,.119,.319),(.949,.174,.113,.307),(.973,.145,.098,.289),
        (.993,.104,.070,.267),
    ], [pants, textile], lambda band, angle: int(band == 5), 40)
    helmet, helmet_details = build_helmet(helmet_paint, glass, gasket, reflector)
    sleeve_rig(sleeve_shell, sleeve_stretch, sleeve_panel, sleeve_hem, shoulder, sleeve_thread, armor, knit)
    trouser_rig(pants, textile, seam, armor, trim)
    glove = build_glove(glove_leather, glove_palm, glove_armor, glove_binding, glove_thread)
    boot = build_boot(leather, armor, trim, sole)

    # The numeric pose points are in the game. Keep these reusable part meshes
    # at their own origins in the exported asset.
    bpy.ops.wm.save_as_mainfile(filepath=str(output / "blender_source" / "coast_rider.blend"))
    for mesh, details in (jacket, pack, (helmet, helmet_details), glove, boot):
        join_details(mesh, details)
    bpy.ops.export_scene.gltf(filepath=str(output / "coast_rider.glb"), export_format="GLB",
                             export_yup=True, export_apply=True, export_tangents=True)


if __name__ == "__main__":
    main()
