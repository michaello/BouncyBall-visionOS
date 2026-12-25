"""Original tournament tables, SI dimensions, Blender Z-up. No physics meshes."""
from collections import defaultdict
from functools import lru_cache

import bmesh
import bpy
from mathutils import Vector


@lru_cache(maxsize=256)
def _primitive(size, radius, sides):
    """Cache evaluated topology. All bevels survive exports without modifiers."""
    mesh = bmesh.new()
    if sides:
        r, depth = size
        bmesh.ops.create_cone(mesh, cap_ends=True, cap_tris=False, segments=sides,
                              radius1=r, radius2=r, depth=depth)
        edges = [e for e in mesh.edges if abs(e.verts[0].co.z-e.verts[1].co.z) < 1e-7]
    else:
        bmesh.ops.create_cube(mesh, size=1)
        bmesh.ops.scale(mesh, vec=Vector(size), verts=list(mesh.verts))
        edges = list(mesh.edges)
    if radius:
        bmesh.ops.bevel(mesh, geom=edges, offset=radius, segments=3, affect='EDGES',
                        clamp_overlap=True)
    mesh.verts.index_update()
    vertices = tuple(v.co.copy() for v in mesh.verts)
    faces = tuple(tuple(v.index for v in f.verts) for f in mesh.faces)
    mesh.free()
    return vertices, faces


class Assembly:
    def __init__(self):
        self.parts = defaultdict(lambda: ([], []))
        self.materials = {}

    def finish(self, name, color, roughness, metallic=0):
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        material.diffuse_color = (*color, 1)
        shader = material.node_tree.nodes.get('Principled BSDF')
        shader.inputs['Base Color'].default_value = (*color, 1)
        shader.inputs['Roughness'].default_value = roughness
        shader.inputs['Metallic'].default_value = metallic
        self.materials[name] = material
        return name

    def add(self, part, finish, center, size, radius, sides=0, rotation=None):
        verts, faces = self.parts[(part, finish)]
        v, f = _primitive(tuple(size), radius, sides)
        offset = len(verts)
        origin = Vector(center)
        verts.extend(origin+(rotation @ p if rotation is not None else p) for p in v)
        faces.extend(tuple(i+offset for i in face) for face in f)

    def box(self, part, finish, center, dimensions, bevel=0):
        self.add(part, finish, center, dimensions, bevel)

    def beam(self, part, finish, a, b, width, depth, bevel=.002):
        a, b = Vector(a), Vector(b)
        axis = b-a
        # Keep one pair of faces parallel to the long apron for XZ struts.
        rot = axis.to_track_quat('Z', 'Y').to_matrix()
        self.add(part, finish, (a+b)/2, (width, depth, axis.length), bevel, rotation=rot)

    def rod(self, part, finish, a, b, r, sides=16, bevel=0):
        a, b = Vector(a), Vector(b)
        axis = b-a
        rot = Vector((0, 0, 1)).rotation_difference(axis.normalized()).to_matrix()
        self.add(part, finish, (a+b)/2, (r, axis.length), bevel, sides, rot)

    def emit(self, variant):
        result = []
        for (part, finish), (vertices, faces) in self.parts.items():
            mesh = bpy.data.meshes.new(part)
            mesh.from_pydata(vertices, [], faces)
            mesh.update()
            mesh.materials.append(self.materials[finish])
            obj = bpy.data.objects.new(part, mesh)
            obj['construction'] = variant
            bpy.context.scene.collection.objects.link(obj)
            result.append(obj)
        bpy.context.view_layer.update()
        return result


