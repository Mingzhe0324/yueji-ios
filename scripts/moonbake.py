# Bakes the moon's phases for the asset catalogue: NASA's photographs, turned so the light comes from the lower left as in
# the app's icon, toned in the app's gold over a sky-coloured night side. One set per appearance.
#
# Source: NASA's Scientific Visualization Studio, "Moon Phase and Libration, 2024", https://svs.gsfc.nasa.gov/5187, frames
# 730x730_1x1_30p, moon.0252 (new) to moon.0594 (full), every eleventh; each cut to the moon's disc at 640 x 640 pixels and
# saved as moon00.jpg to moon31.jpg.
#
# python scripts/moonbake.py FOLDER_WITH_THE_CUT_FRAMES [JPEG_QUALITY]
from PIL import Image, ImageDraw, ImageFilter, ImageChops
import os, json, sys
src=os.path.join(sys.argv[1],''); cat='YueJi/Assets.xcassets/Moon/'
SIZE=330; W=640; Q=int(sys.argv[2]) if len(sys.argv)>2 else 80
def column(a,b):
    g=Image.new('RGB',(1,W))
    for y in range(W):
        t=y/(W-1); g.putpixel((0,y),tuple(round(a[k]+(b[k]-a[k])*t) for k in range(3)))
    return g.resize((W,W))
night={'l':column((213,220,241),(180,190,223)),'d':column((54,60,96),(25,28,51))}
lo,hi=(214,160,84),(255,246,222)
lut=[]
for k in range(3): lut+=[round(lo[k]+(hi[k]-lo[k])*min(1,(v/235)**0.9)) for v in range(256)]
alpha=[min(255,round(255*max(0,(v-14))/70)) for v in range(256)]
# The night side isn't flat: the seas show faintly, as in earthshine, and the edge falls away like a ball's.
full=Image.open(src+'moon31.jpg').convert('L').crop((4,4,636,636)).resize((W,W),Image.LANCZOS).rotate(-142,resample=Image.BICUBIC).filter(ImageFilter.GaussianBlur(3))
ball=Image.new('L',(W,W),0); px=ball.load()
for y in range(W):
    for x in range(W):
        r=((x-W/2)**2+(y-W/2)**2)**.5/(W/2); px[x,y]=round(255*max(0,min(1,(r-.55)/.45))**2)
for k,(amount,edge) in {'l':(16,(158,170,212)),'d':(15,(16,18,36))}.items():
    base=night[k]; tex=full.point([max(0,min(255,round(128+(v-165)*amount/90))) for v in range(256)])
    base=ImageChops.add(base,Image.merge('RGB',(tex,)*3),1,-128)
    night[k]=Image.composite(Image.new('RGB',(W,W),edge),base,ball.point(lambda v:round(v*.55)))
os.makedirs(cat,exist_ok=True)
json.dump({"info":{"author":"xcode","version":1},"properties":{"provides-namespace":True}},open(cat+'Contents.json','w'),indent=2)
total=0
for i in range(32):
    ph=Image.open(src+f'moon{i:02d}.jpg').convert('L')
    # The disc fills the picture: cut to its edge, then spread the edge outwards so clipping to a circle never shows black.
    ph=ph.crop((4,4,636,636)).resize((W,W),Image.LANCZOS).rotate(-142,resample=Image.BICUBIC)
    m=Image.new('L',(W,W),0); ImageDraw.Draw(m).ellipse((7,7,W-7,W-7),fill=255)
    big=ph.resize((round(W*1.05),)*2,Image.LANCZOS); o=(big.width-W)//2; big=big.crop((o,o,o+W,o+W))
    ph=Image.composite(ph,big,m)
    lit=Image.merge('RGB',(ph,ph,ph)).point(lut); a=ph.point(alpha)
    d=cat+f'{i:02d}.imageset/'; os.makedirs(d,exist_ok=True)
    for k,suffix in (('l',''),('d','-dark')):
        im=Image.composite(lit,night[k],a).resize((SIZE,SIZE),Image.LANCZOS)
        im.save(d+f'moon{i:02d}{suffix}.jpg',quality=Q,subsampling=2,optimize=True); total+=os.path.getsize(d+f'moon{i:02d}{suffix}.jpg')
    json.dump({"images":[{"filename":f"moon{i:02d}.jpg","idiom":"universal","scale":"3x"},{"appearances":[{"appearance":"luminosity","value":"dark"}],"filename":f"moon{i:02d}-dark.jpg","idiom":"universal","scale":"3x"}],"info":{"author":"xcode","version":1}},open(d+'Contents.json','w'),indent=2)
print('bytes',total)
