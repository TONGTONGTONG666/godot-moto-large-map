"""Generate the four East Cape motorcycles from the project's CC0 component meshes.

Run with Blender: blender -b -t 8 -P tools/build_east_bikes.py
"""
import math
import sys
from pathlib import Path

import bpy

sys.path.insert(0, str(Path(__file__).resolve().parent))
from build_street_650 import MODELS, color, material, use, bevel, cylinder, loft, solid, tube


def load_bike(base):
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=str(MODELS / f"{base}_ride.glb"))
    objects = set(bpy.data.objects) - before
    pivots = {obj.name.split(".")[0]: obj for obj in objects if obj.type == "EMPTY"}
    return pivots, objects


def paint(objects, swatches):
    for obj in objects:
        if obj.type != "MESH":
            continue
        for slot in obj.material_slots:
            mat = slot.material
            for keyword, rgb in swatches.items():
                if keyword in mat.name:
                    value = (*color(rgb), 1.0)
                    mat.diffuse_color = value
                    shader = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
                    for link in list(shader.inputs["Base Color"].links):
                        mat.node_tree.links.remove(link)
                    shader.inputs["Base Color"].default_value = value
                    if keyword in {"metallic blue", "teal enamel", "blue outdoor", "red outdoor"}:
                        shader.inputs["Metallic"].default_value = .35
                        shader.inputs["Roughness"].default_value = .28
                        shader.inputs["Coat Weight"].default_value = .32


def box(name, at, size, mat, parent, radius=.012):
    bpy.ops.mesh.primitive_cube_add(size=1, location=at)
    obj = bpy.context.object
    obj.name = name
    obj.dimensions = size
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bevel(obj, radius)
    return use(obj, mat, parent)


def reshape(pivots, objects, length, height, width):
    # Stretch the chassis and lower the rider triangle without distorting wheel radius.
    bpy.context.view_layer.update()
    wheels = [pivots["FrontWheel"], pivots["RearWheel"]]
    centers = {wheel: wheel.matrix_world.translation.copy() for wheel in wheels}
    meshes = [obj for obj in objects if obj.type == "MESH"]
    original = {obj: obj.matrix_world.copy() for obj in meshes}
    names = ["Steering", "FrontWheel", "RearWheel", "SteeringAxis", "GripLeft", "GripRight"]
    poses = {name: pivots[name].matrix_world.copy() for name in names}
    for name in names:
        pose = poses[name]
        center = pose.translation
        center.y *= length
        if name not in {"FrontWheel", "RearWheel"}:
            center.x *= width
            center.z = .315 + (center.z - .315) * height
        pose.translation = center
        pivots[name].matrix_world = pose
        bpy.context.view_layer.update()
    wheel_parts = {part: wheel for wheel in wheels for part in wheel.children_recursive}
    for obj in meshes:
        if obj.name.startswith("fender_"):
            wheel_parts[obj] = pivots["FrontWheel"]
    for obj in meshes:
        wheel = wheel_parts.get(obj)
        inverse = obj.matrix_world.inverted()
        for vertex in obj.data.vertices:
            point = original[obj] @ vertex.co
            if wheel is not None:
                point.y += centers[wheel].y * (length-1)
            else:
                point.x *= width
                point.y *= length
                point.z = .315 + (point.z-.315)*height
            vertex.co = inverse @ point
        obj.data.update()

def remove_donor_parts(objects, prefix):
    for obj in list(objects):
        if obj.name.startswith(prefix):
            objects.remove(obj)
            bpy.data.objects.remove(obj, do_unlink=True)


def round_lamp(y, z, radius, fork, parent, dark, lamp, trim):
    cylinder("Headlight housing", (0, y+.035, z), radius+.01, .077, dark, parent, (0, -1, 0))
    cylinder("Machined lamp surround", (0, y-.012, z), radius, .022, trim, parent, (0, -1, 0))
    cylinder("Round LED lens", (0, y-.026, z), radius*.84, .009, lamp, parent, (0, -1, 0))
    box("LED divider", (0, y-.032, z), (radius*1.60, .009, .017), dark, parent, .003)
    for side in [-1, 1]:
        tube("Headlight mounting stay", [(side*fork[0],fork[1],fork[2]),
             (side*radius*.85,y+.100,z-.018),(side*radius,y+.040,z)],
             .012, dark, parent, True)
        cylinder("Headlight mount bolt", (side*(radius+.003),y+.039,z),
                 .012, .015, trim, parent, (1, 0, 0), 16)


