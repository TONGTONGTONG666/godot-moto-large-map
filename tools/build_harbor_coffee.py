"""Build the original Breakwater Coffee building at metre scale.

Run Blender in background mode with --python pointing to this file.
Use -- --output-dir PATH to build a candidate without replacing the game asset.
Blender +X faces the apron and +Y runs along the facade.
"""

from argparse import ArgumentParser
from math import atan, cos, radians, sin, tau
from pathlib import Path
from random import Random
import sys

import bmesh
import bpy
from mathutils import Vector
from mathutils.bvhtree import BVHTree


args = ArgumentParser()
args.add_argument("--output-dir", type=Path, default=Path(__file__).resolve().parents[1] / "assets" / "coast")
OUT = args.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []).output_dir.resolve()
RNG = Random(82147)
DETAIL = Random(7295)
bpy.ops.wm.read_factory_settings(use_empty=True)


def finish(name, srgb, roughness, metallic=0.0):
    rgb = [int(srgb[c:c+2], 16) / 255 for c in (0, 2, 4)]
    color = tuple(v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4 for v in rgb)
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*color, 1.0)
    material.use_nodes = True
    shader = material.node_tree.nodes.get("Principled BSDF")
    shader.inputs["Base Color"].default_value = (*color, 1.0)
    shader.inputs["Roughness"].default_value = roughness
    shader.inputs["Metallic"].default_value = metallic
    return material


plaster = finish("Salt-stained lime plaster", "CCC2A8", .87)
stone = finish("Rough stone and mortar", "8F8570", .93)
concrete = finish("Cast concrete", "908B7B", .89)
cedar = finish("Weathered coastal cedar", "785440", .81)
trim = finish("Painted blue cedar", "35585B", .64)
frame = finish("Oiled bronze window frames", "39362D", .49, .35)
glass = finish("Breakwater low-iron glazing", "9AAFB2", .20)
glass.surface_render_method = "BLENDED"
glass.use_backface_culling = True
glass_nodes = glass.node_tree
glass_vertex = glass_nodes.nodes.new("ShaderNodeVertexColor")
glass_vertex.layer_name = "Glaze"
glass_shader = glass_nodes.nodes.get("Principled BSDF")
glass_nodes.links.new(glass_vertex.outputs["Color"], glass_shader.inputs["Base Color"])
glass_shader.inputs["Alpha"].default_value = .125
metal = finish("Oxidized iron", "53534B", .45, .55)
ceramic = finish("Terracotta planters", "855241", .8)
shutters = finish("Warm grey doors and trim", "75685A", .71)
chalk = finish("Blackboard slate", "202D31", .87)
soil = finish("Planter soil", "3D3229", .97)
paint = finish("Sign enamel", "233A3F", .6)
roof = [finish("Baked roof tile " + str(i), color, .77)
        for i, color in enumerate(("7D5447", "95644F", "A26D53", "8B5A4D", "754F46"))]
stained_stones = [stone, finish("Deep stone faces", "756F62", .9),
                  finish("Pale stone faces", "989387", .89)]
porch_wood = [cedar] + [finish("Veranda board " + color, color, roughness) for color, roughness
                       in (("805E47", .77), ("6F5243", .84), ("795B49", .75))]


def box(name, at, size, material, bevel=.02, rotation=None):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1)
    for vertex in bm.verts:
        for axis in range(3):
            vertex.co[axis] *= size[axis]
    if bevel:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=min(bevel, min(size) * .27),
                       segments=2 if min(size) > .065 else 1, affect="EDGES")
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    mesh.materials.append(material)
    result = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(result)
    result.location = at
    if rotation:
        result.rotation_euler = rotation
    return result


def beam(name, a, b, width, material):
    a, b = Vector(a), Vector(b)
    result = box(name, a.lerp(b, .5), (width, width, (b - a).length), material, .011)
    result.rotation_euler = (b - a).to_track_quat("Z", "Y").to_euler()
    return result


