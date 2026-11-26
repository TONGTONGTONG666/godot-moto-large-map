import bpy
from mathutils import Vector, Matrix
from math import pi
from pathlib import Path
root=Path(r'D:\chatgpt_L\godot-moto-large-map')
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(root/'assets/scenery/modular_urban_apartments_facade/modular_urban_apartments_facade.gltf'))
sources={o.name:o for o in bpy.data.objects}
wall=sources['wall_window_centered_large_01']
window=sources['window_centered_large_01']
for o in bpy.context.selected_objects: o.select_set(False)
created=[]
def part(src,delta,angle=0):
 ob=src.copy(); ob.data=src.data.copy(); bpy.context.collection.objects.link(ob); ob.matrix_world=Matrix.Rotation(angle,4,"Z") @ Matrix.Translation(Vector(delta)) @ src.matrix_world; created.append(ob)
def cube(name,loc,scale,color):
 bpy.ops.mesh.primitive_cube_add(size=1,location=loc); ob=bpy.context.object; ob.name=name; ob.scale=scale; bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
 mat=bpy.data.materials.get(name) or bpy.data.materials.new(name); mat.diffuse_color=(*color,1); mat.roughness=.85; ob.data.materials.append(mat); created.append(ob)
# 3 bays per storey, 3m tall each; leave the detailed original facade visible.
for floor in range(3):
 for bay in range(3):
  shift=(bay*3-8-4.5,-5,floor*3-4)
  for angle in [0,pi/2,pi,3*pi/2]:
   part(wall,shift,angle); part(window,shift,angle)
cube('side and rear walls',(0,.2,4.5),(9.1,9.5,9),(.56,.52,.46))
cube('roof cap',(0,0,9.12),(9.5,10.5,.3),(.24,.23,.21))
cube('roof parapet',(0,4.9,9.55),(9.5,.25,.65),(.49,.47,.43))
cube('entry canopy',(0,-5.5,3.05),(9.3,1.1,.16),(.19,.21,.22))
# A dark shopfront gives the ground floor a distinct street-facing use.
cube('shop glazing',(0,-5.06,1.35),(4.4,.06,2.45),(.08,.12,.13))
cube('shop door',(0,-5.11,1.12),(.95,.08,2.2),(.24,.21,.17))
for obj in list(bpy.data.objects):
 if obj not in created: bpy.data.objects.remove(obj,do_unlink=True)
bpy.ops.object.select_all(action='SELECT'); bpy.context.view_layer.objects.active=created[0]; bpy.ops.object.join()
out=root/'assets/coast/city_apartment.glb'
bpy.ops.export_scene.gltf(filepath=str(out),export_format='GLB')
print('CITY_MODEL',out)
