import requests,pathlib,concurrent.futures,json
root=pathlib.Path('assets/surfaces');root.mkdir(exist_ok=True)
jobs=[]
for asset in ['asphalt_02','brown_mud_rocks_01','aerial_rocks_02']:
 d=requests.get('https://api.polyhaven.com/files/'+asset,timeout=30).json()
 for key,name in [('Diffuse','color'),('nor_gl','normal'),('Rough','roughness')]:
  if key in d:
   item=d[key]['2k']['jpg'];jobs.append((item['url'],root/(asset+'_'+name+'.jpg')))
d=requests.get('https://api.polyhaven.com/files/kloofendal_48d_partly_cloudy_puresky',timeout=30).json();jobs.append((d['hdri']['2k']['hdr']['url'],root/'coast_sky.hdr'))
def fetch(job):
 u,p=job;r=requests.get(u,timeout=60);r.raise_for_status();p.write_bytes(r.content);print(p.name,len(r.content),flush=True)
with concurrent.futures.ThreadPoolExecutor(5) as pool:list(pool.map(fetch,jobs))
(root/'ATTRIBUTION.txt').write_text('Poly Haven CC0 assets, https://polyhaven.com/license\n'+'\n'.join('https://polyhaven.com/a/'+a for a in ['asphalt_02','brown_mud_rocks_01','aerial_rocks_02','kloofendal_48d_partly_cloudy_puresky'])+'\nUsed as 2K PBR textures and HDR environment. No redistribution restrictions under CC0.\n',encoding='utf8')
