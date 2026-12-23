"""Side-by-side sheet of screenshots: montage.py out.jpg height img1 img2 ..."""
import sys
from PIL import Image, ImageDraw
out, h = sys.argv[1], int(sys.argv[2]); ims = []
for p in sys.argv[3:]:
    im = Image.open(p).convert('RGB'); im = im.resize((round(im.width * h / im.height), h), Image.LANCZOS)
    c = Image.new('RGB', (im.width, h + 22), 'white'); c.paste(im, (0, 22)); ImageDraw.Draw(c).text((4, 5), p.replace('\\', '/').split('/')[-1], fill='black'); ims.append(c)
w = sum(i.width for i in ims) + 10 * (len(ims) - 1); s = Image.new('RGB', (w, h + 22), 'white'); x = 0
for i in ims: s.paste(i, (x, 0)); x += i.width + 10
s.save(out, quality=88); print(s.size)
