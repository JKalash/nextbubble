import math, random, sys
def arc(cx,cy,r,a0,a1):
    x0,y0=cx+r*math.sin(a0),cy-r*math.cos(a0)
    x1,y1=cx+r*math.sin(a1),cy-r*math.cos(a1)
    large=1 if a1-a0>math.pi else 0
    return f"M{x0:.2f} {y0:.2f}A{r} {r} 0 {large} 1 {x1:.2f} {y1:.2f}"
def mark(seed, ink="#1B1A1F", ridge="#0D6B58", accent="#C96F43", anim=True, cls="pm"):
    rnd=random.Random(seed)
    out=[]
    cx=cy=100
    # data rings: 3 rings, 40 slots each; slot 0 reserved for finder gap
    rings=[(93,5.2,40),(82,5.2,36),(71,5.2,32)]
    data=[]
    for ri,(r,w,n) in enumerate(rings):
        step=2*math.pi/n
        bits=[rnd.random()<0.55 for _ in range(n)]
        bits[0]=False
        i=1; segs=[]
        while i<n:
            if bits[i]:
                j=i
                while j+1<n and bits[j+1] and j-i<3: j+=1
                a0=i*step+step*0.22; a1=(j+1)*step-step*0.22
                segs.append(f'<path d="{arc(cx,cy,r,a0,a1)}"/>')
                i=j+1
            else: i+=1
        data.append(f'<g class="{cls}r{ri}" fill="none" stroke="{ink}" stroke-width="{w}" stroke-linecap="round">'+"".join(segs)+'</g>')
    # finder: accent dot at top of outer ring
    finder=f'<circle cx="100" cy="{100-93}" r="4.6" fill="{accent}"/>'
    # ridges: fingerprint-like wavy loops
    loops=[]
    k=rnd.choice([5,6,7]); ph=rnd.random()*6.28
    for li in range(6):
        r0=57-li*5.3; amp=0.9+rnd.random()*0.7; kk=k+(li%2)
        pts=[]
        for t in range(0,121):
            th=t/120*2*math.pi
            rr=r0+amp*math.sin(kk*th+ph+li*0.7)+0.5*math.sin(3*th+li)
            pts.append(f"{cx+rr*math.sin(th):.2f} {cy-rr*math.cos(th):.2f}")
        # break each loop once for fingerprint feel
        cut=rnd.randint(8,110); gap=7
        seq=pts[cut+gap:]+pts[1:cut]
        loops.append(f'<path d="M{" L".join(seq)}"/>')
    ridges=f'<g class="{cls}f" fill="none" stroke="{ridge}" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">'+"".join(loops)+'</g>'
    # centre: two bubbles (app glyph)
    centre=(f'<circle cx="100" cy="100" r="21" fill="{ink}"/>'
            f'<rect x="87" y="88.5" width="17" height="12" rx="6" fill="#F6F2EA"/>'
            f'<rect x="96" y="99.5" width="17" height="12" rx="6" fill="#5FC3A8"/>')
    return "".join(data)+finder+ridges+centre
if __name__=="__main__":
    print(mark(sys.argv[1]))
