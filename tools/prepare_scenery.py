import bpy,bmesh,pathlib,sys
root=pathlib.Path(r'D:/chatgpt_L/godot-moto-input-lab');dest=root/'assets/environment';dest.mkdir(exist_ok=True)
assets=sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else ['coast_rocks_01','shrub_01']
for asset in assets:
 bpy.ops.wm.read_factory_settings(use_empty=True)
 bpy.ops.import_scene.gltf(filepath=str(root/'assets/scenery'/asset/(asset+'.gltf')))
 for o in bpy.context.scene.objects:
  if o.type!='MESH':continue
  # glTF splits vertices along UV seams. Decimating that disconnected triangle
  # soup deletes islands and makes rocks/trees look like a point cloud.
  bm=bmesh.new();bm.from_mesh(o.data)
  bmesh.ops.remove_doubles(bm,verts=list(bm.verts),dist=0.00001)
  bm.to_mesh(o.data);bm.free()
  polys=len(o.data.polygons)
  # Keep foliage cards intact; collapsing each disconnected card makes holes.
  budget=2000000 if asset in ['island_tree_01','wild_rooibos_bush'] else 28000
  if polys>budget:
   m=o.modifiers.new('Realtime LOD','DECIMATE');m.ratio=budget/polys
   bpy.context.view_layer.objects.active=o;bpy.ops.object.modifier_apply(modifier=m.name)
 bpy.ops.export_scene.gltf(filepath=str(dest/(asset+'.glb')),export_format='GLB',export_apply=True)
 print('SCENERY_READY',asset,flush=True)