def turn(name, at, profile, material, segments=16):
    coords = [(radius * cos(step * tau / segments), radius * sin(step * tau / segments), height)
              for radius, height in profile for step in range(segments)]
    faces = [tuple(reversed(range(segments)))]
    for ring in range(len(profile) - 1):
        for step in range(segments):
            edge = ring * segments
            nxt = (step + 1) % segments
            faces.append((edge + step, edge + nxt, edge + segments + nxt, edge + segments + step))
    faces.append(tuple(range(len(coords) - segments, len(coords))))
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(coords, [], faces)
    for polygon in mesh.polygons[1:-1]:
        polygon.use_smooth = True
    mesh.materials.append(material)
    result = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(result)
    result.location = at
    return result


def pane(x, y, bottom, width, top, upper):
    cols, rows = 12, 5
    coords = [(0, width * (col / cols - .5), (top - bottom) * row / rows)
              for row in range(rows + 1) for col in range(cols + 1)]
    faces = [(index, index + 1, index + cols + 2, index + cols + 1)
             for row in range(rows) for col in range(cols) for index in [row * (cols + 1) + col]]
    mesh = bpy.data.meshes.new("Thin glass")
    mesh.from_pydata(coords, [], faces)
    mesh.materials.append(glass)
    glazes = mesh.color_attributes.new(name="Glaze", type="FLOAT_COLOR", domain="POINT")
    mottling = ([RNG.uniform(.12, .25) + RNG.uniform(.13, .28) for _ in range(5)]
                if not upper else [.35] * 5)
    for index, vertex in enumerate(glazes.data):
        row, col = divmod(index, cols + 1)
        edge = max(0.0, 1.0 - row * .43, 1.0 - min(col, cols - col) * .64)
        haze = mottling[min(col * 5 // (cols + 1), 4)]
        tint = .52 + .32 * edge + .53 * haze
        vertex.color = (.35 * tint, .47 * tint, .50 * tint, 1.0)
    result = bpy.data.objects.new("Glass in rebate", mesh)
    bpy.context.collection.objects.link(result)
    result.location = (x, y, bottom)


def window(x, y, sill, width, top, upper=False):
    middle = (sill + top) * .5
    height = top - sill
    box("Stone sill", (x+.04, y, sill-.055), (.29, width+.27, .12), concrete)
    for center in (y-width*.5, y+width*.5):
        box("Deep jamb", (x-.025, center, middle), (.24, .12, height+.13), trim, .015)
    for z in (sill+.02, top):
        box("Window rail", (x-.016, y, z), (.21, width, .096), frame)
    pane(x-.095, y, sill+.024, width-.044, top-.023, upper)
    for horizontal in (-.33, 0.0, .33) if width > 1.3 else (0.0,):
        box("Vertical sash bar", (x-.066, y+width*horizontal, middle),
            (.062, .047, height-.08), frame, .005)
    dividers = (.54,) if upper else (.29, .76)
    for fraction in dividers:
        box("Horizontal sash bar", (x-.066, y, sill+height*fraction),
            (.064, width-.06, .046), frame, .005)


def roof_tiles(y_min, y_max, x_min, x_max, origin_z, pitch, gable=False):
    def height(x):
        return origin_z - (abs(x) if gable else x-x_min) * pitch

    slope = atan(pitch)
    for i in range(round((x_max-x_min) / .32) + 1):
        x = x_min + i * .32
        for j in range(round((y_max-y_min) / .43)):
            y = y_min + (j+.5)*.43 + (i % 2)*.077
            tilt = slope if not gable or x > 0 else -slope
            box("Overlapping fired tile", (x, y, height(x) + RNG.uniform(-.009,.011)),
                (.39, .429, .038), RNG.choice(roof), .007, (0, tilt, 0))


box("Mortar bed", (0, 0, .23), (8.25, 14.42, .59), stone, .045)
box("Rear limewashed wall", (-3.95, 0, 2.03), (.29, 14.12, 3.40), plaster)
for side in (-1, 1):
    box("Side wall", (0, side*6.98, 2.03), (7.8, .30, 3.40), plaster)
    box("Side lintel", (0, side*7.02, 3.66), (8.06, .33, .25), trim)
    for i in range(12):
        x = (i-5.5)*.67
        box("Exposed foundation stone", (x, side*7.21, .30),
            (RNG.uniform(.58,.65), .12, RNG.uniform(.26,.42)), RNG.choice(stained_stones), .042)
    for opening in (-2.34, .44, 2.85):
        box("Side wall storm shutter", (opening, side*7.18, 2.12), (.94, .095, 1.32), trim)
        for i in range(8):
            box("Shutter slat", (opening, side*7.242, 1.58+i*.145), (.84, .042, .055), shutters, .006)

box("Front lintel", (3.92, 0, 3.42), (.30, 14.1, .66), plaster)
for side in (-1, 1):
    box("Lower front stone sill", (3.92, side*4.02, .625), (.30, 6.07, .47), stone)
for y, width in ((-6.67,.64),(-3.30,.56),(-.97,.36),(.97,.36),(3.30,.56),(6.67,.64)):
    box("Stucco reveal", (3.92, y, 2.04), (.33, width, 2.57), plaster)
for y, width in ((-4.98, 2.74), (-2.18, 1.71), (2.18, 1.71), (4.98, 2.74)):
    window(4.035, y, .88, width, 3.12)
box("Door kick panel", (3.80, 0, .76), (.11, 1.74, .61), cedar)
box("Door head rail", (3.80, 0, 2.96), (.11, 1.74, .21), cedar)
for side in (-1, 1):
    box("Door stile", (3.80, side*.812, 1.96), (.11, .116, 1.96), cedar)
box("Door inset panel", (3.858, 0, .758), (.032, 1.39, .376), trim, .012)
window(4.015, 0, 1.02, 1.53, 2.86)
box("Door handle", (4.08, -.64, 1.10), (.11, .046, .22), metal, .009)
box("Entry threshold", (4.14, 0, .53), (.43, 1.84, .11), concrete)

# A raised attic at the center breaks up the roofline as seen on the bend.
box("Attic rear wall", (-3.92, .12, 4.44), (.26, 7.50, 1.75), plaster)
for y in (-3.50, 3.74):
    box("Attic end wall", (-.64, y, 4.44), (6.82, .26, 1.75), plaster)
box("Attic front spandrel", (2.91, .12, 4.14), (.30, 7.70, .77), plaster)
box("Attic front lintel", (2.90, .12, 5.49), (.32, 7.68, .42), plaster)
for left, right in ((-3.73, -2.89), (-1.57, -.54), (.78, 1.82), (3.14, 3.97)):
    box("Attic pier", (2.90, (left+right)*.5, 4.87), (.27, right-left, 1.22), plaster)
for y in (-2.23, .12, 2.48):
    window(3.03, y, 4.50, 1.33, 5.29, True)
for side in (-1, 1):
    box("Main roof underlay", (side*2.28, 0, 3.88),
        (4.98, 15.21, .15), cedar, .027, (0, side*atan(.20), 0))
    box("Eaves fascia", (side*4.55, 0, 3.403), (.16, 15.43, .22), cedar)
    box("Attic roof underlay", (side*1.9-.50, .12, 5.745), (4.06, 8.21, .13), cedar,
        .026, (0, side*atan(.193), 0))
roof_tiles(-7.57, 7.52, -4.62, 4.62, 4.41, .20, True)
roof_tiles(-3.98, 4.24, -4.43, 3.42, 6.19, .193, True)
box("Chimney", (-2.78, 4.94, 4.75), (.74, .86, 2.21), stone, .05)
for i in range(5):
    box("Chimney mortar seams", (-2.398, 4.94, 4.26+i*.28), (.065, .875, .029), concrete, .005)
box("Chimney cap", (-2.78, 4.94, 5.88), (.94, 1.00, .15), concrete)

box("Porch joists and edge", (4.91, 0, .35), (2.18, 14.53, .12), cedar, .027)
for board in range(78):
    course = 14.53 / 78
    box("Veranda deck board", (4.91, (board+.5)*course-7.265, .43),
        (2.18, course-.005, .04), DETAIL.choice(porch_wood), .002)
for y in (-6.67, -3.41, 3.41, 6.67):
    box("Timber post base", (5.76, y, .55), (.34,.35,.26), stone, .036)
    box("Veranda column", (5.76, y, 1.78), (.16,.18,2.49), cedar, .015)
    for side in (-1, 1):
        if abs(y+side*.45) < 7.04:
            beam("Timber knee brace", (5.76, y, 2.46), (5.76, y+side*.45, 2.91), .11, cedar)
box("Veranda header", (5.76, 0, 2.97), (.22, 14.80, .23), cedar)
box("Shed veranda roof", (4.94, 0, 3.27), (2.62, 15.06, .12), cedar, .025,
    (0, atan(.156), 0))
roof_tiles(-7.51, 7.51, 3.78, 6.30, 3.48, .156)
box("Rain gutter", (6.28, 0, 3.03), (.13, 15.14, .115), metal, .024)
for y in (-7.39, 7.39):
    beam("Downspout", (5.90, y, .26), (5.90, y, 2.87), .085, metal)
    beam("Downspout elbow", (5.90, y, 2.85), (6.28, y, 3.04), .085, metal)
    beam("Downspout outlet", (5.90, y, .27), (6.23, y, .12), .085, metal)
for x, z, depth in ((6.12, .28, .53), (6.40, .15, .53), (6.67, .042, .51)):
    box("Worn entry step", (x, 0, z), (depth, 3.63, .16), concrete, .042)

for y in (-5.36, 5.36):
    box("Window planter", (5.89, y, .67), (.51, 1.69, .40), ceramic, .058)
    box("Planter rim", (5.89, y, .884), (.58, 1.78, .09), ceramic, .020)
    box("Soil bed", (5.89, y, .935), (.46, 1.66, .03), soil, .013)
    for side in (-1, 1):
        box("Bench metal feet", (4.77, y+side*.57, .55), (.38,.10,.34), metal)
    box("Cedar bench", (4.77, y, .71), (.48,1.59,.073), cedar)
    box("Cedar backrest", (4.56, y, .97), (.067,1.59,.29), cedar, .022)
for z in (2.45, 2.82):
    box("Painted sign backing", (5.885, 0, z), (.061, 4.69, .092), trim, .009)
box("Breakwater sign face", (5.927, 0, 2.635), (.088, 4.52, .39), paint, .018)
for side in (-1, 1):
    y = side*2.52
    beam("Menu board A-frame", (6.01, y-.27, .42), (5.86, y-.27, 1.25), .046, cedar)
    beam("Menu board A-frame", (6.01, y+.27, .42), (5.86, y+.27, 1.25), .046, cedar)
    beam("Menu board back leg", (5.63, y-.22, .42), (5.86, y-.22, 1.25), .046, cedar)
    beam("Menu board back leg", (5.63, y+.22, .42), (5.86, y+.22, 1.25), .046, cedar)
    box("Slate menu", (5.955, y, .86), (.044, .50, .68), chalk, .014, (0, -.17, 0))


oak = finish("Cafe oiled oak", "AF815D", .55)
oak_edge = finish("Cafe end grain", "7D5741", .65)
walnut = finish("Cafe warm walnut", "654235", .64)
linen = finish("Cafe linen lampshade", "D2AA70", .74)
linen["lamp"] = .19
opal = finish("Cafe opal diffuser", "F0D7AD", .39)
opal["lamp"] = 1.0
cable = finish("Cafe blackened steel", "3C3A34", .53, .45)
brass = finish("Cafe brushed brass", "A88A54", .33, .6)
enamel = finish("Cafe deep teal enamel", "416362", .38)
whiteware = finish("Cafe warm ceramic", "D7CBB5", .34)
espresso_mat = finish("Cafe espresso", "4A2D1F", .38)
plaster_in = finish("Cafe chalk limewash", "BEB6A4", .89)
dark_plaster = finish("Cafe shadowed limewash", "827B69", .89)
leather = finish("Cafe tobacco leather", "AA704A", .57)
cloth = finish("Cafe canvas and aprons", "666A58", .84)
plant_leaf = finish("Cafe bay leaves", "62734D", .75)
floor_finishes = [finish("Cafe floor tile " + str(index), color, .83) for index, color
                  in enumerate(("8E8175", "99887B", "9D9080", "86776D"))]
bar_tiles = [finish("Cafe handmade tile " + str(index), color, .72) for index, color
             in enumerate(("99A397", "A7ACA0", "ABB3A3", "8D9A90", "B5B7A6"))]


def cup(x, y, z, material, side=1):
    turn("Saucer", (x, y, z), ((.064, 0), (.077, .011), (.075, .017), (.052, .014)), material, 14)
    turn("Coffee cup", (x, y, z+.016), ((.037, 0), (.048, .031), (.050, .066),
        (.043, .067), (.041, .045), (.032, .038)), material, 14)
    turn("Coffee in cup", (x, y, z+.065), ((.041, 0), (.043, .004)), espresso_mat, 14)
    beam("Cup handle", (x, y+side*.047, z+.066), (x, y+side*.067, z+.056), .011, material)
    beam("Cup handle", (x, y+side*.067, z+.056), (x, y+side*.060, z+.038), .01, material)
    beam("Cup handle", (x, y+side*.060, z+.038), (x, y+side*.042, z+.035), .011, material)


def pendant(x, y, bottom, ceiling, wide, shade):
    box("Pendant cable", (x, y, (bottom+ceiling)*.5), (.018, .018, ceiling-bottom), cable, .002)
    turn("Spun pendant shade", (x, y, bottom), ((wide, 0), (wide, .025), (.67*wide, .105),
        (.38*wide, .165), (.11*wide, .173)), shade, 18)
    turn("Opal pendant diffuser", (x, y, bottom-.024), ((wide*.58, 0), (wide*.89, .024)), opal, 18)


def chair(x, y, yaw):
    def at(dx, dy, height):
        return (x+dx*cos(yaw)-dy*sin(yaw), y+dx*sin(yaw)+dy*cos(yaw), height)

    turn("Bentwood chair seat", (x, y, .993), ((.218, 0), (.228, .025), (.215, .053)), walnut)
    for side in (-1, 1):
        beam("Chair front leg", at(-.125, side*.136, 1.013), at(-.17, side*.17, .56), .037, walnut)
        beam("Chair rear leg", at(.136, side*.127, .55), at(.17, side*.146, 1.43), .037, walnut)
    box("Curved chair back rail", at(.176, 0, 1.442), (.064, .365, .126), oak_edge, .026, (0, 0, yaw))
    for offset in (-.083, 0., .083):
        beam("Chair back spindle", at(.119, offset, 1.036), at(.178, offset, 1.43), .019, walnut)


def cafe_plant(x, y, z):
    turn("Unglazed cachepot", (x, y, z), ((.069, 0), (.092, .146), (.098, .15),
        (.091, .17), (.079, .17), (.075, .147)), ceramic, 12)
    for index in range(7):
        angle = index * 2.39
        dx, dy = .13*cos(angle), .13*sin(angle)
        height = z + .25 + DETAIL.uniform(-.07, .09)
        beam("Plant stem", (x, y, z+.15), (x+dx, y+dy, height), .008, plant_leaf)
        box("Waxed bay leaf", (x+dx, y+dy, height), (.102, .044, .014),
            plant_leaf, .005, (0, DETAIL.uniform(-.7, .7), angle))


def frame_print(x, y, z, width, height, picture):
    box("Framed shoreline print", (x, y, z), (.045, width, height), oak_edge, .007)
    box("Ivory print mat", (x+.025, y, z), (.012, width-.046, height-.046), whiteware, .004)
    box("Print ink", (x+.031, y, z+.03), (.008, width*.71, height*.52), picture, .002)
    for index in range(3):
        box("Print wave line", (x+.037, y+.012*index, z+height*(index*.067-.06)),
            (.005, width*(.60-index*.105), .010), whiteware, .001, (radians(4), 0, 0))


def main_room():
    box("Dining rear wall", (-.02, -3.44, 1.96), (.18, 6.93, 2.88), plaster_in)
    box("Bar rear wall", (-.56, 3.48, 1.96), (.22, 6.85, 2.88), dark_plaster)
    box("Muted rear doorway", (.09, 0, 1.55), (.24, 1.55, 2.07), walnut)
    box("Cafe ceiling", (1.57, 0, 3.38), (4.77, 13.83, .15), dark_plaster)
    for x in (.46, 1.84, 3.20):
        box("Ceiling joist", (x, 0, 3.25), (.11, 13.68, .16), oak_edge)
    for x in (.25, 1.07, 1.89, 2.71, 3.53):
        for index in range(22):
            box("Worn cafe floor tile", (x, (index-10.5)*.62, .551), (.815, .615, .053),
                DETAIL.choice(floor_finishes), 0.0)
    for y, span in ((-4.98, 2.74), (-2.18, 1.71), (2.18, 1.71), (4.98, 2.74)):
        box("Interior oak window ledge", (3.775, y, .906), (.30, span-.16, .052), oak, .009)
    box("Dining wainscot", (.095, -3.82, .92), (.117, 5.72, .766), enamel)
    box("Wainscot cap", (.183, -3.82, 1.318), (.111, 5.72, .072), oak)
    for index in range(16):
        box("Wainscot stile", (.162, -6.5+index*.36, .95), (.039, .026, .69), oak_edge, .004)
    for y, width, height in ((-6.04, .57, .62), (-4.61, .45, .60), (-3.78, .67, .51), (-2.24, .59, .55)):
        frame_print(.09, y, 2.05 if y < -5 else 2.22, width, height, enamel)

    for index, y in enumerate((-5.64, -3.98, -2.15)):
        box("Banquette plinth", (.62, y, .777), (.63, 1.33, .427), oak_edge)
        box("Banquette cushion", (.67, y, 1.055), (.67, 1.30, .167), leather, .055)
        box("Banquette back cushion", (.36, y, 1.354), (.22, 1.30, .59),
            leather, .053, (0, radians(-8), 0))
        for offset in (-.42, -.14, .14, .42):
            box("Banquette stitched channel", (.473, y+offset, 1.355), (.022, .011, .445),
                oak_edge, .003, (0, radians(-8), 0))
        table_x = 1.94 if index == 1 else 2.42
        turn("Bistro tabletop", (table_x, y, 1.285), ((.385, 0), (.400, .021),
            (.397, .054), (.381, .064)), oak, 22)
        turn("Cast table pedestal", (table_x, y, .58), ((.255, 0), (.25, .032),
            (.059, .075), (.047, .684), (.082, .71)), cable)
        chair(table_x+.64, y+.09, radians(12-20*index))
        cup(table_x+.065, y-.09, 1.35, whiteware)
        cup(table_x-.218, y+.132, 1.35, enamel, -1)
        if index == 1:
            cafe_plant(table_x-.02, y+.20, 1.35)
        else:
            box("Folded paper and receipt", (table_x+.095, y+.20, 1.358), (.185, .12, .013),
                whiteware, .002, (0, 0, radians(-16+21*index)))
    pendant(2.48, -5.57, 2.66, 3.30, .24, linen)
    pendant(1.92, -3.91, 2.76, 3.30, .19, enamel)
    pendant(2.39, -2.17, 2.58, 3.30, .21, linen)
    cafe_plant(3.75, -5.98, .934)

    box("Service counter carcass", (2.12, 4.12, .994), (.91, 4.85, .82), walnut)
    box("Counter toe kick", (2.21, 4.12, .633), (.81, 4.89, .13), cable)
    for index in range(29):
        box("Counter painted slat", (2.593, 1.78+index*.167, 1.03), (.074, .152, .636), enamel, .008)
    box("Counter brass foot", (2.642, 4.12, .728), (.039, 4.817, .043), brass, .007)
    box("Solid oak counter top", (2.16, 4.12, 1.43), (1.13, 4.98, .132), oak, .024)
    box("Counter oak edge", (2.735, 4.12, 1.425), (.057, 4.94, .067), oak_edge, .011)
    for row in range(6):
        for col in range(19):
            box("Hand glazed backsplash tile", (-.419, 1.53+col*.269+(row % 2)*.048, 1.465+row*.143),
                (.054, .261, .135), DETAIL.choice(bar_tiles), 0.0)
    box("Rear worktop", (.05, 4.09, 1.41), (.88, 5.16, .116), oak_edge)
    for level in (2.119, 2.58):
        box("Retail oak shelf", (-.12, 4.21, level), (.62, 4.65, .07), oak, .009)
        box("Brass shelf edge", (.197, 4.21, level+.002), (.031, 4.65, .037), brass, .005)
        for index in range(10):
            y = 2.16+index*.442
            if level < 2.2 and index % 3 == 0:
                cup(.055, y, level+.036, whiteware)
                cup(-.142, y+.107, level+.036, enamel)
            else:
                bag = DETAIL.choice((whiteware, linen, cloth, oak))
                box("Bag of house roast", (.01, y, level+.163), (.177, .211, .263), bag, .021)
                box("Paper roast label", (.105, y, level+.167), (.016, .121, .091), whiteware, .004)
    box("Back bar menu board", (-.307, 1.15, 2.662), (.088, 1.49, .76), walnut, .017)
    box("Painted bar slate", (-.248, 1.15, 2.662), (.035, 1.41, .682), chalk, .008)
    for column in (0.82, 1.40):
        for index in range(5):
            box("Hand lettered menu line", (-.225, column, 2.886-index*.093),
                (.009, .26+DETAIL.uniform(-.09, .12), .017 if index else .026), whiteware, .002)

    box("Espresso machine base", (2.07, 2.64, 1.532), (.67, 1.15, .072), cable)
    box("Espresso machine body", (2.036, 2.64, 1.795), (.63, 1.10, .46), enamel, .05)
    box("Brushed control fascia", (2.365, 2.64, 1.868), (.054, 1.06, .154), brass, .018)
    box("Espresso machine drip tray", (2.439, 2.64, 1.579), (.235, 1.07, .050), cable, .013)
    for y in (2.41, 2.91):
        turn("Steam group", (2.39, y, 1.737), ((.057, 0), (.082, .041), (.077, .067)), brass)
        beam("Portafilter handle", (2.39, y, 1.758), (2.55, y+.035, 1.722), .025, walnut)
        cup(2.441, y, 1.605, whiteware)
        cup(1.99, y, 2.026, whiteware, -1)
    turn("Grinder motor", (2.19, 3.45, 1.5), ((.138, 0), (.142, .31)), cable)
    turn("Bean hopper full of roast", (2.19, 3.45, 1.797),
        ((.084, 0), (.151, .163), (.145, .177)), espresso_mat)
    turn("Hopper lid", (2.19, 3.45, 1.971), ((.154, 0), (.147, .025)), brass)

    for y in (4.34, 5.72):
        for x in (1.904, 2.609):
            box("Pastry case corner", (x, y, 1.798), (.027, .027, .608), brass, .004)
        box("Pastry case side rail", (2.259, y, 2.092), (.728, .033, .035), brass, .004)
    for x in (1.904, 2.609):
        box("Pastry case top rail", (x, 5.03, 2.092), (.033, 1.407, .039), brass, .005)
    for level in (1.519, 1.768):
        slab_width = .66 if level < 1.6 else .53
        box("Pastry tray", (2.27, 5.03, level), (slab_width, 1.36, .024), oak_edge, .008)
        for index in range(5):
            for row in (1.0, -1.0):
                bun = DETAIL.choice((oak, leather, linen))
                turn("Pastry", (2.27+row*.132, 4.49+index*.241, level+.014),
                    ((.067, 0), (.088, .033), (.077, .066), (.042, .088)), bun, 10)
    cup(2.53, 6.18, 1.499, enamel)
    cafe_plant(2.24, 6.36, 1.496)
    pendant(2.16, 2.64, 2.67, 3.32, .207, enamel)
    pendant(2.40, 5.04, 2.61, 3.32, .236, linen)


def upper_room():
    box("Upstairs low ceiling", (2.18, .12, 5.344), (1.67, 7.60, .065), dark_plaster)
    box("Upstairs window floor", (2.12, .12, 4.418), (1.73, 7.52, .132), walnut)
    box("Upstairs rear wall", (1.24, .12, 4.872), (.157, 7.53, .935), dark_plaster)
    for y in (-1.21, 1.45):
        box("Upstairs room partition", (2.028, y, 4.888), (1.62, .131, .914), walnut)
    frame_print(1.326, -2.13, 4.993, .61, .482, cloth)
    pendant(2.14, -2.52, 4.94, 5.31, .161, linen)
    box("Upstairs desk", (2.03, .18, 4.65), (.62, 1.39, .082), oak)
    box("Desk lamp base", (2.27, .31, 4.71), (.166, .177, .039), brass)
    beam("Reading lamp arm", (2.25, .31, 4.73), (2.17, .31, 4.973), .021, brass)
    turn("Reading lamp shade", (2.17, .31, 4.967), ((.143, 0), (.093, .103), (.04, .125)), enamel)
    turn("Reading lamp diffuser", (2.17, .31, 4.948), ((.099, 0), (.126, .019)), opal)
    for y in (-.29, -.10, .08):
        box("Closed upstairs book", (2.06, y, 4.718), (.272, .146, .041), cloth, .006)
    for index in range(8):
        box("Half closed attic blind", (2.741, 2.48, 4.913+index*.045), (.068, 1.19, .035), oak_edge,
            .004, (0, .37, 0))


def build_room(name, populate):
    shell = set(bpy.context.scene.objects)
    populate()
    pieces = [piece for piece in bpy.context.scene.objects if piece not in shell]
    room = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(room)
    for piece in pieces:
        for collection in list(piece.users_collection):
            collection.objects.unlink(piece)
        room.objects.link(piece)
    return pieces


def merge(pieces, name):
    bpy.ops.object.select_all(action="DESELECT")
    for piece in pieces:
        piece.select_set(True)
    result = pieces[0]
    bpy.context.view_layer.objects.active = result
    if len(pieces) > 1:
        bpy.ops.object.join()
    result.name = name
    return result


def room_occlusion(pieces):
    vertices = []
    faces = []
    for piece in pieces:
        offset = len(vertices)
        vertices.extend(piece.matrix_world @ vertex.co for vertex in piece.data.vertices)
        faces.extend([index + offset for index in polygon.vertices] for polygon in piece.data.polygons)
    return BVHTree.FromPolygons(vertices, faces)


AO_DIRECTIONS = [(cos(step*tau/6), sin(step*tau/6)) for step in range(6)]
UP = Vector((0, 0, 1))
RIGHT = Vector((1, 0, 0))


def ambient_access(tree, position, normal):
    radius = .52
    origin = position + normal * .016
    tangent = normal.cross(UP if abs(normal.z) < .90 else RIGHT).normalized()
    bitangent = normal.cross(tangent)
    blocked = 0.0
    for along, across in AO_DIRECTIONS:
        ray = normal*.67 + tangent*(along*.743) + bitangent*(across*.743)
        _, _, _, distance = tree.ray_cast(origin, ray, radius)
        if distance is not None:
            blocked += 1.0 - distance / radius
    return 1.0 - blocked / len(AO_DIRECTIONS)


def pack_room(pieces, legacy_name):
    """Pack the room's finish, contact shading, and lamp mask under the corridor's material name."""
    tree = room_occlusion(pieces)
    merged_finish = finish(legacy_name, "FFFFFF", .72)
    merged_finish.use_backface_culling = True
    for piece in pieces:
        mesh = piece.data
        surface = mesh.materials[0]
        lamp = surface.get("lamp", 0.0)
        colors = mesh.color_attributes.new(name="Room finish", type="FLOAT_COLOR", domain="POINT")
        for vertex in colors.data:
            vertex.color = surface.diffuse_color
        channels = mesh.uv_layers.new(name="Room channels")
        positions = [piece.matrix_world @ vertex.co for vertex in mesh.vertices]
        basis = piece.matrix_world.to_3x3()
        access = [ambient_access(tree, position, (basis @ vertex.normal).normalized())
                  for position, vertex in zip(positions, mesh.vertices)]
        for loop in mesh.loops:
            position = positions[loop.vertex_index]
            channels.data[loop.index].uv = (.08 + access[loop.vertex_index]*.80 + position.y*.002,
                1.0 - (.025 + lamp*.90 + position.z*.002))
        mesh.materials[0] = merged_finish
    room = merge(pieces, legacy_name)
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    return room


dining = build_room("Breakwater - dining and service", main_room)
upstairs = build_room("Breakwater - upstairs", upper_room)
source = OUT / "blender_source"
source.mkdir(parents=True, exist_ok=True)
bpy.context.preferences.filepaths.save_version = 0
bpy.ops.wm.save_as_mainfile(filepath=str(source / "breakwater_coffee.blend"))
main_mesh = pack_room(dining, "Recessed cafe glass")
upper_mesh = pack_room(upstairs, "Upper cafe glass")
for material in bpy.data.materials:
    pieces = [obj for obj in bpy.context.scene.objects if obj.type == "MESH" and obj.data.materials
              and obj.data.materials[0] == material and obj not in (main_mesh, upper_mesh)]
    if pieces:
        merge(pieces, material.name)
bpy.ops.export_scene.gltf(filepath=str(OUT / "breakwater_coffee.glb"),
                          export_format="GLB", export_apply=True, export_vertex_color="ACTIVE")
