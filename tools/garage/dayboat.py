"""Build an original open dayboat. Blender 4.3, Cycles CPU, metres, +X bow."""
import bpy, math, os
from mathutils import Vector
from math import sin, cos, pi
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.render.engine='CYCLES'
scene.cycles.samples=int(os.getenv('SAMPLES', '48'))
scene.cycles.use_denoising=False
scene.cycles.max_bounces=4
scene.render.film_transparent=True
scene.render.image_settings.file_format='PNG'
scene.view_settings.view_transform='AgX'
scene.view_settings.look='AgX - Medium High Contrast'
scene.world=bpy.data.worlds.new('Studio')
scene.world.color=(.38,.42,.51)
out=os.environ.get('OUT','/tmp/dayboat')
os.makedirs(out,exist_ok=True)

def mat(name,c,rough=.33,metal=0):
    m=bpy.data.materials.new(name)
    m.use_nodes=True
    shader=m.node_tree.nodes.get('Principled BSDF')
    shader.inputs['Base Color'].default_value=(*c,1)
    shader.inputs['Roughness'].default_value=rough
    shader.inputs['Metallic'].default_value=metal
    return m
gel=mat('Porcelain',(.91,.94,.99),.2)
paint=mat('Upper side',(.014,.09,.22),.24,.16)
lower=mat('Lower side',(.014,.09,.22),.24,.16)
dark=mat('Carbon',(.008,.013,.022),.28,.25)
rubber=mat('Seal',(.013,.019,.022),.6)
steel=mat('Polished steel',(.64,.72,.8),.16,.93)
glass=mat('Instrument glass',(.012,.056,.085),.13,.48)
screen=mat('Clear curved glass',(.08,.25,.32),.12,.56)
nodes=screen.node_tree.nodes
links=screen.node_tree.links
blend=nodes.new('ShaderNodeMixShader')
blend.inputs[0].default_value=.22
transparent=nodes.new('ShaderNodeBsdfTransparent')
transparent.inputs[0].default_value=(.86,.954,.989,1)
links.new(transparent.outputs[0],blend.inputs[1])
links.new(nodes['Principled BSDF'].outputs[0],blend.inputs[2])
links.new(blend.outputs[0],nodes['Material Output'].inputs[0])
edge=mat('Glass edge',(.165,.35,.41),.1,.36)
leather=mat('Sand',(.76,.611,.424),.49)
trim=mat('Saddle',(.42,.21,.088),.54)
wood=[mat('Teak',(.44+i*.026,.212+i*.014,.09+i*.006),.53) for i in range(4)]
def finish(obj,m,r=0):
    obj.data.materials.append(m)
    if r:
        b=obj.modifiers.new('Edges','BEVEL')
        b.width=r
        b.segments=5
        b.harden_normals=True
        obj.modifiers.new('Normals','WEIGHTED_NORMAL')
    return obj
def mesh(v,f,m,r=0,smooth=False):
    data=bpy.data.meshes.new(m.name)
    data.from_pydata(v,[],f)
    data.update()
    if smooth:
        for p in data.polygons:p.use_smooth=True
    obj=bpy.data.objects.new(m.name,data)
    scene.collection.objects.link(obj)
    return finish(obj,m,r)
def box(x,y,z,a,b,c,m,r=.02,tilt=0):
    bpy.ops.mesh.primitive_cube_add(size=1,location=(x,y,z))
    o=bpy.context.object
    for v in o.data.vertices:
        v.co.x*=a; v.co.y*=b; v.co.z*=c
    o.rotation_euler.y=tilt
    return finish(o,m,r)
def tube(points,m,r=.012):
    data=bpy.data.curves.new('Rail','CURVE')
    data.dimensions='3D'
    data.bevel_depth=r; data.bevel_resolution=3
    line=data.splines.new('POLY')
    line.points.add(len(points)-1)
    for p,v in zip(line.points,points):p.co=(*v,1)
    obj=bpy.data.objects.new(m.name,data)
    scene.collection.objects.link(obj)
    return finish(obj,m)
def strip(a,b,m):
    mesh(a+b,[(i,i+1,i+1+len(a),i+len(a)) for i in range(len(a)-1)],m,smooth=True)
def span(a,b,n=60):return [a+(b-a)*i/n for i in range(n+1)]
# Variable deadrise, fine entry, reverse chines and rising sheer.
def beam(t):return 1.36*(.957+.055*sin(t*pi)-.952*t**4.9)
def sheer(t):return 1.18+.13*t+.27*t**4
def point(t,s,d,w):
    x=-3.69+7.85*t
    return (x-d*(.06+1.08*t**6),s*beam(t)*w,sheer(t)-d*(1-.20*t**4))
ts=span(0,1,84)
profile=[(0,0),(0,.90),(.055,.983),(.104,1),(.149,.998),(.18,.994),(.29,.995),(.536,.975),(.74,.958),(.78,.976),(.805,.97),(.845,.869),(1.04,.55),(1.25,0)]
for s in [-1,1]:
    rails=[[point(t,s,d,w) for t in ts] for d,w in profile]
    for a,b,m in zip(rails,rails[1:],[gel,paint,paint,steel,paint,paint,paint,lower,lower,lower,lower,lower,lower]):
        strip(a,b,m)
    for i in [0,-1]:
        v=[row[i] for row in rails]
        mesh(v,[tuple(range(len(v)))],gel if i==0 else paint)
    # Flush cleats and bow rail
    for t in [.08,.43,.858]:
        x,y,z=point(t,s,0,.91)
        box(x,y,z+.04,.186,.049,.036,steel,.014)
    def rail(t):
        x,y,z=point(t,s,0,.94)
        return (x,y,z+.18*sin((t-.65)/.345*pi*.62))
    tube([rail(t) for t in span(.65,.995)],steel,.016)
    for t in [.74,.84,.93,.99]:
        tube([point(t,s,0,.94),rail(t)],steel,.012)

