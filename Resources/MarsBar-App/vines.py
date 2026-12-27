"""vines.py — draws MarsBar's fancier vines: wisteria, roses, moonflower, blossom and bells.

    python3 vines.py <garden folder> <output folder>

Run by Modules/Server/marsbar.nix as it builds, so the pictures aren't in the
repo: one vine-<style>-<theme>.svg for every frame-<theme>.svg in garden/.
Each style is drawn once in Lavender's colours, then recoloured by matching
frame-lavender.svg's colours, in order, with the other theme's. So a new theme
needs only its frame- file, and a new style only a function in STYLES (and a
line in app.js's VINES).

The canvas is a 390 x 360 phone from the bottom of the top bar down, behind the
cards: what shows is the strip along the top, the right-hand side beside the
date, and the edges. Stdlib only, and seeded, so every build draws the same.
"""
import math, random, re, sys
from pathlib import Path

# Lavender's colours, by what they paint. Only use these (or a theme's colours
# won't follow): stems, leaves light to dark, second leaves, petals.
S1,S2='#5ec495','#3f9a74'      # stem light / dark
SD='#3b8a63';SL='#7fd0a6'
L=('#8fe0b4','#55b98a','#2f7f5d');V='#c9f5dc'
Y=('#d9b3f5','#a77ad8','#6e4aa6')
P=('#ffe3f4','#e59ae6','#9b5fd0');G='#f3c55f';C='#fff4d0'
f=lambda v:('%.1f'%v).rstrip('0').rstrip('.') if '.' in '%.1f'%v else '%.1f'%v
def spline(p,n=14):
    q=[p[0]]+p+[p[-1]];o=[]
    for i in range(1,len(q)-2):
        a,b,c,d=q[i-1:i+3]
        for k in range(n):
            t=k/n;o.append(tuple(.5*(2*b[j]+(c[j]-a[j])*t+(2*a[j]-5*b[j]+4*c[j]-d[j])*t*t+(3*b[j]-a[j]-3*c[j]+d[j])*t**3) for j in(0,1)))
    return o+[p[-1]]
def ang(p,i):
    a=p[max(0,i-1)];b=p[min(len(p)-1,i+1)];return math.atan2(b[1]-a[1],b[0]-a[0])
def poly(pts,close=False):return 'M'+'L'.join(f(x)+' '+f(y) for x,y in pts)+('Z' if close else '')
def ribbon(p,w0,w1,fill,off=0,k=.0,ph=0,op=1):
    l=[];r=[];n=len(p)-1
    for i,(x,y) in enumerate(p):
        t=i/n;w=(w0+(w1-w0)*t)/2;a=ang(p,i)+math.pi/2;o=off*(1-.6*t)*math.sin(k*i+ph)
        cx,cy=x+math.cos(a)*o,y+math.sin(a)*o
        l.append((cx+math.cos(a)*w,cy+math.sin(a)*w));r.append((cx-math.cos(a)*w,cy-math.sin(a)*w))
    return f'<path d="{poly(l+r[::-1],True)}" fill="{fill}"'+(f' opacity="{op}"' if op!=1 else '')+'/>'
def twist(p,w0,w1,amp,k=.42):
    # two strands wound round each other, each with a lit edge
    s=ribbon(p,w0,w1,SD,amp,k,math.pi)+ribbon(p,w0*.35,w1*.35,S2,amp,k,math.pi)
    return s+ribbon(p,w0,w1,S2,amp,k,0)+ribbon(p,w0*.38,w1*.38,SL,amp,k,0,.8)
def use(i,x,y,r=0,s=1,op=1,sy=None):
    return f'<use href="#{i}" transform="translate({f(x)} {f(y)}) rotate({round(r)}) scale({s:.2f}{"" if sy is None else " %.2f"%sy})"'+(f' opacity="{op}"' if op!=1 else '')+'/>'
def curl(x,y,a,size,turn=1,w=.9,op=.9):
    pts=[];n=34;
    for i in range(n):
        t=i/(n-1);step=size*(.12*(1-t)+.012);a+=turn*(.03+.42*t**1.5);x+=math.cos(a)*step;y+=math.sin(a)*step;pts.append((x,y))
    return f'<path d="{poly(pts)}" fill="none" stroke="{S1}" stroke-width="{w}" stroke-linecap="round" stroke-linejoin="round" opacity="{op}"/>'
def grad(i,c,extra):
    return f'<{extra[0]}Gradient id="{i}" {extra[1]} gradientUnits="userSpaceOnUse"><stop offset="0" stop-color="{c[0]}"/><stop offset=".5" stop-color="{c[1]}"/><stop offset="1" stop-color="{c[2]}"/></{extra[0]}Gradient>'
LF='M0 0C2.5-5.5 9-7.8 18-1.2C11 4.8 3.8 4.6 0 0Z'
DEFS=grad('lf',L,('linear','x1="2" y1="-6" x2="15" y2="5"'))+grad('ly',Y,('linear','x1="2" y1="-6" x2="15" y2="5"'))+\
 f'<g id="leaf"><path d="{LF}" fill="url(#lf)"/><path d="M0 0C5 4.4 11 4.4 18-1.2Q9-1.6 0 0Z" fill="{L[2]}" opacity=".45"/><path d="M.5 0Q9-1.8 17-1.2M4.5-.6L7.4-4.4M8.3-1.1L11.6-4.6M12-1.3L14.4-3.4M5-.6L8 2.6M9-1L12 1.6" fill="none" stroke="{V}" stroke-opacity=".5" stroke-width=".5"/></g>'\
 f'<g id="leafy"><path d="{LF}" fill="url(#ly)"/><path d="M0 0C5 4.4 11 4.4 18-1.2Q9-1.6 0 0Z" fill="{Y[2]}" opacity=".45"/><path d="M.5 0Q9-1.8 17-1.2" fill="none" stroke="#f1dcff" stroke-opacity=".5" stroke-width=".5"/></g>'
def svg(defs,body):return f'<svg xmlns="http://www.w3.org/2000/svg" width="390" height="360" viewBox="0 0 390 360"><defs>{DEFS}{defs}</defs>{body}</svg>'

# ── growing things: nothing evenly spaced, nothing seen from quite the same side ──
def half(mid,w,side,skew):
    n=len(mid)-1;e=[]
    for i,(x,y) in enumerate(mid):
        t=i/n;a=ang(mid,i)+math.pi/2;r=w*math.sin(math.pi*t**skew)**.85*(1-.18*t);e.append((x+math.cos(a)*r*side,y+math.sin(a)*r*side))
    return poly(e+mid[::-1][1:],True)
