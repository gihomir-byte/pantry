# 앱에 쓰는 3D 그림(icons/3d/*.webp)을 만드는 코드예요. 직접 만든 그림이라 출처 표시가 필요 없어요.
# 쓰는 법: pip install bpy 한 뒤  python render.py fridge fridge.png 640 32
#   그림 이름: fridge(냉장고) pot(찌개) bag(장바구니) receipt(영수증) wallet(지갑) ice(얼음)
# 만든 PNG는 528px webp로 줄여서 icons/3d/ 에 넣고, service-worker.js의 CACHE_NAME 숫자를 올려요.
import bpy,sys,math
from mathutils import Vector
what,out,res,samp=sys.argv[1],sys.argv[2],int(sys.argv[3]),int(sys.argv[4])
bpy.ops.wm.read_factory_settings(use_empty=True)
S=bpy.context.scene
def lin(h):
    c=[int(h[i:i+2],16)/255 for i in(1,3,5)];return[*[x/12.92 if x<=.04045 else((x+.055)/1.055)**2.4 for x in c],1]
M={}
def mat(h,r=.38,coat=.25,ss=.0):
    k=(h,r)
    if k in M:return M[k]
    m=bpy.data.materials.new(h);m.use_nodes=True;b=m.node_tree.nodes['Principled BSDF']
    b.inputs['Base Color'].default_value=lin(h);b.inputs['Roughness'].default_value=r
    b.inputs['Coat Weight'].default_value=coat;b.inputs['Coat Roughness'].default_value=.25
    M[k]=m;return m
def fin(o,h,par=None,r=.38):
    o.data.materials.append(mat(h,r));bpy.ops.object.shade_smooth()
    if par:o.parent=par
    return o
def box(sz,loc,h,bev=.08,rot=(0,0,0),par=None,r=.38):
    bpy.ops.mesh.primitive_cube_add(size=1,location=loc,rotation=rot);o=bpy.context.object;o.scale=sz;bpy.ops.object.transform_apply(location=False,rotation=False,scale=True)
    m=o.modifiers.new('b','BEVEL');m.width=min(bev,min(sz)*.49);m.segments=8;return fin(o,h,par,r)
def sph(rad,loc,h,sc=(1,1,1),rot=(0,0,0),par=None):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=rad,location=loc,segments=48,ring_count=32,rotation=rot);o=bpy.context.object;o.scale=sc;return fin(o,h,par)
def cyl(rad,dep,loc,h,bev=.05,rot=(0,0,0),r2=None,par=None):
    bpy.ops.mesh.primitive_cone_add(radius1=rad,radius2=rad if r2 is None else r2,depth=dep,location=loc,rotation=rot,vertices=64);o=bpy.context.object
    m=o.modifiers.new('b','BEVEL');m.width=bev;m.segments=6;m.limit_method='ANGLE';m.angle_limit=.6;return fin(o,h,par)
def tor(R,rr,loc,h,rot=(0,0,0),sc=(1,1,1)):
    bpy.ops.mesh.primitive_torus_add(major_radius=R,minor_radius=rr,location=loc,rotation=rot,major_segments=64,minor_segments=24);o=bpy.context.object;o.scale=sc;return fin(o,h)
def curve(pts,rad,h,taper=None):
    c=bpy.data.curves.new('c','CURVE');c.dimensions='3D';c.bevel_depth=rad;c.bevel_resolution=8;c.use_fill_caps=True;s=c.splines.new('BEZIER');s.bezier_points.add(len(pts)-1)
    for i,(p,q) in enumerate(zip(s.bezier_points,pts)):
        p.co=q;p.handle_left_type=p.handle_right_type='AUTO';p.radius=taper[i] if taper else 1
    o=bpy.data.objects.new('c',c);S.collection.objects.link(o);c.materials.append(mat(h));return o