def create(variant: str):
    if variant not in ('folding', 'bridge'):
        raise ValueError('Unknown construction: '+variant)
    a = Assembly()
    blue = a.finish('Top_Blue', (.012, .092, .235), .61)
    paint = a.finish('Paint_White', (.88, .91, .91), .67)
    black = a.finish('Band_Satin', (.009, .013, .019), .36)
    frame = a.finish('Frame_Graphite', (.034, .044, .058), .34, .46)
    metal = a.finish('Steel_Zinc', (.39, .43, .48), .26, .86)
    rubber = a.finish('Wheel_Rubber', (.009, .011, .014), .8)
    accent = a.finish('Latch_Red', (.56, .035, .016), .42)
    nylon = a.finish('Net_Nylon', (.007, .011, .022), .86)
    tape = a.finish('Net_Tape', (.76, .80, .83), .82)
    signs = (-1, 1)

    def bolt(x, y, z, side):
        a.rod('Bolt_washers', metal, (x,y,z), (x,y+side*.002,z), .011, 16)
        a.rod('Bolt_hex', metal, (x,y+side*.002,z), (x,y+side*.007,z), .007, 6, .0006)

    def foot(x, y):
        a.rod('Foot_stem', metal, (x,y,.012), (x,y,.075), .009)
        a.rod('Foot_nut', metal, (x,y,.04), (x,y,.053), .016, 6, .001)
        a.rod('Foot_pad', rubber, (x,y,0), (x,y,.019), .035, 24, .003)

    def caster(x, y, side):
        a.rod('Wheel_tread', rubber, (x,y-.018,.05), (x,y+.018,.05), .05, 32, .005)
        a.rod('Wheel_hub', frame, (x,y-.020,.05), (x,y+.020,.05), .032, 24, .002)
        a.rod('Wheel_swivel', metal, (x,y,.115), (x,y,.139), .024, 24, .002)
        a.box('Wheel_crown', frame, (x,y,.114), (.054,.059,.010), .002)
        for k in signs:
            a.box('Wheel_fork', frame, (x,y+k*.025,.081), (.027,.007,.071), .002)
            bolt(x, y+k*.028, .05, k)
        a.box('Wheel_brake', accent, (x+.032,y+side*.022,.103), (.046,.016,.008), .002)

    # The rubber perimeter sits flush against the timber edge, below the paint.
    for s in signs:
        a.box('Top_leaf', blue, (s*.68515,0,.7475), (1.3697,1.525,.025), .00065)
        a.box('Paint_end', paint, (s*1.36,0,.76008), (.02,1.525,.00016))
        a.box('Paint_side', paint, (0,s*.7525,.76008), (2.70,.02,.00016))
        a.box('Band_long', black, (0,s*.7525,.723), (2.74,.020,.024), .0004)
        a.box('Band_end', black, (s*1.359,0,.723), (.022,1.485,.024), .0004)
        a.box('Frame_end_apron', frame, (s*1.334,0,.708), (.032,1.429,.054), .002)
        for k in signs:
            a.box('Frame_side_apron', black, (k*.6825,s*.731,.708), (1.333,.033,.054), .002)
            a.box('Band_inlay', metal, (k*.6825,s*.7476,.69), (1.304,.0007,.0025))
            for x in (.08,.67,1.286):
                bolt(x*k, s*.7475, .713, s)
    a.box('Paint_centre', paint, (0,0,.76008), (2.70,.003,.00016))

    if variant == 'folding':
        # Two independent wheeled trucks with eccentric locking links, cranked
        # outer legs and a pivot rail under each half of the playing surface.
        for s in signs:
            a.box('Frame_truck', frame, (s*.26,0,.164), (.068,1.262,.053), .004)
            a.rod('Frame_pivot', metal, (s*.109,-.695,.699), (s*.109,.695,.699), .017)
            a.box('Frame_leg_tie', frame, (s*1.1,0,.206), (.032,1.187,.031), .002)
            for k in signs:
                y = k*.589
                caster(s*.26, y, k)
                foot(s*1.12, y)
                a.beam('Frame_lift', frame, (s*.26,y,.178), (s*.109,y,.701), .049,.06,.004)
                a.beam('Frame_leg', frame, (s*1.12,y,.049), (s*1.034,y,.707), .049,.049,.003)
                a.beam('Frame_link', metal, (s*.25,y+k*.039,.246), (s*.675,y+k*.039,.439), .012,.027)
                a.beam('Frame_link', frame, (s*.675,y+k*.039,.439), (s*1.045,y+k*.039,.65), .014,.031)
                a.beam('Frame_tension', frame, (s*.116,y-k*.041,.673), (s*1.092,y-k*.041,.231), .016,.033)
                a.box('Frame_release', accent, (s*.675,y+k*.052,.439), (.084,.014,.026), .004)
                for x,z in ((.25,.246),(.675,.439),(1.045,.65)):
                    bolt(s*x,y+k*(.059 if x == .675 else .046),z,k)
                for x in (.109,1.034):
                    a.box('Frame_hinge', frame, (s*x,y,.69), (.087,.082,.085), .005)
                    bolt(s*x,y+k*.041,.689,k)
    else:
        # A low central chassis transfers the loads into two trussed arches.
        # Each arch is supported by a dolly with retractable leveling pads.
        a.box('Frame_keel', frame, (0,0,.188), (1.87,.104,.081), .006)
        for s in signs:
            a.box('Frame_dolly', frame, (s*.91,0,.165), (.101,1.35,.056), .006)
            a.box('Frame_cross_member', frame, (s*.91,0,.413), (.051,1.072,.044), .003)
            for k in signs:
                caster(s*.91, k*.626, k)
                foot(s*.91, k*.478)
                a.rod('Foot_sleeve', frame, (s*.91,k*.478,.052), (s*.91,k*.478,.15), .021)
                y = k*.517
                a.beam('Frame_column', frame, (s*.91,y,.172), (s*.91,y,.44), .073,.072,.005)
                a.beam('Frame_arch', frame, (s*.91,y,.403), (s*1.24,y,.706), .062,.046,.004)
                a.beam('Frame_arch', frame, (s*.91,y,.403), (s*.389,y,.706), .062,.046,.004)
                a.beam('Frame_gusset', metal, (s*.91,y,.202), (s*.389,y,.706), .018,.022)
                a.box('Frame_saddle', frame, (s*.816,y,.713), (1.077,.065,.044), .003)
                a.box('Frame_lock', accent, (s*.91,y+k*.037,.408), (.085,.01,.024), .002)
                bolt(s*.91,y+k*.042,.408,k)
                for x in (.389,1.24):
                    bolt(s*x,y+k*.0325,.713,k)

    # U-shaped jaws wrap the apron, with threaded pressure studs below.
    for s in signs:
        a.box('Clamp_cap', frame, (0,s*.825,.764), (.038,.20,.008), .002)
        a.box('Clamp_spine', frame, (0,s*.791,.709), (.036,.016,.11), .002)
        a.box('Clamp_arm', frame, (0,s*.756,.654), (.038,.086,.012), .002)
        a.rod('Clamp_screw', metal, (0,s*.732,.603), (0,s*.732,.678), .005)
        a.rod('Clamp_pad', rubber, (0,s*.732,.673), (0,s*.732,.681), .013)
        a.rod('Clamp_knob', black, (0,s*.732,.602), (0,s*.732,.625), .015, 12, .002)
        a.rod('Post_tube', black, (0,s*.915,.766), (0,s*.915,.9105), .009, 24, .001)
        a.rod('Post_cap', metal, (0,s*.915,.905), (0,s*.915,.9125), .010, 24, .001)
        bolt(0,s*.799,.707,s)
    a.box('Net_tape', tape, (0,0,.9055), (.003,1.83,.014), .0007)
    a.box('Net_hem', nylon, (0,0,.763), (.002,1.83,.005), .0005)
    for j in range(-60,61):
        y = .015*j
        a.rod('Net_warp', nylon, (.00032,y,.764), (.00032,y,.899), .00046, 6)
    for i in range(1,10):
        z = .763+i*.015
        a.rod('Net_weft', nylon, (-.00032,-.915,z), (-.00032,.915,z), .00046, 6)
    return a.emit(variant)