def leafdef(i,bend,up,dn,g='lf',skew=.72,ln=18):
    # a leaf in two halves, one turned to the light: up and dn are how wide each looks
    mid=[(ln*k/9,bend*math.sin(math.pi*k/9*.8)) for k in range(10)];v=''
    for k in(2,4,6):
        x,y=mid[k];v+=f'M{f(x)} {f(y)}l{f(3-k*.12)} {f(-up*.62*(1-k*.06))}M{f(x)} {f(y)}l{f(3-k*.12)} {f(dn*.62*(1-k*.06))}'
    return f'<g id="{i}"><path d="{half(mid,up,-1,skew)}" fill="url(#{g})"/><path d="{half(mid,dn,1,skew)}" fill="url(#{g}d)"/><path d="{poly(mid)}{v}" fill="none" stroke="{V}" stroke-opacity=".42" stroke-width=".4"/></g>'
def lgrad(i,c):return grad(i,c,('linear','x1="0" y1="-6" x2="17" y2="4"'))
LEAVES=['l0','l1','l2','l3','l4']
def leafset(skew=.72,fat=1):
    return lgrad('la',L)+lgrad('lad',(L[1],L[2],L[2]))+lgrad('lb',(L[1],L[2],L[2]))+lgrad('lbd',(L[2],L[2],SD))+lgrad('lc',(Y[0],L[1],L[2]))+lgrad('lcd',(Y[1],L[2],L[2]))+\
     leafdef('l0',-2,5.4*fat,4.6*fat,'la',skew)+leafdef('l1',3,2.6*fat,5.6*fat,'la',skew)+leafdef('l2',-3.4,5.8*fat,1.7*fat,'lb',skew)+leafdef('l3',1.5,4.4*fat,5*fat,'lb',skew)+leafdef('l4',4,4.6*fat,2.4*fat,'lc',skew)
def shoot(R,x,y,a,ln,wander=.16,sag=.02,step=3):
    # a stem that wanders as it grows and gives a little to its own weight
    p=[(x,y)];t=0
    for k in range(max(3,int(ln/step))):
        t=t*.8+R.uniform(-wander,wander);a+=t+sag*math.cos(a);x+=math.cos(a)*step;y+=math.sin(a)*step;p.append((x,y))
    return p
def at(p,t):
    i=max(0,min(len(p)-1,int(t*(len(p)-1))));return p[i]
def leaves(R,p,gap,s0,s1,ids=LEAVES,t0=.04,t1=1,skip=.12,op=1,stalk=3.5):
    # alternate sides, uneven gaps, smaller and closer to the tip, hanging a little
    o='';d=0;nx=gap*R.uniform(.3,1);side=R.choice([-1,1]);n=len(p)-1
    for i in range(1,n):
        d+=math.dist(p[i-1],p[i]);t=i/n
        if d<nx or not t0<=t<=t1:continue
        nx=d+gap*R.choice([.45,.8,1,1.2,1.7])*(1.1-.35*t);side=-side
        if R.random()<skip:continue
        s=(s0+(s1-s0)*t)*R.uniform(.7,1.2);a=ang(p,i)+side*R.uniform(.55,1.35);dx,dy=math.cos(a),math.sin(a)+.35;h=math.hypot(dx,dy);dx/=h;dy/=h
        x,y=p[i];q=stalk*s;u,v=x+dx*q,y+dy*q;o+=f'<path d="M{f(x)} {f(y)}Q{f(x+dx*q*.4)} {f(y+dy*q*.7-.6)} {f(u)} {f(v)}" stroke="{S2}" stroke-width="{f(.5+.6*s)}" fill="none"/>'
        o+=use(R.choice(ids),u,v,math.degrees(math.atan2(dy,dx))+R.uniform(-14,14),s,1,s*R.choice([1,1,-1,.75,-.8]))
    return f'<g opacity="{op}">{o}</g>' if op!=1 else o
def vine(p,w0,w1):
    return ribbon(p,w0,w1,SD)+ribbon(p,w0*.62,w1*.6,S2,.18*w0,.13)+ribbon(p,w0*.2,w1*.2,SL,.34*w0,.13,.5,.75)

