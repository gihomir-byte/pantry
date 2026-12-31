# 앱의 얼음 그림(icons/3d/ice.webp, 2026-12-31 사용자가 고른 '얼음 두 개')을 만드는 코드예요. 직접 만든 그림이라 출처 표시가 필요 없어요.
# 쓰는 법: pip install bpy pillow 한 뒤  python ice.py ice.png 720 80  → ice.png와 앱에 넣을 ice.webp가 나와요.
import bpy,sys,math,random
from mathutils import Vector,noise
out,res,samp=sys.argv[1],int(sys.argv[2]),int(sys.argv[3])
bpy.ops.wm.read_factory_settings(use_empty=True);S=bpy.context.scene;random.seed(7);TINT=.38
def nt(name):
    m=bpy.data.materials.new(name);m.use_nodes=True;t=m.node_tree;t.nodes.clear();o=t.nodes.new('ShaderNodeOutputMaterial');return m,t,o
def glass(col,rough=.02,dens=.25):
    m,t,o=nt('g');g=t.nodes.new('ShaderNodeBsdfGlass');g.inputs['Color'].default_value=(1,1,1,1);g.inputs['Roughness'].default_value=rough;g.inputs['IOR'].default_value=1.31
    n=t.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=2.2;b=t.nodes.new('ShaderNodeBump');b.inputs['Strength'].default_value=.12;b.inputs['Distance'].default_value=.12
    t.links.new(n.outputs[0],b.inputs['Height']);t.links.new(b.outputs[0],g.inputs['Normal']);
    geo=t.nodes.new('ShaderNodeNewGeometry');ramp=t.nodes.new('ShaderNodeSeparateXYZ');t.links.new(geo.outputs['Normal'],ramp.inputs[0])
    # 보는 쪽 면마다 밝기를 조금 다르게(위는 하양, 왼쪽은 옅게, 오른쪽은 조금 짙게) 해서 작아도 네모로 보이게
    def mix(sock,lo,hi,A,B):
        r=t.nodes.new('ShaderNodeMapRange');r.interpolation_type='SMOOTHSTEP';r.inputs[1].default_value=lo;r.inputs[2].default_value=hi;t.links.new(sock,r.inputs[0])
        x=t.nodes.new('ShaderNodeMix');x.data_type='RGBA';t.links.new(r.outputs[0],x.inputs[0])
        for i,c in((6,A),(7,B)):
            if hasattr(c,'links'):t.links.new(c,x.inputs[i])
            else:x.inputs[i].default_value=c
        return x.outputs[2]
    side=mix(ramp.outputs['X'],-.35,.55,(.62,.84,.97,1),(.30,.62,.86,1));colr=mix(ramp.outputs['Z'],.35,.8,side,(1,1,1,1))
    em=t.nodes.new('ShaderNodeEmission');t.links.new(colr,em.inputs[0]);ms=t.nodes.new('ShaderNodeMixShader');lp=t.nodes.new('ShaderNodeLightPath');mu=t.nodes.new('ShaderNodeMath');mu.operation='MULTIPLY';mu.inputs[1].default_value=TINT;t.links.new(lp.outputs['Is Camera Ray'],mu.inputs[0])
    t.links.new(mu.outputs[0],ms.inputs[0]);t.links.new(g.outputs[0],ms.inputs[1]);t.links.new(em.outputs[0],ms.inputs[2]);t.links.new(ms.outputs[0],o.inputs['Surface'])
    a=t.nodes.new('ShaderNodeVolumeAbsorption');a.inputs['Color'].default_value=col;a.inputs['Density'].default_value=dens;t.links.new(a.outputs[0],o.inputs['Volume']);return m
