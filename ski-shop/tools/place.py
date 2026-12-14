# Обрезает вырезанный PNG по предмету и кладёт на светлый фон: python3 tools/place.py in.png out.jpg
import sys
from PIL import Image
im = Image.open(sys.argv[1]).convert('RGBA')
# убрать остатки коричневой плитки: красный заметно больше синего, не чёрное
px = im.load()
for y in range(im.height):
    for x in range(im.width):
        r, g, b, al = px[x, y]
        if al and r > 55 and r - b > 22 and r >= g:
            px[x, y] = (r, g, b, 0)
a = im.split()[3].point(lambda v: 255 if v > 40 else 0)
x0, y0, x1, y1 = a.getbbox()
p = round(max(x1 - x0, y1 - y0) * 0.06)
im = im.crop((max(0, x0 - p), max(0, y0 - p), min(im.width, x1 + p), min(im.height, y1 + p)))
bg = Image.new('RGBA', im.size, (242, 242, 240, 255))
bg.alpha_composite(im)
bg = bg.convert('RGB')
bg.thumbnail((1600, 1600))
bg.save(sys.argv[2], quality=88)
print(sys.argv[2], bg.size)
