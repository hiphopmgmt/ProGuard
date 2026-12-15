"""Run blender -b -P tools/garage/compile.py to rebuild the local SVG mesh."""
from pathlib import Path
import json
import bpy

root = Path(__file__).resolve().parents[2]
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(root / 'tools/garage/Jet-Sport.glb'))
points, triangles = [], []

def paint(name, x, y):
    if name == 'Carenagem':
        if y > .75 and x >= .5:
            return 'hood'
        return 'panel' if x > -1.5 else 'hull'
    if name == 'Banco':
        return 'seat' if y > .65 and x < .27 and y < .95 else 'traction'
    return 'rubber' if name == 'Acabamento' else 'metalDark'

for obj in sorted(bpy.context.scene.objects, key=lambda o: o.name):
    if obj.type != 'MESH':
        continue
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.ops.object.mode_set(mode='EDIT')
    bpy.ops.mesh.select_all(action='SELECT')
    bpy.ops.mesh.remove_doubles(threshold=.0001)
    bpy.ops.object.mode_set(mode='OBJECT')
    bpy.ops.mesh.separate(type='LOOSE')

for obj in sorted(bpy.context.scene.objects, key=lambda o: o.name):
    bpy.context.view_layer.objects.active = obj
    if obj.type != "MESH": continue
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    mod = obj.modifiers.new('Map detail', 'DECIMATE')
    mod.ratio = .29
    bpy.ops.object.modifier_apply(modifier=mod.name)
    base = len(points)
    for vertex in obj.data.vertices:
        x, z, y = obj.matrix_world @ vertex.co
        points.append([round(n * 1000) for n in (x, y, -z)])
    # Classify each connected part once to avoid seams across adjacent triangles.
    x = min(p[0] for p in points[base:]) / 1000
    y = max(p[1] for p in points[base:]) / 1000
    for poly in obj.data.polygons:
        triangles.append([paint(obj.active_material.name, x, y), *[base+i for i in poly.vertices]])

target = root / 'apps/web/app/erp/garagem/jet-sport.mjs'
with target.open('w') as f:
    f.write('// Generated from Jet-Sport.glb by tools/garage/compile.py. Units: mm.\n')
    for key, rows in [('points', points), ('triangles', triangles)]:
        f.write('export const '+key+' = [\n')
        for row in rows:
            f.write('  '+json.dumps(row)+',\n')
        f.write('];\n')