def core(d,scale):   # 하얗게 언 속
    m,t,o=nt('c');tc=t.nodes.new('ShaderNodeTexCoord');L=t.nodes.new('ShaderNodeVectorMath');L.operation='LENGTH';t.links.new(tc.outputs['Object'],L.inputs[0])
    n=t.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=scale;n.inputs['Detail'].default_value=5;t.links.new(tc.outputs['Object'],n.inputs['Vector'])
    f=t.nodes.new('ShaderNodeMapRange');f.inputs[1].default_value=0;f.inputs[2].default_value=1;f.inputs[3].default_value=.62;f.inputs[4].default_value=0;t.links.new(L.outputs['Value'],f.inputs[0])
    s=t.nodes.new('ShaderNodeMath');s.operation='ADD';t.links.new(f.outputs[0],s.inputs[0]);t.links.new(n.outputs[0],s.inputs[1])
    r=t.nodes.new('ShaderNodeMapRange');r.inputs[1].default_value=.66;r.inputs[2].default_value=1.05;r.inputs[3].default_value=0;r.inputs[4].default_value=d;t.links.new(s.outputs[0],r.inputs[0])
    p=t.nodes.new('ShaderNodeVolumePrincipled');p.inputs['Color'].default_value=(1,1,1,1);t.links.new(r.outputs[0],p.inputs['Density'])
    p.inputs['Emission Color'].default_value=(.93,.97,1,1);e=t.nodes.new('ShaderNodeMath');e.operation='MULTIPLY';e.inputs[1].default_value=.22;t.links.new(r.outputs[0],e.inputs[0]);t.links.new(e.outputs[0],p.inputs['Emission Strength'])
    t.links.new(p.outputs[0],o.inputs['Volume']);return m
def air():
    m,t,o=nt('a');g=t.nodes.new('ShaderNodeBsdfGlass');g.inputs['IOR'].default_value=1/1.31;g.inputs['Roughness'].default_value=0;t.links.new(g.outputs[0],o.inputs['Surface']);return m
def crackm():
    m,t,o=nt('k');a=t.nodes.new('ShaderNodeBsdfTransparent');d=t.nodes.new('ShaderNodeEmission');d.inputs[0].default_value=(.9,.96,1,1);x=t.nodes.new('ShaderNodeMixShader');n=t.nodes.new('ShaderNodeTexNoise');n.inputs['Scale'].default_value=5
    r=t.nodes.new('ShaderNodeMapRange');r.inputs[1].default_value=.4;r.inputs[2].default_value=.7;r.inputs[3].default_value=0;r.inputs[4].default_value=.6;t.links.new(n.outputs[0],r.inputs[0]);t.links.new(r.outputs[0],x.inputs[0]);t.links.new(a.outputs[0],x.inputs[1]);t.links.new(d.outputs[0],x.inputs[2]);t.links.new(x.outputs[0],o.inputs['Surface']);return m
AIR,CR=air(),crackm()
def cube(l,sz,rot,G,bev=.1,wob=.05,cd=9,cs=2.6,nb=26,seed=0,crack=True,dent=0):
    bpy.ops.mesh.primitive_cube_add(size=1);o=bpy.context.object
    b=o.modifiers.new('b','BEVEL');b.width=bev;b.segments=6
    r=o.modifiers.new('r','REMESH');r.mode='VOXEL';r.voxel_size=.025
    sm=o.modifiers.new('s','SMOOTH');sm.iterations=8
    for m in list(o.modifiers):bpy.ops.object.modifier_apply(modifier=m.name)
    for p in o.data.vertices:
        q=p.co.copy();n=noise.noise_vector(q*1.7+Vector((seed*9,3,1)));p.co=q+n*wob
        if dent and q.z>.3:p.co.z-=dent*max(0,1-(q.x**2+q.y**2)/.13)
    bpy.ops.object.shade_smooth();o.data.materials.append(G)
    e=[o]
    if cd:
        bpy.ops.mesh.primitive_uv_sphere_add(radius=1);c=bpy.context.object;c.scale=(.36,.36,.38);c.data.materials.append(core(cd,cs));c.parent=o
    for i in range(nb):
        a=random.random()*math.tau;h=random.uniform(-.36,.36);R=random.uniform(.12,.4);bpy.ops.mesh.primitive_uv_sphere_add(radius=random.choice([.009,.013,.018,.028]),segments=16,ring_count=10,location=(R*math.cos(a),R*math.sin(a),h))
        k=bpy.context.object;k.scale.z=random.uniform(1,2.2);bpy.ops.object.shade_smooth();k.data.materials.append(AIR);k.parent=o
    if crack:
        for j in range(2):
            bpy.ops.mesh.primitive_grid_add(size=.5,x_subdivisions=20,y_subdivisions=20,location=(random.uniform(-.15,.15),random.uniform(-.15,.1),random.uniform(-.1,.2)),rotation=(random.uniform(.6,1.4),random.uniform(-.5,.5),random.uniform(0,3)))
            k=bpy.context.object
            for p in k.data.vertices:p.co.z+=noise.noise(p.co*6)*.06
            k.data.materials.append(CR);k.parent=o
    o.location=l;o.rotation_euler=[math.radians(x) for x in rot];o.scale=(sz,)*3;return o
