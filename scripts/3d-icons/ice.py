# 앱의 얼음 그림(icons/3d/ice.webp, 2027-01-01 사용자가 정한 '녹기 시작한 얼음 하나')을 만드는 코드예요.
# 직접 그린 그림이라 출처 표시가 필요 없어요.  쓰는 법: python3 ice.py ice.svg  → 그림(SVG)이 나와요. 360px webp로 바꿔 icons/3d/ice.webp에 넣어요.
import math,sys
N=[0]
def rp(P,r):   # 모서리를 둥글린 다각형
    d='';n=len(P);r=r if isinstance(r,list) else [r]*n
    for i in range(n):
        a,b,c=P[i-1],P[i],P[(i+1)%n]
        def to(q):
            L=math.dist(b,q);k=min(r[i],L/2)/L;return b[0]+(q[0]-b[0])*k,b[1]+(q[1]-b[1])*k
        s,e=to(a),to(c);d+=f"{'L' if i else 'M'}{s[0]:.1f} {s[1]:.1f}Q{b[0]:.1f} {b[1]:.1f} {e[0]:.1f} {e[1]:.1f}"
    return d+'Z'
def smooth(P,t=.5):   # 점들을 부드럽게 잇는 닫힌 곡선
    n=len(P);d=f'M{P[0][0]:.1f} {P[0][1]:.1f}'
    for i in range(n):
        p0,p1,p2,p3=P[i-1],P[i],P[(i+1)%n],P[(i+2)%n]
        d+='C'+' '.join(f'{v:.1f}' for v in(p1[0]+(p2[0]-p0[0])*t/3*1.1,p1[1]+(p2[1]-p0[1])*t/3*1.1,p2[0]-(p3[0]-p1[0])*t/3*1.1,p2[1]-(p3[1]-p1[1])*t/3*1.1,*p2))
    return d+'Z'
defs=''
def grad(stops,x1=0,y1=0,x2=0,y2=1):
    global defs;N[0]+=1;k=f'g{N[0]}'
    defs+=f'<linearGradient id="{k}" x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}">'+''.join(f'<stop offset="{o}" stop-color="{c}" stop-opacity="{a}"/>' for o,c,a in stops)+'</linearGradient>';return f'url(#{k})'
F=lambda d,c,o='':f'<path d="{d}" fill="{c}" {o}/>'
S=lambda d,c,w,o='':f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" {o}/>'
def group(body,clip,o=''):
    global defs;N[0]+=1;k=f'c{N[0]}';defs+=f'<clipPath id="{k}"><path d="{clip}"/></clipPath>';return f'<g clip-path="url(#{k})" {o}>{body}</g>'
B=lambda n:f'filter="url(#b{n})"'
for n in(1,2,4):defs+=f'<filter id="b{n}" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="{n*.7}"/></filter>'
# 얼음의 여섯 모서리 점. A가 우리 앞쪽 모서리
A,L,K,R=(84,71),(38,49),(103,27),(155,45);A2,L2,R2=(86,153),(45,123),(149,122)
body=rp([L,K,R,R2,A2,L2],[13,15,15,15,14,15])
def face(a,b,c,d):   # a왼위 b오른위 c오른아래 d왼아래 → 면 안의 자리(u,v)
    return lambda u,v:tuple((a[i]*(1-u)+b[i]*u)*(1-v)+(d[i]*(1-u)+c[i]*u)*v for i in(0,1))
fl,fr,ft=face(L,A,A2,L2),face(A,R,R2,A2),face(L,K,R,A)
pane=lambda f,m,n,r:rp([f(m,n),f(1-m,n),f(1-m,1-n),f(m,1-n)],r)
at=lambda f,P:smooth([f(*p) for p in P])
# 1. 녹은 물
pool=smooth([(20,139),(34,126),(62,121),(120,116),(160,113),(183,121),(184,134),(168,142),(170,152),(178,163),(164,175),(138,173),(118,169),(100,178),(74,186),(50,181),(45,169),(34,159),(22,151)])
def water(p):
    return F(p,grad([(0,'#A9D3F2',1),(1,'#CDE8FA',1)]))+group(S(p,'#5E9FD3',5,B(2)+' opacity=".75"')+S(p,'#7DB4DF',1.3),p)