# Teak swim step and recessed cockpit sole
box(-3.82,0,1.088,.99,2.43,.17,gel,.08)
box(-3.9,0,1.18,.79,2.30,.038,dark,.018)
for i in range(22):
    box(-3.9,(i-10.5)*.103,1.206,.76,.098,.024,wood[i%4],.008)
for i in range(21):
    box(-1.21,(i-10)*.101,1.278,4.74,.095,.039,wood[(i*3)%4],.009)
for y in [-.80,.80]:
    box(-4.07,y,1.232,.029,.36,.018,steel,.006)
# Sun deck in stitched ivory leather with caramel piping
def pad(x,y,z,a,b,tilt=0):
    box(x,y,z,a,b,.133,trim,.061,tilt)
    box(x,y,z+.036,a-.012,b-.015,.134,leather,.064,tilt)
    for u in [-.33,.33]:
        box(x,y+b*u,z+.103,a-.13,.005,.004,trim,.002,tilt)
box(-2.85,0,1.331,1.5,1.96,.21,gel,.085)
for i in [-1,0,1]:
    pad(-2.89,i*.632,1.49,1.406,.629)
    box(-2.139,i*.632,1.553,.221,.624,.52,leather,.092,-.20)
    pad(-1.76,i*.628,1.422,.596,.62)
for s in [-1,1]:
    box(-1.39,s*1.064,1.338,3.76,.24,.314,gel,.10)
    box(-1.23,s*.974,1.517,1.65,.157,.27,leather,.07)
    # Helm and passenger seats
    box(-.50,s*.562,1.404,.54,.6,.29,gel,.075)
    pad(-.49,s*.562,1.59,.63,.598)
    box(-.814,s*.562,1.757,.17,.64,.61,trim,.076,-.19)
    box(-.767,s*.562,1.777,.166,.566,.567,leather,.07,-.19)
    box(-.862,s*.562,2.036,.18,.465,.17,leather,.077)
    box(.36,s*.588,1.494,.779,.713,.485,gel,.11)
    box(.255,s*.588,1.734,.663,.713,.141,dark,.06)
    box(.013,s*.588,1.794,.22,.399,.035,glass,.014,-.25)
    # Continuous curved windscreen and rising side windows
    a=[];b=[]
    for u in span(0,1,32):
        a.append((-1.91+2.89*u,s*(1.161-.078*u**4),1.436+.056*u))
        b.append((-1.91+2.40*u,s*(1.161-.173*u**2),1.451+.637*u**1.22))
    for u in span(.01,1,36):
        a.append((.98+.331*(2*u-u*u),s*1.083*(1-u),1.492))
        b.append((.49+.322*(2*u-u*u),s*.988*(1-u),2.088+.031*(2*u-u*u)))
    strip([(x,y,1.24) for x,y,z in a],a,gel)
    strip(a,b,screen)
    tube(b,edge,.007)
    # Clear, uninterrupted foredeck with flush stainless fittings.
    tube([point(t,s,0,.785) for t in span(.667,.923)],steel,.007)
    for t in [.895,.928]:
        x,y,z=point(t,s,0,.41)
        box(x,y,z+.014,.117,.043,.018,steel,.008,-.11)
# Helm
def wheel(a):
    return (-.125+.048*cos(a),-.56+.17*sin(a),1.724+.163*cos(a))
tube([wheel(a) for a in span(0,2*pi,48)],rubber,.019)
for a in [pi,pi/2,-pi/2]:
    tube([wheel(a),(-.125,-.56,1.724)],steel,.016)
box(-.125,-.56,1.724,.084,.084,.084,dark,.04)
# Wide softboxes
def light(pos,energy,size,sy):
    bpy.ops.object.light_add(type='AREA',location=pos)
    o=bpy.context.object;o.data.energy=energy;o.data.shape='RECTANGLE';o.data.size=size;o.data.size_y=sy
    o.rotation_euler=(-Vector(pos)).to_track_quat('-Z','Y').to_euler()
light((-3,-4,8),645,7,3)
light((4,4,6),740,6,2)
light((0,-6,2.8),163,8,.53)
bpy.ops.object.camera_add()
cam=bpy.context.object
scene.camera=cam
cam.data.type='ORTHO'
scene.render.resolution_percentage=100
for view,loc,width,height,scale in [('three',(6,-10,5.3),1040,506,9.02),('map',(0,-9,7.45),640,248,8.72),('side',(0,-12,1.9),1040,386,9.05)]:
    if view not in os.getenv('VIEWS','three map side'):continue
    cam.location=loc
    cam.rotation_euler=(Vector((-.08,0,1.04))-Vector(loc)).to_track_quat('-Z','Y').to_euler()
    cam.data.ortho_scale=scale
    scene.render.resolution_x=width;scene.render.resolution_y=height
    for tone,upper,base in [('dark',.001,.001),('upper',1,.001),('lower',.001,1)]:
        for surface,v in [(paint,upper),(lower,base)]:
            surface.node_tree.nodes.get('Principled BSDF').inputs['Base Color'].default_value=(v,v,v,1)
        scene.render.filepath=os.path.join(out,view+'-'+tone+'.png')
        bpy.ops.render.render(write_still=True)