C1=(.62,.85,.97,1)
G=glass(C1);cube((-.42,.3,.72),1.4,(0,0,24),G,seed=1);cube((.72,-.5,.53),1.06,(0,0,-18),G,seed=4,nb=18);tgt,ortho=(.05,-.1,.68),3.05
cam=(-1.0,-9.2,5.2)
C=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',C);S.collection.objects.link(co);S.camera=co;C.type='ORTHO';C.ortho_scale=ortho
co.location=cam;co.rotation_euler=(Vector(tgt)-Vector(cam)).to_track_quat('-Z','Y').to_euler()
def light(l,e,s):
    L=bpy.data.lights.new('l','AREA');L.energy=e;L.size=s;o=bpy.data.objects.new('l',L);S.collection.objects.link(o);o.location=l;o.rotation_euler=(Vector(tgt)-Vector(l)).to_track_quat('-Z','Y').to_euler()
light((-5,-3,7),500,2.5);light((5,4,5),350,3)
# 둘레: 위는 하양, 옆은 옅은 하늘, 아래와 뒤쪽 옆은 조금 짙게 해서 투명한 모서리가 보이게
w=bpy.data.worlds.new('w');S.world=w;w.use_nodes=True;t=w.node_tree;bg=t.nodes['Background'];tc=t.nodes.new('ShaderNodeTexCoord');sx=t.nodes.new('ShaderNodeSeparateXYZ');t.links.new(tc.outputs['Generated'],sx.inputs[0])
rz=t.nodes.new('ShaderNodeValToRGB');e=rz.color_ramp.elements;e[0].position=.0;e[0].color=(.80,.90,.97,1);e[1].position=1;e[1].color=(1,1,1,1)
for p,c in((.36,(.90,.96,.99,1)),(.47,(.16,.40,.60,1)),(.56,(.45,.70,.86,1)),(.72,(.93,.98,1,1))):x=e.new(p);x.color=c
mr=t.nodes.new('ShaderNodeMapRange');mr.inputs[1].default_value=-1;mr.inputs[2].default_value=1;t.links.new(sx.outputs['Z'],mr.inputs[0]);t.links.new(mr.outputs[0],rz.inputs[0]);t.links.new(rz.outputs[0],bg.inputs[0]);bg.inputs[1].default_value=1.0
S.render.engine='CYCLES';S.cycles.samples=samp;S.cycles.use_denoising=True;S.cycles.max_bounces=40;S.cycles.transmission_bounces=40;S.cycles.volume_bounces=2;S.cycles.transparent_max_bounces=40;S.cycles.caustics_refractive=True;S.cycles.sample_clamp_indirect=3
S.render.film_transparent=True;S.render.resolution_x=S.render.resolution_y=res;S.view_settings.view_transform='Standard';S.render.filepath=out;S.render.image_settings.color_mode='RGBA';bpy.ops.render.render(write_still=True)
# 조금 또렷하게 하고 빈 둘레를 잘라 360px webp로
from PIL import Image
m=Image.open(out).convert('RGBA');r,g,b,a=m.split();f=[int(255*((i/255)**1.45)) for i in range(256)]
m=Image.merge('RGBA',[c.point(f) for c in(r,g,b)]+[a]);m=m.crop(a.getbbox());s=int(max(m.size)*1.04);o=Image.new('RGBA',(s,s));o.paste(m,((s-m.width)//2,(s-m.height)//2))
o.resize((360,360),3).save(out.rsplit('.',1)[0]+'.webp',quality=88)