G,GD,GL,WH,CR='#3FB765','#2A8F4C','#B9E85A','#FFFFFF','#F4F7F2'
RED,OR,YE='#F0483E','#FF8A2B','#FFCB2E'
def egg(l,s=1,rot=(0,0,0)):return sph(.2*s,l,'#FFE3C2',(1,1,1.28),rot)
def tomato(l,s=1):
    sph(.3*s,l,RED,(1,1,.86))
    for i in range(5):
        a=i*math.tau/5;sph(.1*s,(l[0]+.09*s*math.cos(a),l[1]+.09*s*math.sin(a),l[2]+.245*s),GD,(1,.42,.25),(0,.25,a))
    curve([(l[0],l[1],l[2]+.24*s),(l[0]+.03*s,l[1],l[2]+.36*s)],.028*s,GD)
def carrot(l,s=1,yaw=0):
    e=bpy.data.objects.new('e',None);S.collection.objects.link(e)
    c=curve([(-.55,0,0),(-.1,0,.0),(.4,0,.0)],.2,OR,[.18,.75,1]);c.parent=e
    k=sph(.2,(.4,0,0),OR,(.6,1,1),par=e)
    for i,a in enumerate((-.45,0,.45)):
        g=curve([(.48,0,0),(.75,a*.45,.08),(.95,a,.1)],.075,G,[.6,1.1,.7]);g.parent=e
    e.location=l;e.scale=(s,)*3;e.rotation_euler=(0,0,yaw)
def leek(l,s=1):
    x,y,z=l
    curve([(x,y,z),(x,y,z+.55*s)],.1*s,WH);curve([(x,y,z+.5*s),(x,y,z+.85*s)],.098*s,'#A9DE6C')
    for dx in(-.28,0,.26):curve([(x,y,z+.8*s),(x+dx*.4*s,y,z+1.15*s),(x+dx*1.2*s,y,z+1.45*s)],.075*s,G,[1,1,.35])
if what=='fridge':
    W,D,H=2.1,1.5,3.5;t=.16
    box((W-.2,t,H-.2),(0,D/2-t/2-.04,H/2),G,.01);box((t,D-.02,H-.2),(-W/2+t/2+.01,0,H/2),G,.01);box((t,D-.02,H-.2),(W/2-t/2-.01,0,H/2),G,.01)
    box((W,D,t),(0,0,t/2),G,.025);box((W,D,t),(0,0,H-t/2),'#2FA656',.025);box((W-.04,D-.04,.14),(0,0,2.45),G,.01)
    box((W-.3,.08,H-.3),(0,D/2-.1,H/2),CR,.02)
    for s in(-1,1):box((.05,D-.1,H-.3),(s*(W/2-t-.01),0.0,H/2),CR,.02)
    box((W-.3,D-.1,.04),(0,.02,t+.02),CR,.01)
    # 위 칸 문(닫힘)
    box((W,.2,1.0),(0,-D/2-.1,3.0),'#55C878',.09);box((.1,.12,.5),(-W/2+.28,-D/2-.27,2.92),WH,.05)
    # 선반
    for z in(.85,1.6):box((W-.34,D-.25,.06),(0,.05,z),'#DDF3E4',.025)
    # 재료
    egg((-.6,-.35,1.86));egg((-.17,-.35,1.86));egg((.25,-.35,1.86))
    box((.42,.42,.55),(-.5,-.3,1.16),WH,.04);box((.43,.43,.2),(-.5,-.3,1.12),'#55C878',.02);box((.42,.1,.14),(-.5,-.3,1.5),WH,.03)
    tomato((.12,-.35,1.13),.9);
    box((.45,.36,.26),(.58,-.3,1.01),YE,.05)
    box((.86,.5,.36),(-.36,-.35,.36),'#CFEFD9',.08);sph(.27,(.45,-.32,.44),'#8FD14F');sph(.2,(.68,-.42,.4),OR)
    # 아래 문(열림)
    e=bpy.data.objects.new('door',None);S.collection.objects.link(e);e.location=(W/2,-D/2,0)
    box((W,.2,2.36),(-W/2,-.1,1.24),'#55C878',.09,par=e);box((W-.3,.08,2.05),(-W/2,.03,1.24),CR,.03,par=e)
    for z in(.6,1.4):box((W-.5,.3,.26),(-W/2,.2,z),'#DDF3E4',.05,par=e)
    cyl(.15,.5,(-.6,.2,.9),YE,.05,par=e);cyl(.1,.16,(-.6,.2,1.2),WH,.03,par=e);cyl(.15,.42,(-1.1,.2,.86),RED,.05,par=e);cyl(.1,.14,(-1.1,.2,1.12),WH,.03,par=e);cyl(.14,.46,(-.8,.2,1.72),'#8B5A3C',.05,par=e);cyl(.09,.14,(-.8,.2,2.0),WH,.03,par=e)
    e.rotation_euler=(0,0,math.radians(118))
    # 바닥 재료
    carrot((-1.15,-1.75,.2),1.0,.35);tomato((.15,-1.75,.27),1.0);leek((-1.45,-.55,.02),1.35)
    tgt,cam,ortho=(.52,-.5,1.62),(-3.93,-9.5,4.6),5.35
