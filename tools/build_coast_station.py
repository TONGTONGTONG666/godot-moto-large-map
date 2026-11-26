"""Editable, metre-scale coastal rest stop. Original generated geometry, no brand assets."""
import bpy, bmesh, math, pathlib, random
from mathutils import Vector
root=pathlib.Path('D:/chatgpt_L/godot-moto-input-lab')
out=root/'assets/coast'
bpy.ops.wm.read_factory_settings(use_empty=True)
random.seed(37)
def material(name,color,rough=.7,metal=0):
 m=bpy.data.materials.new(name);m.diffuse_color=(*color,1);m.use_nodes=True
 p=m.node_tree.nodes.get('Principled BSDF');p.inputs['Base Color'].default_value=(*color,1);p.inputs['Roughness'].default_value=rough;p.inputs['Metallic'].default_value=metal
 return m
plaster=material('Warm lime plaster',(.67,.63,.52));stone=material('Limestone foundation',(.32,.34,.31));wood=material('Oiled cedar',(.18,.105,.055));metal=material('Bronze frames',(.075,.08,.07),.3,.65);glass=material('Smoky blue glass',(.07,.15,.17),.13,.35)
tiles=[material('Terracotta %02d'%i,(.29+i*.017,.11+i*.008,.065+i*.006),.85) for i in range(5)]
mesh_cache={}
def box(name,loc,size,mat,bevel=.035):
 key=(tuple(size),mat.name,bevel)
 if key not in mesh_cache:
  bm=bmesh.new();bmesh.ops.create_cube(bm,size=1)
  for v in bm.verts:
   for j in range(3):v.co[j]*=size[j]
  if bevel:bmesh.ops.bevel(bm,geom=list(bm.edges),offset=min(bevel,min(size)*.3),segments=2,affect='EDGES')
  mesh=bpy.data.meshes.new(name);bm.to_mesh(mesh);bm.free();mesh.materials.append(mat);mesh_cache[key]=mesh
 o=bpy.data.objects.new(name,mesh_cache[key]);bpy.context.collection.objects.link(o);o.location=loc
 return o
box('Plinth',(0,0,.0),(8.5,14.5,.4),stone,.06)
box('Rear plaster wall',(-3.85,0,1.8),(.3,14,3.6),plaster)
for y in [-6.85,6.85]:box('Gable wall',(0,y,1.8),(8,.3,3.6),plaster)
box('Low front sill',(3.85,0,.5),(.3,14,.75),plaster)
box('Front lintel',(3.85,0,3.3),(.3,14,.6),plaster)
for y in [-6.6,-3.3,0,3.3,6.6]:
 box('Masonry pier',(3.85,y,1.9),(.4,.3,2.8),plaster)
for y in [-5,-1.65,1.65,5]:
 box('Recessed glazing',(3.69,y,1.85),(.04,2.95,2.0),glass,.015)
 for yy in [y-1.5,y,y+1.5]:box('Window mullion',(3.79,yy,1.85),(.08,.055,2.15),metal,.009)
 for z in [.82,1.85,2.88]:box('Window transom',(3.79,y,z),(.08,3.05,.05),metal,.008)
box('Cedar deck',(5.05,0,.13),(2.1,15,.18),wood)
for y in [-6,-2,2,6]:
 box('Veranda column',(5.6,y,1.72),(.14,.14,3.2),wood,.02)
box('Veranda front beam',(5.6,0,3.3),(.2,15,.2),wood)
for y in range(-7,8):
 beam=box('Roof rafter',(0,y,3.65),(10,.14,.19),wood,.02)
for side in [-1,1]:
 roof=box('Roof deck',(side*2.45,0,4.14),(5.5,16,.15),wood,.02);roof.rotation_euler.y=side*math.atan(.24)
 for row in range(19):
  x=side*(.12+row*.275)
  for col in range(38):
   y=-7.8+col*.42+(row%2)*.06
   z=4.8-abs(x)*.24
   tile=box('Overlapping roof tile',(x,y,z),(.32,.445,.055),random.choice(tiles),.025)
   tile.rotation_euler.y=side*math.atan(.24)
for y in range(-7,8):
 box('Roof ridge cap',(0,y,4.84),(.26,1.05,.16),tiles[2],.06)
box('Stone chimney',(-2,3,4.8),(.7,.7,2),stone)
box('Chimney cap',(-2,3,5.83),(.9,.9,.12),plaster)
for y in [-4,4]:
 box('Bench seat',(5,y,.65),(.5,2,.1),wood)
 for yy in [y-.75,y+.75]:box('Bench foot',(5,yy,.35),(.32,.1,.6),metal,.02)
# Join by material: bevels remain in the source, few draw calls in the game.
for mat in list(bpy.data.materials):
 objs=[o for o in bpy.context.scene.objects if o.type=='MESH' and o.data.materials and o.data.materials[0]==mat]
 if not objs:continue
 bpy.ops.object.select_all(action='DESELECT')
 for o in objs:o.select_set(True)
 bpy.context.view_layer.objects.active=objs[0];bpy.ops.object.join();objs[0].name=mat.name
source=out/'blender_source';source.mkdir(exist_ok=True);(source/'.gdignore').touch()
bpy.ops.wm.save_as_mainfile(filepath=str(source/'rest_station.blend'))
bpy.ops.export_scene.gltf(filepath=str(out/'rest_station.glb'),export_format='GLB',export_apply=True)
print('STATION_EXPORTED',flush=True)
