"""Matched offscreen geometry evaluation, Blender background mode."""
import json
import math
from pathlib import Path
import sys
import time

import bpy
import numpy as np
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Vector

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent/'blender')]
import create_realistic_table_tennis_test as original
import geometry

OUT = Path(sys.argv[sys.argv.index('--')+1])
VIEWS = {
    'elevated': ((3.25,-3.25,2.45),(0,0,.62),50),
    'player': ((-2.45,-2.75,2.41),(0,0,.88),42),
    'grazing': ((-3.4,-1.6,1.01),(0,0,.72),43),
    'net': ((.64,-1.65,1.12),(0,-.69,.795),52)
}


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def procedural():
    for part in json.loads((OUT/'procedural.json').read_text()):
        name = part['name']
        mesh = bpy.data.meshes.new(name)
        indices = part['indices']
        mesh.from_pydata(part['points'],[],list(zip(indices[::3],indices[1::3],indices[2::3])))
        mesh.update()
        obj = bpy.data.objects.new(name,mesh)
        bpy.context.scene.collection.objects.link(obj)
        color = (.006,.15,.085) if name=='Table Top' else (.03,.025,.024)
        if 'Line' in name or 'Tape' in name:
            color = (.88,.86,.8)
        mesh.materials.append(original.principled_material(name, (*color,1),.34))


def assets(table):
    # Read only the source meshes. The presentation file contains duplicates.
    with bpy.data.libraries.load(str(OUT/'T0/RealisticTableTennisAssets.blend')) as (src,dst):
        dst.objects = list(src.objects)
    for obj in dst.objects:
        root = obj
        while root.parent:
            root = root.parent
        if root.name.split('.')[0] == ('AuthoredTable' if table else 'AuthoredPaddle'):
            bpy.context.scene.collection.objects.link(obj)
            if not table and root == obj:
                obj.location = (-.78,-.36,.793)
                obj.rotation_euler = (.23,-.10,-.65)


def stats():
    bpy.context.view_layer.update()
    parts = {}
    graph = bpy.context.evaluated_depsgraph_get()
    for source in bpy.context.scene.objects:
        if source.type not in ('MESH','CURVE','FONT') or source.hide_render:
            continue
        obj = source.evaluated_get(graph)
        mesh = obj.to_mesh()
        material = obj.active_material.name if obj.active_material else ''
        points = np.array([tuple(obj.matrix_world @ v.co) for v in mesh.vertices])
        parts[source.name] = dict(material=material,lo=points.min(0).tolist(),hi=points.max(0).tolist(),
            vertices=len(points),triangles=len(mesh.loop_triangles),transform=[list(row) for row in obj.matrix_world])
        obj.to_mesh_clear()
    return parts


def load(variant):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if variant == 'procedural':
        procedural()
    elif variant == 'authored':
        bpy.ops.wm.usd_import(filepath=str(OUT/'AuthoredTable.usdc'))
    elif variant == 'T0':
        assets(True)
    else:
        objects = geometry.create(variant)
        root = bpy.data.objects.new(variant,None)
        bpy.context.scene.collection.objects.link(root)
        for obj in objects:
            obj.parent = root
        original.export_usd(root, OUT/(variant+'.usdc'), '/Tournament')
        bpy.ops.wm.read_factory_settings(use_empty=True)
        bpy.ops.wm.usd_import(filepath=str(OUT/(variant+'.usdc')))
    parts = stats()
    tops = [v for k,v in parts.items() if v['material']=='Tournament_green_laminate' or k.lower().replace(' ','').replace('_','').startswith(('tabletop','topleaf'))]
    require(len(tops)==1, ('missing or duplicated top',list(parts)[:18]))
    top = tops[0]
    actual = [top['hi'][i]-top['lo'][i] for i in range(2)]+[top['hi'][2]]
    require(max(abs(x-y) for x,y in zip(actual,[2.74,1.525,.76]))<=.001,actual)
    tape = [v['hi'][2] for k,v in parts.items() if v['material']=='Cotton_net_tape' or ('net' in k.lower() and 'tape' in k.lower())]
    require(len(tape)==1, ('tape',tape,list(parts)[:12]))
    if variant in ('folding','bridge'):
        for prefix in ('Paint','Net','Post','Clamp','Wheel','Bolt','Foot','Frame','Band'):
            require(any(k.startswith(prefix) for k in parts),prefix)
        require(abs(tape[0]-.9125)<=.001,tape)
    return dict(parts=parts,top=actual,tapeTop=tape[0],floor=min(v['lo'][2] for v in parts.values()),
                units='m Z-up after import',triangles=sum(v['triangles'] for v in parts.values()))


def studio():
    scene = original.configure_render()
    scene.render.resolution_percentage = 60
    scene.cycles.samples = 12
    scene.cycles.seed = 20261225
    scene.render.use_persistent_data = True
    assets(False)
    require(sum(obj.name.startswith('AuthoredPaddle') and obj.parent is None for obj in scene.objects)==1,'paddle count')
    bpy.ops.mesh.primitive_plane_add(size=9,location=(0,0,-.0005))
    bpy.context.object.data.materials.append(original.principled_material('Floor',(.025,.029,.034,1),.62))
    bpy.ops.mesh.primitive_uv_sphere_add(segments=48,ring_count=24,radius=.02,location=(.39,-.30,.7802))
    ball = bpy.context.object
    ball.data.materials.append(original.principled_material('Ball',(.86,.82,.75,1),.32))
    for name,loc,power,size,color in [
        ('Key',(1.2,-2,3.7),900,2.4,(1,.82,.66)),('Fill',(-2.5,-.5,2.1),420,2,(.55,.72,1)),
        ('Rim',(-.2,2.5,2.7),600,1.8,(.7,.84,1)),('Accent',(1.7,-1.2,1.7),125,.75,(1,.62,.4))]:
        original.add_area_light(name,loc,power,size,color,(0,0,.65))
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    scene.camera = camera
    return scene,camera,ball


def render(variant):
    info = load(variant)
    scene,camera,ball = studio()
    views = {}
    for label,(position,target,lens) in VIEWS.items():
        camera.location = position
        camera.data.lens = lens
        original.look_at(camera,target)
        for offset in [0,.004]:
            camera.location.x = position[0]+offset
            bpy.context.view_layer.update()
            def uv(point):
                v = world_to_camera_view(scene,camera,Vector(point))
                return [v.x*720,(1-v.y)*540]
            name = label+('-motion' if offset else '')
            start = time.perf_counter()
            original.render_view(scene,camera,OUT/f'{variant}-{name}.png')
            views[name] = dict(seconds=time.perf_counter()-start,ball=uv(ball.location),
                contact=uv((.39,-.30,.76)),line=[uv((-.55,y,.7602)) for y in (-.7625,-.7425)],
                top=[uv((x,y,.76)) for x,y in [(-1.37,-.7625),(1.37,-.7625),(1.37,.7625),(-1.37,.7625)]])
    info.update(views=views,cameras=VIEWS,exposure=scene.view_settings.exposure,samples=scene.cycles.samples)
    (OUT/(variant+'.json')).write_text(json.dumps(info,indent=2))


if __name__ == '__main__':
    for variant in sys.argv[sys.argv.index('--')+2:]:
        render(variant)
