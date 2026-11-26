import pathlib,json,requests,concurrent.futures,hashlib
root=pathlib.Path(__file__).resolve().parents[1]
names=['boulder_01','wild_rooibos_bush','grass_bermuda_01','island_tree_01','rock_face_02','coast_land_rocks_02']
jobs=[]
for name in names:
 metadata=root/'.runtime'/f'{name}-files.json'
 if not metadata.exists():
  r=requests.get('https://api.polyhaven.com/files/'+name,timeout=30);r.raise_for_status();metadata.write_text(json.dumps(r.json()))
 meta=json.loads(metadata.read_text())['gltf']['2k']['gltf']
 dest=root/'assets/scenery'/name;dest.mkdir(parents=True,exist_ok=True);(dest/'.gdignore').touch()
 jobs.append((dest/(name+'.gltf'),meta))
 for path,info in meta['include'].items():jobs.append((dest/path,info))
def download(job):
 path,info=job;path.parent.mkdir(parents=True,exist_ok=True)
 if path.exists() and hashlib.md5(path.read_bytes()).hexdigest()==info['md5']:return
 r=requests.get(info['url'],timeout=90);r.raise_for_status()
 assert hashlib.md5(r.content).hexdigest()==info['md5'],path
 path.write_bytes(r.content);print(path.name,len(r.content),flush=True)
with concurrent.futures.ThreadPoolExecutor(6) as pool:list(pool.map(download,jobs))
from PIL import Image
for name,key,diff in [('wild_rooibos_bush','Alpha','wild_rooibos_bush_diff_2k.jpg'),('grass_bermuda_01','Alpha','grass_bermuda_01_diff_2k.jpg'),('island_tree_01','leaves_alpha','island_tree_01_leaves_diff_2k.jpg')]:
 meta=json.loads((root/'.runtime'/f'{name}-files.json').read_text())
 dest=root/'assets/scenery'/name/'textures'
 download((dest/'opacity.png',meta[key]['2k']['png']))
 rgba=Image.open(dest/diff).convert('RGBA');rgba.putalpha(Image.open(dest/'opacity.png').convert('L'))
 rgba.save(root/'assets/coast'/f'{name}_rgba.png')
(root/'assets/coast/NATURE_LICENSE.txt').write_text('Poly Haven CC0 nature assets. Downloaded 2026-11-17; 2K maps, derived runtime meshes.\n'+'\n'.join('https://polyhaven.com/a/'+n for n in names)+'\nhttps://polyhaven.com/license\n')
