import requests,pathlib,concurrent.futures
root=pathlib.Path('assets/scenery');root.mkdir(exist_ok=True)
(root/'.gdignore').write_text('')
def fetch_asset(name):
 d=requests.get('https://api.polyhaven.com/files/'+name,timeout=30).json()['gltf']['2k']['gltf']; folder=root/name;folder.mkdir(exist_ok=True)
 jobs=[(d['url'],folder/(name+'.gltf'))]+[(v['url'],folder/k) for k,v in d.get('include',{}).items()]
 def fetch(job):
  u,p=job;p.parent.mkdir(parents=True,exist_ok=True);r=requests.get(u,timeout=80);r.raise_for_status();p.write_bytes(r.content)
 with concurrent.futures.ThreadPoolExecutor(4) as pool:list(pool.map(fetch,jobs))
 print(name,'downloaded',flush=True)
with concurrent.futures.ThreadPoolExecutor(2) as pool:list(pool.map(fetch_asset,['coast_rocks_01','shrub_01']))
(root/'ATTRIBUTION.txt').write_text('Poly Haven CC0 assets. https://polyhaven.com/license\nhttps://polyhaven.com/a/coast_rocks_01\nhttps://polyhaven.com/a/shrub_01\nMeshes decimated for real-time use in Blender. Original downloads retained here.',encoding='utf8')