o=water(pool)
o+=group(F(rp([(44,118),(150,116),(158,133),(92,168),(40,136)],12),'#4E8FC6',B(4)+' opacity=".55"')+''.join(S(d,'#FFFFFF',w,B(1)) for d,w in(('M56 177Q74 181 94 173',3.4),('M27 139Q33 131 47 129',2.6),('M140 167Q156 170 168 163',3),('M166 119Q177 121 178 129',2.6))),pool)
for x,y,a,b in((24,168,11,5.6),(172,186,11,5.6)):
    d=f'M{x-a} {y}a{a} {b} 0 1 1 {2*a} 0a{a} {b} 0 1 1 {-2*a} 0Z';o+=water(d)+S(f'M{x-a*.5} {y+b*.45}Q{x} {y+b*.8} {x+a*.5} {y+b*.4}','#FFFFFF',1.8)
o=f'<g transform="translate(15.500 22) scale(.84 .84)">{o}</g>'
# 2. 얼음: 밝은 몸통 위에 면 세 개를 안쪽으로 그리면, 남는 둘레가 빛나는 모서리가 돼요
i=F(body,'#E9F6FE')
T=pane(ft,.07,.07,[8,9,9,8]);i+=F(T,grad([(0,'#8FC3EA',1),(1,'#C3E2F7',1)]))
i+=group(F(at(ft,[(.24,.3),(.5,.2),(.8,.26),(.84,.6),(.66,.84),(.36,.78)]),'#DCF0FC',B(2))+S(f'M70 43Q86 36 101 33','#FFFFFF',2.6,B(1)),T)
Lp=pane(fl,.085,.055,8);i+=F(Lp,grad([(0,'#A7D2F1',1),(.55,'#C6E4F8',1),(1,'#9CCBEE',1)]))
i+=group(F(at(fl,[(.0,.1),(.26,.08),(.3,.3),(.22,.52),(.3,.78),(.16,.96),(.0,.9)]),'#6FAEDF',B(1)+' opacity=".8"')
 +F(at(fl,[(.1,.34),(.17,.46),(.16,.66),(.09,.74)]),'#FFFFFF',B(1)+' opacity=".9"')
 +F(at(fl,[(.42,.16),(.84,.14),(.86,.5),(.62,.62),(.42,.5)]),'#E3F3FD',B(2)+' opacity=".9"')
 +F(at(fl,[(.34,.78),(.6,.69),(.92,.74),(.9,.83),(.62,.8),(.44,.88)]),'#5FA2D7',B(1)+' opacity=".7"')
 +F(at(fl,[(.36,.95),(.58,.85),(.88,.88),(.9,1),(.5,1.02)]),'#F4FBFF',B(1)+' opacity=".9"'),Lp)
Rp=pane(fr,.06,.055,8);i+=F(Rp,grad([(0,'#7FB8E5',1),(.6,'#9FCDEF',1),(1,'#79B3E2',1)]))
i+=group(F(at(fr,[(.06,.08),(.24,.06),(.2,.34),(.26,.6),(.14,.92),(.04,.9)]),'#4C93CF',B(1)+' opacity=".7"')
 +F(at(fr,[(.36,.1),(.66,.08),(.62,.44),(.68,.7),(.4,.76),(.34,.44)]),'#C4E2F7',B(2)+' opacity=".95"')
 +F(at(fr,[(.8,.12),(.9,.2),(.9,.52),(.82,.68),(.76,.44)]),'#F4FBFF',B(1)+' opacity=".92"')
 +F(at(fr,[(.3,.93),(.52,.83),(.72,.88),(.9,.8),(.94,1),(.4,1.02)]),'#DDF0FC',B(1)),Rp)
e=lambda d,w:S(d,'#FFFFFF',w,B(1))
i+=e('M46 55Q66 66 80 71Q84 73 89 71L146 49',3.2)+e('M84.500 75L86 146',3.6)
i+=''.join(f'<ellipse cx="{x}" cy="{y}" rx="{a}" ry="{b}" fill="#fff" opacity=".95"/>' for (x,y),a,b in((fl(.33,.33),1.3,2.1),(fl(.38,.44),.9,1.3),(fl(.72,.68),1.3,1.5),(fr(.3,.24),1.2,2),(fr(.7,.8),1.2,1.5),(ft(.2,.55),1.5,1),(ft(.72,.14),1.3,.9)))
i+=S(body,'#6FACDC',4,B(2)+' opacity=".75"')+S(body,'#76AEDB',1.3)
o+=group(i,body)
open(sys.argv[1],'w').write(f'<svg xmlns="http://www.w3.org/2000/svg" width="360" height="360" viewBox="14 22 162 162"><defs>{defs}</defs>{o}</svg>')