elif what=='pot':
    cyl(1.25,1.15,(0,0,.62),G,.2,r2=1.38);tor(1.36,.09,(0,0,1.2),'#7FDB9A')
    cyl(1.28,.06,(0,0,1.2),'#FF7A3D',.02)
    for s in(-1,1):tor(.3,.1,(s*1.5,0,.92),GD,(0,0,0),(.9,1,1))
    # 건더기
    for x,y,z,a in((-.55,-.35,1.3,.3),(.1,-.72,1.32,-.4),(-.15,.15,1.33,.8)):box((.46,.46,.34),(x,y,z),'#FFFDF6',.06,(.12,-.1,a))
    sph(.42,(.62,-.12,1.21),WH,(1,1,.3));sph(.2,(.62,-.14,1.32),YE,(1,1,.7))
    for x,y in((-.95,0),(-.2,-.42),(.45,.55),(.42,-.62),(-.6,.5),(-.85,-.55),(0,.75)):tor(.1,.045,(x,y,1.27),'#5CCB5F',(.2,.15,0))
    for x,y,a in((.95,.35,.5),(-.3,.52,-.6),(-.62,.12,.2)):cyl(.09,.06,(x,y,1.28),RED,.02,(.2,.1,a))
    curve([(.35,.55,1.2),(.7,.8,1.9),(1.0,1.0,2.75)],.085,'#E9B26B',[1.1,.9,1.2])
    tomato((-1.72,-1.0,.27),1.1);carrot((1.2,-1.5,.2),.9,.5);leek((-1.75,.35,0),1.4)
    tgt,cam,ortho=(-.02,-.1,.98),(0,-9,6.6),4.7
elif what=='bag':
    BR,BD='#E3B27A','#C98F52'
    e=bpy.data.objects.new('e',None);S.collection.objects.link(e)
    t=.07;W,D,H=2.1,1.25,2.0
    for y in(-D/2,D/2):box((W,t,H),(0,y,H/2),BR,.03,r=.7)
    for x in(-W/2,W/2):box((t,D,H),(x,0,H/2),BR,.03,r=.7)
    box((W,D,.1),(0,0,1.45),BD,.02,r=.7)
    box((.95,.06,.95),(0,-D/2-.05,.95),G,.12);box((.42,.06,.62),(0,-D/2-.09,.95),WH,.1);box((.42,.07,.05),(0,-D/2-.1,1.06),G,.01);box((.05,.07,.12),(-.11,-D/2-.11,1.15),G,.02);box((.05,.07,.14),(-.11,-D/2-.11,.92),G,.02)
    leek((-.72,.15,1.4),1.25);leek((-.42,.35,1.4),1.1)
    curve([(.62,.25,1.4),(.8,.3,2.4),(.98,.32,3.15)],.25,'#E9A04B',[1,1,.85])
    sph(.2,(.98,.32,3.15),'#E9A04B',(1,1,.8))
    for z,x in((2.35,.76),(2.65,.83),(2.95,.9)):curve([(x-.16,.04,z-.06),(x+.02,.02,z),(x+.17,.09,z+.08)],.035,'#FFD9A0')
    box((.55,.5,1.1),(.08,.05,2.0),'#CFE9F7',.05);box((.56,.51,.35),(.08,.05,2.05),'#55C878',.02);box((.55,.12,.22),(.08,.05,2.62),'#CFE9F7',.04)
    tomato((-.28,-.32,2.08),1.0);sph(.27,(.55,-.3,2.0),'#8FD14F')
    tomato((-1.45,-.95,.27),1.05);carrot((1.05,-1.35,.2),.85,.5)
    tgt,cam,ortho=(0,-.1,1.6),(-2.6,-9.2,4.9),4.6
