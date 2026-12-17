# Force exact App Store pixel size and drop any alpha channel.
import sys
from PIL import Image
path, w, h = sys.argv[1], int(sys.argv[2]), int(sys.argv[3])
im = Image.open(path).convert('RGB')
if im.size != (w, h):
    im = im.crop((0, 0, min(w, im.width), min(h, im.height)))
    if im.size != (w, h):
        im = im.resize((w, h), Image.LANCZOS)
im.save(path, 'PNG', optimize=True)
print(path.split('/export/')[-1], im.size, im.mode)