def city(pivots, objects):
    reshape(pivots, objects, .952, .96, .94)
    remove_donor_parts(objects, "lamp_")
    paint(objects, {"metallic blue":"287a73", "Trellis frame":"434c50", "Gold anodised":"aa9684"})
    body, steering = pivots["Body"], pivots["Steering"]
    ocean = material("Deep teal enamel", "287f78", .30, .22, .35)
    dark = material("Graphite polymer", "21282b", .12, .37)
    brass = material("Champagne trim", "cba877", .79, .30)
    lamp = material("Pearl running lamp", "dbe9d0", .0, .20, glow=.4)
    round_lamp(-.602, .886, .097, (.102,-.430,.851), steering, dark, lamp, brass)
    loft("Short rear cowl", [( .32,.11,.79,.885),(.54,.166,.79,.903),(.76,.126,.81,.91),(.85,.055,.82,.882)], ocean, body)
    for side in [-1, 1]:
        solid("Brushed side badge", [(side*.173,.24,.73),(side*.190,.44,.74),
              (side*.155,.50,.82),(side*.162,.23,.80)], (side*.006,0,0), brass, body, .003)
        tube("Tank shoulder pinstripe", [(side*.13,-.40,.931),(side*.172,-.18,.976),
             (side*.125,.123,.963)], .0035, brass, body, True)