# ── wisteria ────────────────────────────────────────────────
def wisteria():
    R=random.Random(21);d=leafset(.8,.72)
    for i,c in enumerate(((P[0],Y[0],P[1]),(Y[0],P[1],Y[1]),(P[1],Y[1],P[2]),(Y[1],P[2],Y[2]))):d+=grad(f'w{i}',c,('radial','cx="0" cy="-1" r="5"'))
    ke=(P[1],Y[1],Y[2],Y[2])
    for i in range(4):
        # open floret, one turned aside, and a closed one
        d+=f'<g id="fa{i}"><path d="M0 1.4C-3.4 2.4-5.6-.6-4.3-2.8C-3.2-4.6-.9-4.3 0-2.9C1.1-4.5 3.4-4.3 4.3-2.5C5.4-.4 3.2 2.3 0 1.4Z" fill="url(#w{i})"/><path d="M-2 .2C-2.7 3 -1 5 .3 5.1C1.6 4.8 2.5 2.8 1.8.1Q0-1.2-2 .2Z" fill="{ke[i]}"/><path d="M-.9-.4Q.1-2.2 1-.4Q0 .3-.9-.4Z" fill="{C}" opacity=".7"/></g>'
        d+=f'<g id="fb{i}"><path d="M-1 1.6C-3.8 1-3.9-2.8-1.6-4.1C.8-4.9 2.8-2.5 2.2.1Z" fill="url(#w{i})"/><path d="M-.6 0C.6-1.2 3.6-.6 4.3 1.6C4.3 3.6 1.4 4-.2 2.6Z" fill="{ke[i]}"/></g>'
        d+=f'<path id="fc{i}" d="M0-2C-1.8-1-2 1.8-.2 3.4C1.6 2.4 1.9-.8 0-2Z" fill="url(#w{i})"/>'
    def compound(n,ln,bend):
        q=[(ln*k/16,bend*(k/16)**2) for k in range(17)];o=ribbon(q,1.1,.4,S2)
        for k in range(n):
            t=.2+.72*k/(n-1);x,y=at(q,t);a=math.degrees(ang(q,int(t*16)));s=.62*(1-.35*abs(t-.45))
            for sd in(-1,1):o+=use(R.choice(LEAVES),x,y,a+sd*(66-26*t)+R.uniform(-9,9),s*R.uniform(.85,1.1),1,s*sd*-1)
        return o+use('l0',*q[-1],math.degrees(ang(q,16)),.6)
    d+=f'<g id="p0">{compound(5,38,10)}</g><g id="p1">{compound(4,29,-6)}</g><g id="p2">{compound(6,46,17)}</g>'
    def raceme(x,y,ln,w,lean,bow,shade=0):
        q=spline([(x,y),(x+bow,y+ln*.33),(x+lean*.5-bow*.4,y+ln*.68),(x+lean,y+ln)],14);n=int(ln*w/16);items=[];o=ribbon(q,1.3,.4,S2)
        for k in range(n):
            t=((k+.5)/n)**.86;t=min(.995,max(0,t));ph=k*2.4+R.uniform(-.4,.4);z=math.sin(ph)
            env=min(1,.45+t*4)*(1-max(0,t-.2)/.8)**.8;px,py=at(q,.05+t*.95);r=w*.5*env*R.uniform(.7,1.12)
            px+=math.cos(ph)*r;py+=abs(math.cos(ph))*r*.22+R.uniform(-1,1);s=(1.12-.5*t)*(.86+.14*z)*R.uniform(.9,1.08)
            c=max(0,min(3,int(t*2.3+(1.1 if z<-.2 else 0)+shade+R.uniform(-.3,.5))))
            kind='fc' if t>.8 else ('fb' if abs(math.cos(ph))>.6 or t>.62 else 'fa')
            items.append((z,use(f'{kind}{c}',px,py,-math.cos(ph)*24+R.uniform(-12,12),s,1,s) if kind!='fb' else f'<use href="#fb{c}" transform="translate({f(px)} {f(py)}) rotate({round(math.cos(ph)*16)}) scale({"-" if math.cos(ph)<0 else ""}{s:.2f} {s:.2f})"/>'))
        return o+''.join(i for _,i in sorted(items,key=lambda i:i[0]))
    top=spline([(408,-12),(384,8),(352,12),(318,3),(276,11),(236,4),(196,8),(168,2),(146,9),(134,20)])
    side=spline([(404,-6),(386,30),(391,78),(381,122),(388,170),(380,214),(387,252),(381,290),(387,332)])
    left=spline([(-10,-8),(10,6),(30,4),(52,10),(66,7)]);lf=spline([(-8,-4),(5,24),(2,60),(8,96),(3,122)]);low=spline([(-8,214),(5,240),(2,276),(8,304)])
    back='<g opacity=".45">'+raceme(362,8,84,20,6,3,1)+raceme(314,4,44,15,-3,-2,1)+raceme(392,150,58,15,-8,2,1)+raceme(250,6,22,11,3,1,1)+'</g>'
    back+='<g opacity=".5">'+''.join(use(p,x,y,a,s) for p,x,y,a,s in[('p2',398,20,150,1),('p0',340,8,120,.9),('p1',290,8,60,.8),('p2',392,110,130,.9),('p0',386,230,100,.8)])+'</g>'
    lv=''.join(use(p,x,y,a,s) for p,x,y,a,s in[('p2',352,12,168,.8),('p0',330,6,24,.75),('p1',302,6,150,.8),('p0',262,9,12,.55),('p1',232,5,165,.75),('p1',190,8,24,.6),('p1',146,9,150,.62),('p0',387,58,140,.75),('p1',384,108,62,.7),('p0',386,176,128,.7),('p1',382,214,60,.6),('p0',385,262,118,.62),('p1',384,306,70,.6),('p0',12,6,40,.62),('p1',52,9,14,.6),('p1',4,60,62,.55),('p1',5,96,40,.45),('p1',3,264,60,.5)])
    fr=raceme(335,8,48,18,-6,-3)+raceme(286,9,30,14,3,2)+raceme(274,10,19,10,-4,-1)+raceme(206,7,24,12,-3,2)+raceme(156,6,13,8,2,0)
    fr+=raceme(386,132,54,15,-5,3)+raceme(383,214,30,11,2,-1)+raceme(386,276,46,13,-3,2)+raceme(26,4,24,12,3,1)+raceme(5,14,56,15,-2,3)+raceme(3,236,40,12,3,-1)
    fr+=raceme(353,12,62,18,-9,4)+raceme(385,6,116,25,-3,-5)
    for x,y,a in[(322,74,30),(300,58,70),(343,112,140),(358,146,20),(18,92,50)]:fr+=use('fb0',x,y,a,.6,.75)
    cu=curl(*at(top,1),1.7,20,-1)+curl(*at(top,.5),1.2,20,1,.7)+curl(*at(left,1),.3,22,1,.8)+curl(*at(side,.5),2.5,26,-1,.8)+curl(*at(lf,1),1.4,20,-1,.7)
    return svg(d,back+vine(lf,2,.7)+vine(low,1.8,.6)+vine(left,2.6,.7)+vine(side,4,1.1)+ribbon([(x+3*math.sin(i*.09),y) for i,(x,y) in enumerate(side)],1.6,.7,S2)+vine(top,5,1)+cu+lv+fr)

# ── roses ───────────────────────────────────────────────────
def rosedef(i,seed,dx,dy,sq,rot):
    # rings of ruffled petals round a heart that sits off-centre, as a rose turned a little away
    R=random.Random(seed);o=''
    for k,(r,n,sp,g) in enumerate(((12,6,.72,'r0'),(10,5,.8,'r0'),(8,5,.78,'r1'),(6,4,.92,'r2'),(4.1,3,1.1,'r3'))):
        cx,cy=dx*k/4,dy*k/4;off=R.uniform(0,6)
        for j in range(n):
            a=off+j*2*math.pi/n+R.uniform(-.12,.12);rr=r*R.uniform(.9,1.07);nt=R.uniform(-.35,.35);pt=[];rim=[]
            for m in range(9):
                u=m/4-1;e=rr*(1-.42*abs(u)**3.2)*(1+.045*math.cos((u-nt)*7));q=a+u*sp;pt.append((cx+math.cos(q)*e,cy+math.sin(q)*e))
            s=spline(pt,3);o+=f'<path d="{poly([(cx,cy)]+s,True)}" fill="url(#{g})" stroke="{Y[2]}" stroke-opacity=".38" stroke-width=".4"/><path d="{poly(s[5:-6])}" fill="none" stroke="{C}" stroke-opacity=".5" stroke-width=".45" stroke-linecap="round"/>'
    o+=f'<g transform="translate({dx} {dy})"><circle r="2.3" fill="{P[2]}"/><path d="M-1.9.3C-1.7-2.3 2-2.2 1.8.3C1.6 2.2-1 1.9-.9.2C-.8-1 .8-.9.7.2" fill="none" stroke="{Y[2]}" stroke-width=".6" stroke-linecap="round"/></g>'
    return f'<g id="{i}"><g transform="rotate({rot}) scale(1 {sq})">{o}</g></g>'