elif what=='receipt':
    # 영수증
    e=bpy.data.objects.new('e',None);S.collection.objects.link(e)
    box((1.55,.07,2.9),(0,0,1.6),WH,.03,par=e)
    for i in range(6):cyl(.13,.05,(-.65+i*.26,0,.17),WH,.01,(math.pi/2,0,0),par=e)
    for z,w,c in((2.7,.8,'#2A8F4C'),(2.3,.62,'#C9D1CC'),(2.03,.74,'#C9D1CC'),(1.76,.5,'#C9D1CC')):
        box((w,.05,.12),(-.55+w/2,-.045,z),c,.025,par=e)
        if z<2.6:box((.26,.05,.12),(.47,-.045,z),'#C9D1CC',.025,par=e)
    box((1.12,.05,.05),(0,-.045,1.45),'#C9D1CC',.02,par=e)
    box((.4,.05,.17),(-.36,-.045,1.12),'#2A8F4C',.03,par=e);box((.46,.05,.17),(.36,-.045,1.12),'#2A8F4C',.03,par=e)
    e.location=(-.55,.35,0);e.rotation_euler=(0,math.radians(-7),math.radians(-10))
    # 카메라
    k=bpy.data.objects.new('k',None);S.collection.objects.link(k)
    box((1.75,.62,1.2),(0,0,.62),G,.17,par=k);box((.62,.5,.3),(0,0,1.26),G,.1,par=k);box((1.76,.63,.2),(0,0,.95),'#B9E85A',.05,par=k)
    cyl(.46,.3,(0,-.4,.62),WH,.06,(math.pi/2,0,0),par=k);cyl(.35,.2,(0,-.52,.62),'#1F2A26',.05,(math.pi/2,0,0),par=k);cyl(.2,.1,(0,-.62,.62),'#3C5D8A',.04,(math.pi/2,0,0),par=k);sph(.06,(-.1,-.68,.73),WH,par=k)
    cyl(.13,.14,(.58,0,1.26),YE,.04,par=k);sph(.075,(-.64,-.31,1.02),WH,par=k)
    k.location=(.75,-.95,0);k.rotation_euler=(0,0,math.radians(-14))
    tomato((-1.45,-1.0,.27),1.0)
    tgt,cam,ortho=(-.05,-.2,1.42),(-2.2,-9.2,3.6),4.1
