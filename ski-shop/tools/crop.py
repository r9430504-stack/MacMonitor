# Вырезает фото позиций из общих снимков photos/room-*.jpg в img/<id>-<n>.jpg
# Запуск: python3 tools/crop.py  (из папки ski-shop)
from PIL import Image, ImageOps
import os

R1, R2, R3 = 'photos/room-1.jpg', 'photos/room-2.jpg', 'photos/room-3.jpg'
k = 1.01  # room-1 размечен на уменьшенной копии

def r1(a, b, c, d):
    return (R1, (round(a*k), round(b*k), round(c*k), round(d*k)))

CROPS = {
  'ski-yellow': [r1(720, 775, 1120, 1005)],
  'ski-teal':   [r1(245, 825, 700, 945)],
  'ski-joy':    [r1(270, 920, 840, 1040)],
  'ski-mint':   [r1(250, 1010, 920, 1170), (R2, (820, 675, 910, 925))],
  'ski-atomic': [r1(205, 1145, 1035, 1385), (R2, (755, 680, 845, 910))],
  'ski-short':  [r1(1020, 990, 1315, 1265), (R2, (670, 685, 775, 905))],
  'pole-black': [(R2, (395, 685, 475, 865))],
  'pole-red':   [(R2, (465, 685, 550, 865))],
  'pole-white': [(R2, (555, 685, 610, 865))],
  'pole-teal':  [(R2, (595, 695, 670, 865))],
  'boots-blue': [(R2, (1100, 870, 1260, 1010)), r1(195, 1390, 475, 1690)],
  'boots-white':[(R2, (1160, 940, 1380, 1120))],
  'boots-black':[(R2, (1180, 1050, 1512, 1720))],
  'boots-red':  [(R2, (1270, 1480, 1512, 1820))],
  'helmet-dark':  [(R2, (400, 1410, 575, 1610))],
  'helmet-white': [(R2, (565, 1430, 745, 1650))],
  'helmet-red':   [(R2, (785, 1460, 950, 1650)), r1(650, 1360, 810, 1530)],
  'helmet-black': [(R2, (930, 1470, 1155, 1710)), r1(505, 1390, 670, 1580)],
  'helmet-lilac': [(R2, (1090, 1470, 1300, 1690))],
  'case-head-white':  [(R2, (220, 935, 1065, 1075))],
  'case-elan':        [(R2, (260, 1045, 1120, 1160))],
  'case-black':       [(R2, (15, 1140, 1260, 1340))],
  'case-head-yellow': [(R2, (100, 1290, 1225, 1500))],
  'bootbag-salomon':  [(R3, (695, 1200, 1115, 1570)), (R2, (595, 525, 720, 655))],
  'bootbag-fischer':  [(R3, (1080, 1235, 1380, 1650))],
  'bootbag-black':    [(R3, (1325, 1260, 1512, 1600)), (R2, (385, 515, 600, 645))],
  'gloves':  [(R2, (280, 870, 710, 985)), (R3, (800, 690, 1060, 760))],
  'goggles': [(R2, (715, 880, 1085, 980))],
  'small':   [(R2, (25, 870, 300, 985)), (R3, (1040, 690, 1200, 780))],
}

os.makedirs('img', exist_ok=True)
cache = {}
for id_, lst in CROPS.items():
    for n, (src, box) in enumerate(lst, 1):
        im = cache.get(src) or ImageOps.exif_transpose(Image.open(src)).convert('RGB')
        cache[src] = im
        im.crop(box).save(f'img/{id_}-{n}.jpg', quality=90)
print('ok', sum(len(v) for v in CROPS.values()))