def roses():
    R=random.Random(12);d=leafset(.78,1.05)
    for i,c,r in(('r0',(P[2],P[1],P[0]),12),('r1',(Y[2],P[1],P[0]),9),('r2',(Y[2],P[2],P[0]),7),('r3',(Y[2],P[2],P[1]),4.6)):d+=grad(i,c,('radial',f'cx="0" cy="0" r="{r}"'))
    d+=grad('r4',(P[0],P[1],P[2]),('linear','x1="-3" y1="-12" x2="4" y2="1"'))+grad('r5',(P[1],P[2],Y[2]),('linear','x1="-3" y1="-12" x2="4" y2="1"'))
    d+=rosedef('ra',3,.4,.3,1,0)+rosedef('rc',8,2.6,-1.6,.86,24)+rosedef('rd',15,-2.6,2.4,.74,-30)
    sep=f'<path d="M0 1.4C-3 1.4-5.4-.6-6.6-3.4Q-3.6-2.6-2-1Q-1.6-3.2 0-5Q1.6-3.2 2-1Q3.8-2.8 6.4-3.2C5.4-.4 3 1.4 0 1.4Z" fill="{S2}"/><path d="M0 1.2Q-1-1.8 0-4.4Q1-1.8 0 1.2Z" fill="{L[0]}" opacity=".7"/><ellipse cy="1.6" rx="1.7" ry="1.5" fill="{L[2]}"/>'
    # half open from the side, a bud showing colour, a tight green one
    d+=f'<g id="rh"><path d="M-6.4-8.6C-5.4-13.4 5.4-13.6 6.6-9C6-5 -5.6-4.6-6.4-8.6Z" fill="url(#r5)"/><path d="M-3.6-9.6C-2-12 3.2-11.8 3.6-9.6C2.8-7.8-1.4-7.8-1.2-9.4C-.8-10.6 1.4-10.4 1.2-9.4" fill="{P[2]}" stroke="{P[0]}" stroke-opacity=".7" stroke-width=".5"/><path d="M-.4 0C-6.4-.4-9.4-5.6-7.2-10.4Q-6-8.4-3-7.8C1-6.6 2.6-3 -.4 0Z" fill="url(#r4)"/><path d="M0 0C5.8-.2 9.6-5 7.4-11Q5.6-8.4 2-7.4C-2.4-6-3.6-2.6 0 0Z" fill="url(#r4)" stroke="{P[2]}" stroke-opacity=".5" stroke-width=".4"/><path d="M7.4-11Q5.6-8.4 2-7.4" fill="none" stroke="{C}" stroke-opacity=".6" stroke-width=".6"/>{sep}</g>'
    d+=f'<g id="rb"><path d="M0 0C-4.2-1.6-4-7.4.4-11C4-7.4 4.2-1.6 0 0Z" fill="url(#r4)"/><path d="M.4-11C-1.6-7.4-1.4-4 1.4-.8C3.6-3.6 3.4-7.6.4-11Z" fill="url(#r5)"/>{sep}</g><g id="rg"><path d="M0 0C-2.6-1-2.4-5 0-7.4C2.4-5 2.6-1 0 0Z" fill="{L[1]}"/><path d="M0-7.4C-.8-5-.6-2 .4-.4C1.6-2 1.6-5 0-7.4Z" fill="{P[2]}"/><ellipse cy=".6" rx="1.3" ry="1.2" fill="{L[2]}"/></g>'
    top=spline([(410,-14),(386,10),(352,17),(316,6),(274,15),(238,5),(204,3),(176,12),(160,9)])
    side=spline([(406,-8),(382,38),(390,88),(376,130),(388,174),(383,222),(376,262),(386,304),(382,344)])
    s2=spline([(398,8),(392,52),(379,92),(388,136),(378,176),(386,214)])
    left=spline([(-10,-10),(12,8),(38,3),(64,12),(84,9)]);lf=spline([(-8,-2),(8,30),(2,64),(9,92)]);low=spline([(-8,206),(6,236),(1,272),(9,306),(5,340)])
    sh=[];br='';lv='';tips=''
    def side_shoot(p,t,a,ln,w,tip=None,s=.7,ls=.62,sag=.05):
        nonlocal br,lv,tips
        x,y=at(p,t);q=shoot(R,x,y,a,ln,.09,sag);br+=vine(q,w,.6);lv+=leaves(R,q,8.5,ls,ls*.6,t0=.1)
        if tip:e=q[-1];tips+=use(tip,*e,math.degrees(ang(q,len(q)-1))+90+R.uniform(-12,12),s)
    for a in[(top,.3,1.9,42,1.4,'rb',.85),(top,.42,2.5,30,1.1,'rg',.8),(top,.6,1.3,20,1,'rg',.75),(top,.74,2.7,22,1,'rb',.62),(top,.17,1.7,72,1.7,'rh',.88),(side,.3,2.4,42,1.4,'rb',.8),(side,.56,2.2,24,1,'rg',.8),(side,.78,2,22,1,'rb',.6),(left,.45,1.4,20,1,'rb',.6),(lf,.55,.9,14,.8,'rg',.65),(low,.5,1,14,.8,'rg',.6)]:side_shoot(*a)
    back=leaves(R,top,7,1.05,.6,op=.4)+leaves(R,side,7,1,.7,op=.4)+leaves(R,s2,9,1,.7,op=.4)
    back+='<g opacity=".5">'+use('rc',346,34,80,.8)+use('rd',392,96,10,.8)+use('rc',250,16,0,.45)+'</g>'
    lv+=leaves(R,top,8,.95,.55)+leaves(R,side,9,.85,.6)+leaves(R,left,9,.6,.42)+leaves(R,lf,10,.55,.42)+leaves(R,low,10,.55,.42)
    # leaves tucked close round the big ones, so they sit in the bush and not on it
    col=''
    for x,y,r,s in[(374,24,22,1.15),(338,16,13,.9),(382,68,13,.9),(224,8,7,.6),(385,172,10,.75),(14,14,9,.7)]:
        for k in range(6):
            a=k*1.05+R.uniform(-.35,.35);col+=use(R.choice(LEAVES),x+math.cos(a)*r*.62,y+math.sin(a)*r*.62,math.degrees(a)+R.uniform(-22,22),s*R.uniform(.7,1.05))
    fr=''
    for i,x,y,s,r in[('rd',338,15,1.02,14),('rc',382,66,1.08,120),('ra',352,33,.66,40),('rd',300,10,.62,-20),('rc',287,17,.44,60),('rc',224,8,.58,200),('rc',385,170,.86,0),('rd',377,186,.52,60),('rd',380,256,.66,10),('rc',384,318,.5,90),('rc',14,13,.74,30),('rd',2,30,.5,80),('rc',4,250,.56,10),('rd',8,308,.4,0),('ra',374,23,1.72,14)]:fr+=use(i,x,y,r,s)
    for x,y,a in[(330,92,30),(312,70,100),(350,128,200),(24,74,40)]:fr+=f'<path d="M0 0C-2.6-1-2.8-4 0-5C2.8-4 2.4-1 0 0Z" fill="url(#r4)" opacity=".7" transform="translate({x} {y}) rotate({a}) scale(.9)"/>'
    cu=curl(*at(top,1),2.6,22,-1,.8)+curl(*at(side,.44),2.6,24,-1,.8)+curl(*at(left,1),.4,20,1,.8)+curl(*at(lf,1),1.2,22,-1,.7)
    return svg(d,back+vine(lf,2.2,.8)+vine(low,2,.7)+vine(left,2.8,.8)+vine(s2,2,.8)+vine(side,3.8,1.2)+vine(top,4.6,1.1)+br+cu+lv+tips+col+fr)