elif what=='wallet':
    e=bpy.data.objects.new('e',None);S.collection.objects.link(e)
    for y,z,c,r in((.28,1.75,'#BFE8A0',-.1),(.16,1.6,'#8FD98A',.07),(.04,1.42,'#D9F2B8',-.02)):
        box((1.9,.05,1.1),(0,y,z),c,.03,(0,r,0),par=e);cyl(.24,.07,(0,y-.01,z+.1),WH,.02,(math.pi/2,0,0),par=e)
    box((2.6,.3,1.75),(0,.42,.9),'#2A8F4C',.13,par=e);box((2.6,.34,1.6),(0,-.14,.82),G,.15,par=e)
    box((.85,.4,.56),(1.02,-.18,.86),'#2A8F4C',.14,par=e);cyl(.13,.12,(.84,-.41,.86),YE,.04,(math.pi/2,0,0),par=e)
    e.rotation_euler=(0,0,math.radians(-12))
    for i in range(4):cyl(.42,.15,(-1.35+(i%2)*.05,-1.05,.08+i*.155),YE,.045);
    tor(.27,.03,(-1.3,-1.05,.63),'#E9A800')
    for i in range(2):cyl(.42,.15,(-.42-(i%2)*.05,-1.3,.08+i*.155),YE,.045)
    tor(.27,.03,(-.47,-1.3,.315),'#E9A800')
    cyl(.42,.15,(1.0,-1.1,.42),YE,.045,(math.radians(78),0,math.radians(-18)));tor(.27,.03,(.975,-1.18,.435),'#E9A800',(math.radians(78),0,math.radians(-18)))
    tgt,cam,ortho=(-.1,-.25,1.02),(-1.8,-9.2,4.2),3.9
elif what=='ice':
    # 얼음: 옅은 하늘색 둥근 네모 두 개. 안쪽에 하얀 속과 공기 방울이 비쳐요
    def ice(l,sz,yaw,h):
        o=box((sz,sz,sz),l,h,sz*.17,(0,0,math.radians(yaw)),r=.1)
        b=o.data.materials[0].node_tree.nodes['Principled BSDF']
        b.inputs['Transmission Weight'].default_value=.5;b.inputs['IOR'].default_value=1.12;b.inputs['Coat Weight'].default_value=.5;b.inputs['Coat Roughness'].default_value=.06
        b.inputs['Emission Color'].default_value=lin('#D6EEFF');b.inputs['Emission Strength'].default_value=.13
        curve([(-.3*sz,-.5*sz,.3*sz),(-.08*sz,-.5*sz,.3*sz)],.032*sz,WH).parent=o
        curve([(-.3*sz,-.5*sz,.3*sz),(-.3*sz,-.5*sz,.12*sz)],.032*sz,WH).parent=o
        for x,z,r in((.2,-.2,.05),(.08,-.3,.03),(.27,-.03,.028)):sph(r*sz,(x*sz,-.49*sz,z*sz),WH,(1,.3,1),par=o)
    ice((-.42,.25,.72),1.44,20,'#A9D8F8')
    ice((.72,-.55,.56),1.12,-16,'#CBE7FA')
    tgt,cam,ortho=(.04,-.1,.72),(-1.0,-9.2,5.0),2.95
C=bpy.data.cameras.new('c');co=bpy.data.objects.new('c',C);S.collection.objects.link(co);S.camera=co;C.type='ORTHO';C.ortho_scale=ortho
co.location=cam;co.rotation_euler=(Vector(tgt)-Vector(cam)).to_track_quat('-Z','Y').to_euler()
def light(l,e,s,col=(1,1,1)):
    L=bpy.data.lights.new('l','AREA');L.energy=e;L.size=s;L.color=col;o=bpy.data.objects.new('l',L);S.collection.objects.link(o);o.location=l;o.rotation_euler=(Vector(tgt)-Vector(l)).to_track_quat('-Z','Y').to_euler()
light((-5,-6,7),620,4);light((5,-5,4),220,5,(1,.95,.88));light((2,6,6),110,3,(.92,1,.9))
w=bpy.data.worlds.new('w');S.world=w;w.use_nodes=True;w.node_tree.nodes['Background'].inputs[0].default_value=(1,1,1,1);w.node_tree.nodes['Background'].inputs[1].default_value=.55
S.render.engine='CYCLES';S.cycles.samples=samp;S.cycles.use_denoising=True;S.cycles.max_bounces=5;S.render.film_transparent=True;S.render.resolution_x=S.render.resolution_y=res
S.view_settings.view_transform='Standard';S.render.filepath=out;S.render.image_settings.color_mode='RGBA'
bpy.ops.render.render(write_still=True)
