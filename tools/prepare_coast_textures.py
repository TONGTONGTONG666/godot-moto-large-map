"""Pack Terrain3D albedo/height and normal/roughness channels from existing CC0 maps."""
from pathlib import Path
from PIL import Image
import numpy as np
root=Path(__file__).resolve().parents[1]
for i,name in enumerate(['brown_mud_rocks_01','aerial_rocks_02']):
 image=Image.open(root/f'assets/surfaces/{name}_color.jpg').convert('RGB').resize((1024,1024))
 if i==0:
  pixels=np.asarray(image,dtype=float)*[.66,.78,.48]
  image=Image.fromarray(pixels.clip(0,255).astype('uint8'))
 image.putalpha(128)
 image.save(root/f'assets/coast/ground{i}_albedo.png')
 image=Image.open(root/f'assets/surfaces/{name}_normal.jpg').convert('RGB').resize((1024,1024))
 rough=Image.open(root/f'assets/surfaces/{name}_roughness.jpg').convert('L').resize((1024,1024))
 image.putalpha(rough)
 image.save(root/f'assets/coast/ground{i}_normal.png')
