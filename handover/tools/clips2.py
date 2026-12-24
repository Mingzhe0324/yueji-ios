"""A looping clip cut from several stretches of single frames, and a still.
Usage: clips2.py OUTBASE STILL SEGMENT...   SEGMENT = FOLDER,FIRST,LAST,MS,HOLD_MS   STILL = index of the picture to keep (-1 the last)."""
from PIL import Image, ImageChops
import os, sys
SIZE = (360, 780)
out, still = sys.argv[1], int(sys.argv[2])
frames, times = [], []
for segment in sys.argv[3:]:
    src, first, last, ms, hold = segment.rsplit(',', 4)
    for i in range(int(first), int(last) + 1):
        im = Image.open(os.path.join(src, f'{i:03d}.jpg')).convert('RGB')
        h = round(im.width * SIZE[1] / SIZE[0])
        im = im.crop((0, 0, im.width, min(im.height, h))).resize(SIZE, Image.LANCZOS)
        if frames and ImageChops.difference(im.convert('L').resize((90, 195)), frames[-1].convert('L').resize((90, 195))).getextrema()[1] < 6: times[-1] += int(ms); continue
        frames.append(im); times.append(int(ms))
    times[-1] += int(hold)
frames[0].save(out + '.webp', save_all=True, append_images=frames[1:], duration=times, loop=0, quality=66, method=4)
frames[still].save(out + '.jpg', quality=82)
print(os.path.basename(out), len(frames), 'pictures', sum(times), 'ms', os.path.getsize(out + '.webp') // 1024, 'KB', times)
