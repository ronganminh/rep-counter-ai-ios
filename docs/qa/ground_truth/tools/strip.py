import sys, cv2, numpy as np
from PIL import Image, ImageDraw
video, out, times = sys.argv[1], sys.argv[2], [float(x) for x in sys.argv[3].split(',')]
span = float(sys.argv[4]) if len(sys.argv)>4 else 4.0
n = int(sys.argv[5]) if len(sys.argv)>5 else 8
H=260
cap=cv2.VideoCapture(video)
rows=[]
for t0 in times:
    cells=[]
    for k in range(n):
        t=t0-span/2+span*k/(n-1)
        cap.set(cv2.CAP_PROP_POS_MSEC, max(0,t)*1000)
        ok,f=cap.read()
        if not ok: f=np.zeros((H,int(H*9/16),3),np.uint8)
        h,w=f.shape[:2]; f=cv2.resize(f,(int(w*H/h),H))
        im=Image.fromarray(cv2.cvtColor(f,cv2.COLOR_BGR2RGB))
        d=ImageDraw.Draw(im); d.rectangle([0,0,im.width,18],fill=(0,0,0)); d.text((3,3),f"{int(t//60):02d}:{t%60:05.2f}",fill=(255,255,0))
        cells.append(im)
    W=sum(c.width for c in cells)+4*(n-1)
    row=Image.new('RGB',(W,H+22),(40,40,40)); x=0
    for c in cells: row.paste(c,(x,22)); x+=c.width+4
    ImageDraw.Draw(row).text((3,4),f"t0={t0:.1f}s ({int(t0//60):02d}:{t0%60:05.2f})",fill=(255,255,255))
    rows.append(row)
W=max(r.width for r in rows); Hh=sum(r.height for r in rows)
sheet=Image.new('RGB',(W,Hh),(40,40,40)); y=0
for r in rows: sheet.paste(r,(0,y)); y+=r.height
sheet.save(out,quality=85); print(out, sheet.size)
