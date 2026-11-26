"""Prepare CC0 motorcycle meshes: unify axes, batch materials, expose wheel/steering pivots.
Source geometry is preserved; see assets/models/*-source.json.
"""
import json,struct,pathlib,numpy as np
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import connected_components

ROOT=pathlib.Path(__file__).resolve().parents[1]/'assets/models'
DT={5126:'<f4',5125:'<u4',5123:'<u2',5121:'u1'}; NC={'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4}

# Coordinates after conversion to +Z forward. The axis runs through the head
# bearings, and the hand anchors sit in the center of the rubber grips.
RIG = {
    "street": ((0, .89, .43), .46, (.341, 1.083, .298)),
    "sport": ((0, .89, .415), .45, (.213, .914, .392)),
    "adv": ((0, 1.015, .510), .36, (.365, 1.150, .440)),
    "dirt": ((0, 1.055, .415), .36, (.365, 1.199, .340)),
}


def road_parts(kind, name, vertices, faces):
    """Recover the rigid parts of the two models delivered in material batches."""
    # Weld coincident positions for classification only. Keep the existing
    # hard normals, texture seams and positions in the exported parts.
    positions, inverse = np.unique(np.round(vertices, 5), axis=0, return_inverse=True)
    triangles = inverse[faces]
    graph = coo_matrix(
        (np.ones(triangles.size, dtype=np.int32),
         (triangles.ravel(), np.roll(triangles, 1, axis=1).ravel())),
        shape=(len(positions), len(positions)),
    )
    count, part = connected_components(graph, directed=False)
    lower = np.full((count, 3), np.inf)
    upper = np.full((count, 3), -np.inf)
    np.minimum.at(lower, part, positions)
    np.maximum.at(upper, part, positions)
    x, y, z = ((lower + upper) * .5).T
    x = np.abs(x)
    width, height, depth = (upper - lower).T
    result = np.full(count, "body", dtype="<U8")
    front = z > 0.0
    above_wheel = (z > .5) & (y > .33) & (y < .63)
    cockpit = (z > .225) & (y > (1.03 if kind == "street" else .87))
    if any(text in name for text in ("tyre rubber", "wheel paint", "brake disc steel")):
        result[:] = np.where(front, "front", "rear")
    elif "brushed steel" in name:
        # Axle stays with the fork. It doesn't spin with the rotor.
        result[above_wheel | ((z > .65) & (y > .26) & (y < .34))] = "steer"
    elif "cast aluminium" in name:
        result[(cockpit & (z < .54)) | ((z > .56) & (y > .25) & (y < .5))] = "steer"
        result[(x < .02) & (width > .22) & (z > .32) & (z < .5) & (y > .80)] = "steer"
        rotor_hardware = (x >= .078) & (x <= .09) & (width < .019) & (y < .45) & (np.abs(z) > .55)
        result[rotor_hardware] = np.where(front[rotor_hardware], "front", "rear")
    elif "gold anodised" in name:
        result[(z > .32) & (y > .32)] = "steer"
    elif "black rubber" in name:
        result[(cockpit & (x > .15)) | ((z > .38) & (height > .45) & (y > .6))] = "steer"
    elif "satin black" in name:
        result[cockpit | ((z > .42) & (x > .07) & (x < .17) & (y > .32))] = "steer"
        result[(width > .23) & (x < .02) & (z > .34) & (z < .49) & (y > .80) & (y < 1.01)] = "steer"
        if kind == "street":
            result[(z > .515) & (y > .78) & (y < 1.0)] = "lamp"
    elif kind == "street" and "display glass" in name:
        result[:] = "steer"
    elif kind == "street" and any(text in name for text in ("indicator lens", "clear lamp", "lamp reflector")):
        result[front] = "lamp"
        result[cockpit] = "steer"  # Mirror glass on the bars.
    elif "paint" in name:
        # Low front fender and the street bike's fender stay. Body panels
        # and the sport bike's fairing-mounted lights and mirrors stay fixed.
        result[above_wheel & ((depth > .36) | ((kind == "street") & (x > .06) & (y < .47)))] = "fender"
    return result[part[triangles[:, 0]]]


def trail_part(name):
    if any(text in name for text in ("tyre", "tread", "rim", "spoke", "rotor",
                                     "wheel hub", "hub barrel", "wheel bearing")):
        return "wheel"
    if "front mudguard" in name:
        return "fender"
    if "windscreen" in name:
        return "screen"
    if any(text in name for text in (
        "fork", "handlebar", "control switch", "mirror", "lever",
        "instrument", "steering yoke", "front seated through axle", "front caliper",
        "front seated brake caliper", "front brake hose", "front number panel",
    )):
        return "steer"
    return "body"


for kind in ['street','sport','adv','dirt']:
 raw=(ROOT/(kind+'.glb')).read_bytes();jlen=struct.unpack_from('<I',raw,12)[0];d=json.loads(raw[20:20+jlen]);buf=raw[28+jlen:]
 def arr(a):
  a=d['accessors'][a];v=d['bufferViews'][a['bufferView']];dtype=np.dtype(DT[a['componentType']]);n=NC[a['type']];off=v.get('byteOffset',0)+a.get('byteOffset',0);stride=v.get('byteStride',n*dtype.itemsize)
  return np.ndarray((a['count'],n),dtype=dtype,buffer=buf,offset=off,strides=(stride,dtype.itemsize)).copy()
 grouped = {}
 head, rake, grip = RIG[kind]
 pivots = {'body': np.zeros(3), 'steer': np.array(head), 'lamp': np.array(head),
           'fender': np.array(head), 'screen': np.zeros(3)}
 if kind in ['adv','dirt']:
  for m in d['meshes']:
   if 'rounded tyre carcass' in m['name']:
    pts=arr(m['primitives'][0]['attributes']['POSITION']);c=(pts.min(0)+pts.max(0))/2;c=np.array([-c[2],c[1],c[0]])
    pivots['front' if 'Front' in m['name'] else 'rear']=c
 else:
  tyre = next(m for m in d['meshes'] if 'tyre rubber' in m['name'].lower())
  points = arr(tyre['primitives'][0]['attributes']['POSITION'])
  for axle, side in [('front', 1), ('rear', -1)]:
   wheel = points[points[:, 2] * side > 0]
   pivots[axle] = (wheel.min(0) + wheel.max(0)) * .5
 for m in d['meshes']:
  name=m['name'].lower()
  for p in m['primitives']:
   at={k:arr(v) for k,v in p['attributes'].items() if k in ['POSITION','NORMAL','TEXCOORD_0']};idx=arr(p['indices']).reshape(-1,3).astype(np.int64)
   if kind in ['adv','dirt']:
    for key in ['POSITION','NORMAL']:
     a=at[key].copy();at[key]=np.stack([-a[:,2],a[:,1],a[:,0]],axis=1)
   if kind in ['street','sport']:
    groups = road_parts(kind, name, at['POSITION'], idx)
   else:
    group = trail_part(name)
    if group == 'wheel':
     group = 'front' if at['POSITION'][:, 2].mean() > 0 else 'rear'
    groups = np.full(len(idx), group)
   for group in np.unique(groups):
    f=idx[groups==group];v,inv=np.unique(f,return_inverse=True);out={k:a[v] for k,a in at.items()};out['POSITION']=out['POSITION']-pivots[group]
    grouped.setdefault((str(group),p.get('material',0)),[]).append((out,inv.reshape(-1,3)))
 nd={'asset':d['asset'],'materials':d['materials'],'meshes':[],'nodes':[],'scenes':[{'nodes':[0]}],'scene':0,'accessors':[],'bufferViews':[],'buffers':[{}]};binary=bytearray()
 # No external textures in these source models. Preserve embedded textures if ever added.
 if d.get('textures'):
  nd['textures']=d['textures'];nd['samplers']=d.get('samplers',[]);nd['images']=[]
  for source in d['images']:
   img=dict(source)
   if 'bufferView' in img:
    bv=d['bufferViews'][img['bufferView']];off=len(binary);chunk=buf[bv.get('byteOffset',0):bv.get('byteOffset',0)+bv['byteLength']];binary.extend(chunk);binary.extend(b'\0'*((-len(binary))%4));img['bufferView']=len(nd['bufferViews']);nd['bufferViews'].append({'buffer':0,'byteOffset':off,'byteLength':len(chunk)})
   nd['images'].append(img)
 def put(a,typ):
  a=np.asarray(a,dtype='<u4' if typ=='SCALAR' else '<f4');off=len(binary);b=a.tobytes();binary.extend(b);binary.extend(b'\0'*((-len(binary))%4));vi=len(nd['bufferViews']);nd['bufferViews'].append({'buffer':0,'byteOffset':off,'byteLength':len(b)})
  acc={'bufferView':vi,'componentType':5125 if typ=='SCALAR' else 5126,'count':len(a),'type':typ}
  if typ=='VEC3':acc.update(min=a.min(0).tolist(),max=a.max(0).tolist())
  ai=len(nd['accessors']);nd['accessors'].append(acc);return ai
 nd['nodes']=[{'name':'Motorcycle','children':[1,2,4]},{'name':'Body','children':[]},{'name':'Steering','translation':pivots['steer'].tolist(),'children':[3]},{'name':'FrontWheel','translation':(pivots['front']-pivots['steer']).tolist(),'children':[]},{'name':'RearWheel','translation':pivots['rear'].tolist(),'children':[]}]
 parents={'body':1,'screen':1,'steer':2,'lamp':2,'fender':2,'front':3,'rear':4}
 for name, location in [
  ('SteeringAxis', np.array([0, .20, -.20*rake])),
  ('GripLeft', np.array(grip) - pivots['steer']),
  ('GripRight', np.array([-grip[0], grip[1], grip[2]]) - pivots['steer']),
 ]:
  nd['nodes'][parents['steer']]['children'].append(len(nd['nodes']))
  nd['nodes'].append({'name': name, 'translation': location.tolist()})
 for (group,mat),chunks in grouped.items():
  keys=set.intersection(*[set(a) for a,f in chunks]);data={k:np.concatenate([a[k] for a,f in chunks]) for k in keys};faces=[];offset=0
  for a,f in chunks:faces.append(f+offset);offset+=len(a['POSITION'])
  attrs={k:put(v,'VEC2' if k=='TEXCOORD_0' else 'VEC3') for k,v in data.items()};fi=put(np.concatenate(faces).flatten(),'SCALAR');mi=len(nd['meshes']);nd['meshes'].append({'name':group+'_'+str(mat),'primitives':[{'attributes':attrs,'indices':fi,'material':mat}]});ni=len(nd['nodes']);nd['nodes'].append({'name':group+'_'+str(mat),'mesh':mi});nd['nodes'][parents[group]]['children'].append(ni)
 nd['buffers'][0]['byteLength']=len(binary);j=json.dumps(nd,separators=(',',':')).encode();j+=b' '*((-len(j))%4);out=struct.pack('<III',0x46546c67,2,12+8+len(j)+8+len(binary))+struct.pack('<II',len(j),0x4e4f534a)+j+struct.pack('<II',len(binary),0x004e4942)+binary
 (ROOT/(kind+'_ride.glb')).write_bytes(out);print(kind,len(d['meshes']),'->',len(nd['meshes']),'batched meshes',pivots,flush=True)