# ── moonflowers: big round trumpets that open at night, furled buds, heart leaves, a few lights ──
def moon():
    R=random.Random(31)
    d=lgrad('la',L)+lgrad('lad',(L[1],L[2],L[2]))+lgrad('lb',(L[1],L[2],L[2]))+lgrad('lbd',(L[2],L[2],SD))
    for i,u,v,g in(('l0',1,1,'la'),('l1',.5,1.05,'la'),('l2',1.05,.35,'lb'),('l3',.9,.95,'lb')):
        up=f'M0 0C-4.6 {f(-3*u)}-3.4 {f(-10*u)} 3 {f(-9.6*u)}C9 {f(-9*u)} 13 {f(-3.6*u)} 21 .6Q10-.8 0 0Z';dn=f'M0 0C-4.6 {f(3*v)}-3.4 {f(10*v)} 3 {f(9.6*v)}C9 {f(9*v)} 13 {f(4*v)} 21 .6Q10-.8 0 0Z'
        d+=f'<g id="{i}"><path d="{up}" fill="url(#{g})"/><path d="{dn}" fill="url(#{g}d)"/><path d="M0 0Q10-.8 20 .5M1 0Q0 {f(-4*u)} 2 {f(-7.4*u)}M1 0Q0 {f(4*v)} 2 {f(7.4*v)}M4-.3Q6 {f(-4*u)} 9.6 {f(-5.4*u)}M4-.3Q6 {f(4*v)} 9.6 {f(5.4*v)}M10-.5L14 {f(-2.6*u)}M10-.5L14 {f(2.6*v)}" fill="none" stroke="{V}" stroke-opacity=".45" stroke-width=".45"/></g>'
    ids=['l0','l1','l2','l3']
    d+=grad('m0',(C,P[0],P[1]),('radial','cx="0" cy="0" r="12.5"'))+grad('m1',(P[0],P[1],P[2]),('linear','x1="0" y1="-10" x2="0" y2="9"'))+f'<radialGradient id="gl"><stop offset="0" stop-color="{C}" stop-opacity=".95"/><stop offset=".25" stop-color="{G}" stop-opacity=".45"/><stop offset="1" stop-color="{G}" stop-opacity="0"/></radialGradient><radialGradient id="ha"><stop offset=".3" stop-color="{P[1]}" stop-opacity=".42"/><stop offset="1" stop-color="{P[1]}" stop-opacity="0"/></radialGradient>'
    def face(seed,dx,dy):
        r=random.Random(seed);e=[]
        for k in range(30):
            a=k*2*math.pi/30;e.append((math.cos(a)*(10.6+.75*math.cos(5*a)+r.uniform(-.28,.28)),math.sin(a)*(10.6+.75*math.cos(5*a)+r.uniform(-.28,.28))))
        o=f'<path d="{poly(spline(e+[e[0]],3),True)}" fill="url(#m0)" stroke="{P[1]}" stroke-opacity=".7" stroke-width=".4"/>'
        for k in range(5):
            a=k*2*math.pi/5;m=lambda q,w:(f(math.cos(q)*w),f(math.sin(q)*w));x,y=m(a,10.8);x1,y1=m(a-.3,5);x2,y2=m(a+.3,5)
            o+=f'<path d="M{dx} {dy}Q{x1} {y1} {x} {y}Q{x2} {y2} {dx} {dy}Z" fill="{C}" opacity=".62"/><path d="M{dx} {dy}L{x} {y}" stroke="{P[2]}" stroke-opacity=".35" stroke-width=".4"/>'
            x,y=m(a+.63,8.8);o+=f'<path d="M{dx} {dy}L{x} {y}" stroke="{P[2]}" stroke-opacity=".22" stroke-width="1.1" stroke-linecap="round"/>'
        o+=f'<circle cx="{dx}" cy="{dy}" r="2.3" fill="{P[2]}" opacity=".55"/><circle cx="{dx}" cy="{dy}" r="1.4" fill="{G}"/>'
        return o+''.join(f'<circle cx="{f(dx+1.5*math.cos(k*1.3))}" cy="{f(dy+1.5*math.sin(k*1.3))}" r=".5" fill="{C}"/>' for k in range(5))
    tube=lambda x,y:f'<path d="M-3 0L{x-1.2} {y}L{x+1.2} {y}L3 0Z" fill="url(#m1)"/><path d="M{x-1.8} {y-2.6}Q{x} {y+2.6} {x+1.8} {y-2.6}Q{x} {y-1} {x-1.8} {y-2.6}Z" fill="{S2}"/>'
    d+=f'<g id="ma"><circle r="18" fill="url(#ha)"/>{face(1,0,0)}</g><g id="mb"><circle r="17" fill="url(#ha)"/>{tube(0,14)}<g transform="scale(1 .66)">{face(2,0,2.6)}</g></g>'
    # side on, the trumpet's outside; and the furled bud with its twist
    d+=f'<g id="ms"><path d="M-10-8.6C-6-11.8 6-11.8 10-8.4C6-5.6-6-5.4-10-8.6Z" fill="{P[0]}"/><path d="M-10-8.6C-6-6 6-5.8 10-8.4C6.4-4.4 2.6-1.6 1.5 8H-1.5C-2.6-1.6-6-4.2-10-8.6Z" fill="url(#m1)"/><path d="M-4.6-6.8Q-1.2-3-.6 6M4.8-6.8Q1.2-3 .6 6M0-6.2V6" stroke="{C}" stroke-opacity=".5" stroke-width=".5" fill="none"/><path d="M-2.4 4.6Q0 10.8 2.4 4.6Q0 7-2.4 4.6Z" fill="{S2}"/></g>'
    d+=f'<g id="mu"><path d="M0-14C-1.4-10-3.6-7-2.6-3L-1 7H1L2.6-3C3.6-7 1.2-10 0-14Z" fill="url(#m1)"/><path d="M0-13.6Q-2.6-6 2.4-4M.7-11Q3-5.4-2.4-3M-2.6-5.6Q-1.4 0 1.2 2" stroke="{C}" stroke-opacity=".75" stroke-width=".6" fill="none"/><path d="M-2.2 4Q0 9.8 2.2 4Q0 6.2-2.2 4Z" fill="{S2}"/></g>'
    d+=f'<g id="lamp"><circle r="11" fill="url(#gl)"/><path d="M0-3.6C-2.6-2-2.6 2 0 3.6C2.6 2 2.6-2 0-3.6Z" fill="{C}"/></g>'
    top=spline([(408,-10),(380,14),(346,5),(312,17),(272,6),(232,4),(206,14),(186,5),(150,8),(122,3),(104,12)])
    t2=spline([(404,14),(364,2),(330,16),(296,3),(262,15),(238,10)])
    side=spline([(404,-6),(379,36),(392,80),(374,124),(389,170),(378,208),(387,254),(378,296),(386,338)]);s2=spline([(396,20),(394,66),(378,98),(390,138),(380,184),(388,226)])
    left=spline([(-10,-8),(8,10),(34,2),(54,9)]);lf=spline([(-8,0),(7,34),(1,72),(9,104),(6,134)]);low=spline([(-8,226),(7,256),(1,290),(8,322)])
    back=leaves(R,t2,11,.95,.6,ids,op=.38)+leaves(R,side,10,.95,.7,ids,op=.38)
    br='';tp='';lv=''
    def sh(p,t,a,ln,tip,s,rot=0,sag=.05):
        nonlocal br,tp,lv
        x,y=at(p,t);q=shoot(R,x,y,a,ln,.13,sag);br+=vine(q,1.2,.6);lv+=leaves(R,q,12,.55,.36,ids,t0=.15,t1=.85);e=q[-1];an=ang(q,len(q)-1)
        if tip=='lamp':tp+=use('lamp',e[0],e[1]+3,0,s)
        elif tip:tp+=use(tip,e[0]+math.cos(an)*7*s,e[1]+math.sin(an)*7*s,math.degrees(an)+90+rot,s)
        else:tp+=curl(*e,an,18,1,.7)
    for a in[(top,.26,2.1,46,'ms',.66),(top,.2,1.5,88,'lamp',1),(top,.36,2.2,30,'mu',.72),(top,.42,1.3,34,'lamp',.8),(top,.64,2,14,'mu',.55),(top,.84,1.2,18,'lamp',.65),(side,.36,2.5,34,'mu',.8),(side,.44,1.9,44,'lamp',.85),(side,.7,2.2,20,'mu',.6),(left,.5,1.2,18,'mu',.55),(lf,.6,1,22,'lamp',.6),(low,.4,1.1,14,'mu',.5)]:sh(*a)
    lv+=leaves(R,top,10,.95,.5,ids,skip=.08)+leaves(R,side,11,.85,.6,ids)+leaves(R,left,10,.62,.42,ids)+leaves(R,lf,12,.55,.38,ids)+leaves(R,low,12,.55,.38,ids)
    for x,y,a,s in[(372,30,120,1.25),(358,14,190,1.1),(388,40,80,1.15),(300,14,60,.9),(382,150,150,1),(8,16,70,.8)]:lv+=use(R.choice(ids),x,y,a,s)
    fr=''
    for i,x,y,s,r in[('mb',334,18,.95,-24),('mb',382,72,1.02,28),('ma',302,11,.6,12),('mb',212,12,.56,16),('ma',385,158,.82,30),('ms',374,178,.6,-150),('mb',382,250,.66,-14),('ma',382,306,.48,0),('mb',10,14,.68,-20),('ma',4,52,.42,0),('ma',4,272,.5,20),('mb',138,8,.44,-10),('ma',370,24,1.5,8)]:fr+=use(i,x,y,r,s)
    cu=curl(*at(top,1),1.8,26,-1,.8)+curl(*at(t2,1),2.8,24,-1,.7)+curl(*at(top,.55),1.1,26,1,.7)+curl(*at(side,.28),2.7,32,-1,.8)+curl(*at(side,.6),2.3,28,1,.7)+curl(*at(left,1),.4,22,1,.7)+curl(*at(lf,1),1.3,22,-1,.7)
    return svg(d,back+vine(lf,1.8,.6)+vine(low,1.7,.6)+vine(left,2,.6)+vine(t2,1.8,.6)+vine(s2,1.7,.6)+cu+vine(side,2.8,.9)+vine(top,3.2,.8)+br+lv+tp+fr)