def touring(pivots, objects):
    remove_donor_parts(objects, "screen_")
    paint(objects, {"teal enamel":"233b5c", "red outdoor":"b8b09b"})
    body, steering = pivots["Body"], pivots["Steering"]
    blue = material("Moonlight blue enamel", "304f72", .29, .26, .35)
    dark = material("Case corner armor", "252b35", .07, .40)
    alloy = material("Satin carrier", "909eaa", .79, .33)
    light = material("Auxiliary running lamps", "edecce", 0, .25, glow=.55)
    screen = material("Smoke wind deflector", "293E50", 0.0, .18)
    screen.surface_render_method = "BLENDED"
    shader = next(node for node in screen.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    shader.inputs["Alpha"].default_value = .38
    rows = [(1.10,.216,-.556),(1.20,.210,-.549),(1.34,.185,-.493),(1.43,.152,-.446)]
    vertices = []
    for height, width, y in rows:
        for step in range(13):
            cross = step / 6 - 1
            vertices.append((cross*width, y+cross*cross*.075, height-cross*cross*.029))
    faces = [(row*13+i,row*13+i+1,(row+1)*13+i+1,(row+1)*13+i)
             for row in range(len(rows)-1) for i in range(12)]
    mesh = bpy.data.meshes.new("Curved touring screen")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    visor = bpy.data.objects.new(mesh.name, mesh)
    bpy.context.collection.objects.link(visor)
    for face in mesh.polygons:
        face.use_smooth = True
    modifier = visor.modifiers.new("Screen edge thickness", "SOLIDIFY")
    modifier.thickness = .006
    use(visor, screen, body)
    loft("Rear trunk", [(.45,.20,1.03,1.23),(.57,.268,1.02,1.254),
          (.89,.273,1.02,1.246),(1.02,.19,1.042,1.214)], blue, body)
    box("Trunk backrest", (0,.497,1.148), (.31,.12,.154), dark, body, .033)
    for side in [-1, 1]:
        x = side*.355
        box("Touring pannier", (x,.650,.752), (.248,.655,.374), blue, body, .065)
        box("Pannier armor", (x+side*.112,.650,.721), (.045,.588,.132), dark, body, .019)
        box("Anodized latch", (x+side*.105,.650,.895), (.057,.144,.065), alloy, body, .01)
        tube("Luggage rack", [(side*.18,.32,.71),(side*.30,.47,.54),(side*.32,.90,.57),
             (side*.21,1.03,.77)], .016, alloy, body, True)
        tube("Screen mount", [(side*.098,-.521,1.045),(side*.151,-.530,1.125),
             (side*.149,-.501,1.228)], .009, dark, body, True)
        tube("Auxiliary lamp mount", [(side*.078,-.586,.845),(side*.186,-.595,.817),
             (side*.285,-.615,.767)], .015, dark, steering, True)
        cylinder("Fog lamp housing", (side*.285,-.640,.77), .043,.075,dark,steering,(0,-1,0))
        cylinder("Fog lamp lens", (side*.285,-.682,.77), .033,.011,light,steering,(0,-1,0))


def motard(pivots, objects):
    # Derive a supermoto from the dirt chassis with smooth road wheel assemblies.
    donor, added = load_bike("street")
    preserve = set()
    for name in ["FrontWheel", "RearWheel"]:
        receiver = pivots[name]
        for obj in list(receiver.children):
            objects.discard(obj)
            bpy.data.objects.remove(obj, do_unlink=True)
        for obj in list(donor[name].children):
            local = obj.matrix_basis.copy()
            obj.parent = receiver
            obj.matrix_basis = local
            preserve.add(obj)
    for obj in added-preserve:
        bpy.data.objects.remove(obj, do_unlink=True)
    remove_donor_parts(objects, "fender_")
    pivots["Motorcycle"].location.z -= .035
    bpy.context.view_layer.update()
    paint(objects, {"blue outdoor":"733d9b", "warm white":"e7e2d2", "red outdoor":"a0b83f"})
    body, steering = pivots["Body"], pivots["Steering"]
    purple = material("Ultraviolet graphics", "7c4e9c", .2, .34, .25)
    lime = material("Chartreuse markings", "cfdd72", .05, .34)
    dark = material("Matte skid plate", "292b31", .27, .42)
    for side in [-1, 1]:
        solid("Motard side panel", [(side*.17,-.24,.81),(side*.207,.10,.727),
              (side*.151,.31,.783),(side*.14,.33,.899),(side*.18,.047,.970)],
              (side*.014,0,0), purple, body, .006)
        solid("Side panel stripe", [(side*.191,-.154,.845),(side*.220,.095,.772),
               (side*.163,.258,.826),(side*.168,.191,.836),(side*.198,.046,.819)],
               (side*.005,0,0), lime, body, .001)
        tube("Hand guard", [(side*.285,-.362,1.158),(side*.310,-.460,1.143),
             (side*.426,-.464,1.143),(side*.469,-.410,1.152),
             (side*.413,-.349,1.163)], .015, dark, steering, True)
        tube("Front fender stay", [(side*.07,-.616,.560),(side*.085,-.65,.622),
             (side*.074,-.719,.655)], .009, dark, steering, True)
    loft("Pavement front fender", [(-.988,.048,.56,.593),(-.864,.076,.626,.652),
          (-.733,.083,.650,.677),(-.607,.080,.644,.666),(-.484,.050,.599,.622)],
         purple, steering)


def cruiser(pivots, objects):
    reshape(pivots, objects, 1.115, .79, 1.07)
    remove_donor_parts(objects, "lamp_")
    paint(objects, {"metallic blue":"722e39", "Trellis frame":"2b2d31", "Gold anodised":"a88c61"})
    body, steering = pivots["Body"], pivots["Steering"]
    red = material("Black cherry enamel", "722e39", .36, .25, .44)
    leather = material("Cognac saddle", "815742", .0, .62)
    dark = material("Black oxide", "26282c", .46, .43)
    trim = material("Turned stainless", "a6aeb0", .92, .26)
    glass = material("Warm main beam", "fff1d5", .02, .20, glow=.55)
    round_lamp(-.651, .793, .109, (.112,-.489,.760), steering, dark, glass, trim)
    loft("Low touring saddle", [(.04,.088,.706,.805),(.16,.201,.703,.783),(.38,.205,.676,.763),
          (.55,.155,.712,.813),(.69,.087,.751,.803)], leather, body)
    loft("Full rear mudguard", [(.48,.109,.592,.698),(.647,.138,.585,.724),
          (.861,.135,.565,.683),(1.01,.111,.497,.588),(1.081,.078,.434,.497)], red, body)
    for side in [-1, 1]:
        box("Rubber footboard", (side*.275,-.22,.291), (.13,.258,.033), dark, body)
        tube("Rear fender support", [(side*.140,.55,.651),(side*.145,.81,.626),
             (side*.123,.994,.531)], .011, trim, body, True)
    for z in [.256, .354]:
        tube("Slash cut exhaust", [(.18,-.182,.371),(.239,.065,z),(.260,.802,z),
             (.245,1.033,z)], .043, trim, body, True)
        cylinder("Exhaust outlet", (.245,1.038,z), .032,.008,dark,body,(0,1,0))


def export(name, base, build):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    pivots, objects = load_bike(base)
    build(pivots, objects)
    bpy.ops.wm.save_as_mainfile(filepath=str(MODELS / "blender_source" / f"{name}.blend"))
    for pivot in pivots.values():
        groups = {}
        for part in pivot.children:
            if part.type in {"MESH", "CURVE"} and len(part.data.materials) == 1:
                groups.setdefault(part.data.materials[0], []).append(part)
        for parts in groups.values():
            if len(parts) == 1 and parts[0].type == "MESH":
                continue
            bpy.ops.object.select_all(action="DESELECT")
            for part in parts:
                part.select_set(True)
            bpy.context.view_layer.objects.active = parts[0]
            bpy.ops.object.convert(target="MESH")
            if len(bpy.context.selected_objects) > 1:
                bpy.ops.object.join()
    bpy.ops.export_scene.gltf(filepath=str(MODELS / f"{name}_ride.glb"),
                             export_format="GLB", export_yup=True, export_apply=True)


if __name__ == "__main__":
    for identifier, source, build in [
        ("city", "street", city), ("touring", "adv", touring),
        ("motard", "dirt", motard), ("cruiser", "street", cruiser),
    ]:
        export(identifier, source, build)
