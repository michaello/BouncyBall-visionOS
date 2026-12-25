"""Bake occlusion from actual folding geometry, in a planar top UV atlas."""
from pathlib import Path
import json
import math
import sys

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

sys.path.insert(0,str(Path(__file__).parent))
import geometry

folder = Path(sys.argv[sys.argv.index('--')+1])
bpy.ops.wm.read_factory_settings(use_empty=True)
parts = geometry.create('folding')
vertices, faces = [], []
for part in parts:
    if part.name.startswith('Top'):
        mesh = part.data
        layer = mesh.uv_layers.new(name='st')
        for loop in mesh.loops:
            p = mesh.vertices[loop.vertex_index].co
            layer.data[loop.index].uv = (p.x/2.74+.5,p.y/1.525+.5)
    elif not part.name.startswith('Paint'):
        base = len(vertices)
        vertices.extend(v.co.copy() for v in part.data.vertices)
        faces.extend([base+i for i in p.vertices] for p in part.data.polygons)
tree = BVHTree.FromPolygons(vertices,faces)
w,h = 256,144
ao = np.zeros((h,w),dtype='f')
samples = 48
directions = []
for i in range(samples):
    angle = i*2.39996323
    r = math.sqrt((i+.5)/samples)
    directions.append(Vector((r*math.cos(angle),r*math.sin(angle),math.sqrt(1-r*r))))
for j in range(h):
    for i in range(w):
        p = Vector((((i+.5)/w-.5)*2.74,((j+.5)/h-.5)*1.525,.7603))
        occluded = sum(tree.ray_cast(p,d,.36)[0] is not None for d in directions)
        ao[j,i] = 1-occluded/samples
if ao.min()>.95 or ao.max()<.99:
    raise ValueError('flat occlusion')


def write(name, rgb):
    height,width = rgb.shape[:2]
    image = bpy.data.images.new(name,width,height,alpha=False)
    image.colorspace_settings.name = 'Non-Color'
    rgba = np.ones((height,width,4),dtype='f')
    rgba[:,:,:3] = rgb
    image.pixels.foreach_set(rgba.ravel())
    image.filepath_raw = str(folder/(name+'.png'))
    image.file_format = 'PNG'
    image.save()


write('occlusion',ao[:,:,None])
rng = np.random.default_rng(20261225)
grain = rng.normal(0,1,(512,1024))
write('roughness',np.clip(.60+.08*grain,.25,.9)[:,:,None])
write('albedo',np.clip(np.array([.112,.335,.522])*(1+.04*grain[:,:,None]),0,1))
dy,dx = np.gradient(grain*.075)
normal = np.stack([-dx,-dy,np.ones_like(dx)],axis=-1)
write('normal',.5+.5*normal/np.linalg.norm(normal,axis=-1)[:,:,None])
(folder/'bake.json').write_text(json.dumps(dict(rays=w*h*samples,range=[float(ao.min()),float(ao.max())],
    extentM=[2.74,1.525], distanceM=.36, size=[w,h])))
bpy.ops.wm.usd_export(filepath=str(folder/'Mapped.usdc'),export_materials=True,export_uvmaps=True,
    export_cameras=False,export_lights=False,convert_orientation=True,export_global_forward_selection='NEGATIVE_Z',
    export_global_up_selection='Y',convert_scene_units='METERS',meters_per_unit=1,root_prim_path='/Tournament')