# ── blossom: a woody branch, five-petalled blossom in clusters, petals falling ──
def blossom():
    R=random.Random(5)
    d=leafset()+grad('c0',(P[1],P[0],C),('radial','cx="0" cy="0" r="8.5"'))+grad('c1',(P[2],P[1],P[0]),('radial','cx="0" cy="0" r="8.5"'))
    for g in(0,1):
        pe=''.join(f'<path d="M0 0C-4.4-2.4-4.6-7.4-1.5-8.6Q-.5-8.8 0-7.7Q.5-8.8 1.5-8.6C4.6-7.4 4.4-2.4 0 0Z" fill="url(#c{g})" stroke="{P[2]}" stroke-opacity=".3" stroke-width=".3" transform="rotate({72*i})"/>' for i in range(5))
        st=''.join(f'<g transform="rotate({40*i+9})"><path d="M0-1V-{3.6+i%3*.5}" stroke="{P[2]}" stroke-width=".35"/><circle cy="-{3.9+i%3*.5}" r=".5" fill="{G}"/></g>' for i in range(9))
        d+=f'<g id="cb{g}">{pe}<circle r="1.3" fill="{P[2]}" opacity=".7"/>{st}</g>'
    d+=f'<path id="pl" d="M0 0C-3-1.6-3-5.4-.8-6.2L0-5.4L.8-6.2C3-5.4 3-1.6 0 0Z" fill="url(#c0)"/><g id="bt"><circle cy="1.6" r="2.1" fill="url(#c1)"/><path d="M-1.6.4Q0-1.4 1.6.4Q0 1.2-1.6.4Z" fill="{L[2]}"/></g>'
    B1,B2,B3='#4a3440','#6d4f5c','#9a7683'
    def branch(p,a,b):return ribbon(p,a,b,B1)+ribbon(p,a*.72,b*.7,B2,.35,.5)+ribbon(p,a*.22,b*.2,B3,.8,.37,1,.8)
    top=spline([(406,-10),(372,8),(334,14),(296,8),(258,18),(222,12),(188,18),(150,9),(112,15),(74,8)])
    side=spline([(400,-4),(386,36),(379,74),(386,112),(376,150),(383,186),(378,214)])
    left=spline([(-10,-4),(14,10),(44,8),(70,16)]);lf=spline([(-6,4),(7,34),(3,64),(9,92)])
    low=spline([(398,250),(380,278),(384,310),(378,342)]);lo=spline([(-8,240),(8,266),(4,296),(9,326)])
    tw=[(top[30],(322,44)),(top[56],(246,40)),(top[86],(176,36)),(top[112],(104,33)),(side[20],(354,72)),(side[46],(356,136)),(side[66],(362,196)),(lf[16],(17,58))]
    b='';cl=[]
    for (x,y),(u,v) in tw:
        q=spline([(x,y),((x+u)/2+3,(y+v)/2-4),(u,v)],8);b+=branch(q,1.7,.6);cl+=[(u,v,.62),q[8]+(.5,)]
    b+=branch(left,3,1)+branch(lf,2.4,.7)+branch(low,2,.7)+branch(lo,2,.7)+branch(side,4.2,.9)+branch(top,5.4,.9)
    for q,step in((top,11),(side,12),(left,11),(lf,13),(low,13),(lo,13)):
        for i in range(5,len(q),step):x,y=q[i];cl.append((x+R.uniform(-3,3),y+R.uniform(-2,5),R.uniform(.55,.8)))
    lv='';fr=''
    d+=f'<g id="cs"><path d="M0 0C-5.6-.6-8-4-6.6-7Q-4.6-7.6-3-5.8Q-2.6-8.6 0-9Q2.6-8.6 3-5.8Q4.6-7.6 6.6-7C8-4 5.6-.6 0 0Z" fill="url(#c1)"/><path d="M0 0C-3.6-1.8-3.8-5.8-1-7.4L0-6.6L1-7.4C3.8-5.8 3.6-1.8 0 0Z" fill="url(#c0)"/><path d="M-2-6.6L-3-9.6M0-7V-10.6M2-6.6L3.2-9.4" stroke="{P[2]}" stroke-width=".35"/><circle cx="-3" cy="-9.8" r=".5" fill="{G}"/><circle cy="-10.8" r=".5" fill="{G}"/><circle cx="3.2" cy="-9.6" r=".5" fill="{G}"/><path d="M-2.4-.6Q0 2.6 2.4-.6Q0-2.2-2.4-.6Z" fill="{SD}"/></g><radialGradient id="bg"><stop offset="0" stop-color="{P[1]}" stop-opacity=".34"/><stop offset="1" stop-color="{P[1]}" stop-opacity="0"/></radialGradient>'
    back=''
    for x,y,s in cl:
        s*=R.choice([.7,.9,1,1.15,1.3]);bare=R.random()<.16
        if R.random()<.4:back+=use(R.choice(['cb0','cb1','cs']),x+R.uniform(-6,6),y+R.uniform(-5,3),R.uniform(0,360),s*.9,.5)
        for k in range(R.choice([1,2,3])):lv+=use(R.choice(LEAVES),x,y,R.uniform(20,160),R.uniform(.3,.55),.95)
        # buds and side-on blossom hang on stalks from the same spot
        for k in range(R.choice([0,1,2]) if not bare else 2):
            u,v=x+R.uniform(-9,9),y+R.uniform(7,13);fr+=f'<path d="M{f(x)} {f(y)}Q{f(x+(u-x)*.2)} {f(y+(v-y)*.7)} {f(u)} {f(v)}" fill="none" stroke="{SD}" stroke-width=".7"/>'
            fr+=use('cs',u,v,180+(x-u)*3,s*.8) if R.random()<.45 else use('bt',u,v,(x-u)*3,s*1.05)
        if not bare:
            for k in range(R.choice([1,1,2,3])):fr+=use(R.choice(['cb0','cb0','cb1']),x+R.uniform(-6,6),y+R.uniform(-4,5),R.uniform(0,72),s*R.uniform(.7,1.1),1,s*R.uniform(.62,1.05))
    fr+='<ellipse cx="372" cy="22" rx="44" ry="34" fill="url(#bg)"/>'
    for i,x,y,s,r in[('cs',330,28,1.1,200),('cb1',356,38,1.0,10),('cb0',336,16,.95,40),('cb0',386,44,1.25,14),('cb1',352,18,1.2,50),('cb0',374,18,1.75,14)]:fr+=use(i,x,y,r,s)
    for x,y in[(338,84),(318,64),(344,118),(292,46),(352,166),(262,44),(20,108),(12,176),(328,140),(364,232),(306,98)]:fr+=use('pl',x,y,R.uniform(0,360),R.uniform(.4,.85),.8,R.uniform(.3,.8))
    return svg(d,back+lv+b+fr)

