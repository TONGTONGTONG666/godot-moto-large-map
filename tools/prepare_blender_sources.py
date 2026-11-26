import bpy,pathlib,math
root=pathlib.Path(r'D:/chatgpt_L/godot-moto-input-lab')
source=root/'assets/models/blender_source';source.mkdir(exist_ok=True);(source/'.gdignore').write_text('')
for kind in ['street','sport','adv','dirt']:
 bpy.ops.wm.read_factory_settings(use_empty=True)
 bpy.ops.import_scene.gltf(filepath=str(root/'assets/models'/(kind+'_ride.glb')))
 for obj in bpy.context.scene.objects:
  if obj.type!='MESH':continue
  # Recalculate bounded, angle-weighted corner normals on imported hard surfaces.
  for mat in obj.data.materials:
   if not mat or not mat.use_nodes:continue
   bsdf=next((n for n in mat.node_tree.nodes if n.type=='BSDF_PRINCIPLED'),None)
   if not bsdf:continue
   if any(s in mat.name.lower() for s in ['paint','tank']):
    bsdf.inputs['Roughness'].default_value=.28
    bsdf.inputs['Metallic'].default_value=.42
    bsdf.inputs['Coat Weight'].default_value=.35
    bsdf.inputs['Coat Roughness'].default_value=.2
 bpy.context.scene['source_credit']='Innerscene CC0 1.0; see companion source JSON. Wheel/steering grouping by Coast Ride.'
 bpy.context.scene.unit_settings.system='METRIC'
 bpy.ops.wm.save_as_mainfile(filepath=str(source/(kind+'.blend')))
 print('BLENDER_SOURCE_READY',kind,flush=True)