# ── bells: arching sprays of hanging bells, long blade leaves ──
def bells():
    R=random.Random(9)
    d=leafset()+grad('b0',(P[0],P[1],P[2]),('linear','x1="0" y1="0" x2="0" y2="10"'))+grad('b1',(Y[0],Y[1],Y[2]),('linear','x1="0" y1="0" x2="0" y2="10"'))
    for g in(0,1):
        d+=f'<g id="be{g}"><path d="M-1.6 9.4Q0 11 1.6 9.4" fill="none" stroke="{G}" stroke-width=".8"/><circle cx="0" cy="10.4" r=".8" fill="{G}"/><path d="M0 0C3.6.2 3.4 5 5.4 9.2Q4.4 8.6 3.6 9.8Q2.6 8.4 1.8 9.8Q.9 8.6 0 10Q-.9 8.6-1.8 9.8Q-2.6 8.4-3.6 9.8Q-4.4 8.6-5.4 9.2C-3.4 5-3.6.2 0 0Z" fill="url(#b{g})"/><path d="M-1.6 1.6C-2.4 4-2.2 6-3.2 8.2" fill="none" stroke="{C}" stroke-opacity=".65" stroke-width=".8" stroke-linecap="round"/><path d="M1.2 1.4C2 4 1.8 6 2.4 8.6" fill="none" stroke="{P[2]}" stroke-opacity=".5" stroke-width=".5"/><path d="M-1.8 1Q0-1.4 1.8 1Q0 1.9-1.8 1Z" fill="{S2}"/></g>'
    d+=f'<g id="bl"><path d="M0 0C8-6 24-7 40 3C26 2 10 5 0 0Z" fill="url(#lf)"/><path d="M1 0C12-3 26-3 39 2.6M4 1C14 0 24 0 33 1.6" fill="none" stroke="{V}" stroke-opacity=".45" stroke-width=".5"/></g>'
    d+=f'<g id="bb"><path d="M0 0C2.6.6 2.6 5 0 6.6C-2.6 5-2.6.6 0 0Z" fill="url(#b1)"/><path d="M-.9 1.4Q-1.5 3.2-.7 4.8" fill="none" stroke="{C}" stroke-opacity=".6" stroke-width=".6"/><path d="M-1.5.9Q0-1.2 1.5.9Q0 1.7-1.5.9Z" fill="{S2}"/></g><g id="bo"><use href="#be0"/><path d="M-3.6 9.4Q-5.6 8.4-7 9.6Q-6.2 7.6-4.4 7.4ZM3.6 9.4Q5.6 8.4 7 9.6Q6.2 7.6 4.4 7.4Z" fill="{P[0]}"/></g>'
    top=spline([(402,-2),(366,14),(324,6),(282,14),(240,6),(198,13),(156,6),(112,13),(68,6),(28,13),(-8,4)])
    side=spline([(400,2),(383,42),(387,88),(377,134),(385,180),(378,226),(385,272),(379,316)])
    left=spline([(-8,6),(7,38),(3,76),(8,112),(4,142)]);low=spline([(-6,222),(7,250),(2,284),(9,316),(4,346)])
    lv='';fr=''
    def spray(x,y,dx,dy,n,s):
        nonlocal fr
        q=spline([(x,y),(x+dx*.45,y-3+dy*.12),(x+dx*.85,y+dy*.45),(x+dx,y+dy)],10)
        fr+=ribbon(q,1.4,.5,S1)
        for k in range(n):
            i=int(5+(len(q)-6)*min(1,max(0,(k+(R.uniform(-.25,.25) if 0<k<n-1 else 0))/max(1,n-1))));px,py=q[i];z=s*(1.1-.5*k/n);dr=3+3*(1-k/n)
            fr+=f'<path d="M{f(px)} {f(py)}Q{f(px+1)} {f(py+dr*.4)} {f(px)} {f(py+dr)}" fill="none" stroke="{S1}" stroke-width=".6"/>'+use('bb' if k>n-2.5 and n>4 or k==n-1 else R.choice(['be0','be1','bo']),px,py+dr,R.uniform(-15,13)+(px-x)*.12,z*R.uniform(.85,1.12))
    for i,a,z in[(12,150,.75),(26,170,.6),(44,20,.6),(62,165,.5),(82,15,.5),(104,165,.5),(124,20,.5),(20,60,.7)]:x,y=top[i];lv+=use('bl',x,y,a,z)
    for i,a in[(14,110),(34,70),(52,115),(74,65),(90,105)]:x,y=side[i];lv+=use('bl',x,y,a,.62)
    for q in(left,low):
        for i,a in[(12,70),(34,100)]:x,y=q[i];lv+=use('bl',x,y,a,.4)
    for t in[(392,16,-48,70,7,1),(340,8,-30,46,6,.8),(388,120,-34,54,5,.8),(262,8,-20,24,4,.6)]:spray(*t)
    back=f'<g opacity=".38">{fr}</g>';fr=''
    for t in[(388,4,-62,52,8,1.25),(392,10,-34,100,8,1.2),(352,10,-40,34,5,.92),(338,10,-22,58,6,.8),(286,12,-40,15,5,.66),(270,12,-14,28,4,.62),(196,12,-26,17,4,.62),(120,12,-34,9,4,.5),(104,12,-12,20,3,.56),(-2,4,26,40,5,.85),(2,24,12,40,4,.6),(388,92,-30,60,6,.88),(386,186,-14,50,5,.7),(382,238,-22,30,4,.6),(388,276,-12,50,5,.7),(-4,232,14,48,5,.7)]:spray(*t)
    lv=leaves(R,top,17,.62,.42,t0=.2)+leaves(R,side,15,.6,.42)+lv
    cu=''.join(curl(*q[i],a,z,t,.8) for q,i,a,z,t in((top,58,1.4,20,1),(top,88,1.9,16,-1),(side,60,2.6,26,-1),(left,-1,1.4,24,-1)))
    return svg(d,back+ribbon(left,2.2,.7,S2)+ribbon(low,2.2,.7,S2)+twist(side,2.8,1,1.6)+twist(top,3,1.3,1.6)+lv+cu+fr)

STYLES = {"wisteria": wisteria, "roses": roses, "moonflower": moon,
          "blossom": blossom, "bells": bells}


def colours(svg):
    return re.findall("#[0-9a-f]{6}", svg)


def main(garden, out):
    base = colours((garden / "frame-lavender.svg").read_text())
    drawn = {name: draw() for name, draw in STYLES.items()}
    for frame in sorted(garden.glob("frame-*.svg")):
        theirs = colours(frame.read_text())
        if len(theirs) != len(base):
            sys.exit(f"{frame.name} isn't frame-lavender.svg recoloured")
        swap = dict(zip(base, theirs))
        for name, art in drawn.items():
            (out / f"vine-{name}-{frame.stem[6:]}.svg").write_text(
                re.sub("#[0-9a-f]{6}", lambda m: swap.get(m[0], m[0]), art))


if __name__ == "__main__":
    main(Path(sys.argv[1]), Path(sys.argv[2]))
