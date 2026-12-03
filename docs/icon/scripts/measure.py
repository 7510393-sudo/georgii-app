# Мерки значка: яркость, насыщенность, контраст рисунка и фона, края, серое.
import sys, colorsys, numpy as np
from PIL import Image
def lum(c):
    c = c/255; c = np.where(c <= 0.03928, c/12.92, ((c+0.055)/1.055)**2.4)
    return 0.2126*c[...,0] + 0.7152*c[...,1] + 0.0722*c[...,2]
def ratio(a, b):
    la, lb = sorted([a, b], reverse=True); return (la+0.05)/(lb+0.05)
for f in sys.argv[1:]:
    im = np.asarray(Image.open(f).convert('RGB')).astype(float)
    L = lum(im)
    hsv = np.array([colorsys.rgb_to_hsv(*(p/255)) for p in im[::16, ::16].reshape(-1, 3)])
    # фон — середина краёв, рисунок — самые контрастные к фону 5 %
    edge = np.concatenate([im[40:60, 300:724].reshape(-1, 3), im[300:724, 40:60].reshape(-1, 3)])
    centre = im[380:620, 380:620].reshape(-1, 3)
    bgL = lum(centre).mean() if False else np.median(lum(im[200:260, 200:260].reshape(-1,3)))
    d = np.abs(L - bgL).ravel(); figL = L.ravel()[d >= np.percentile(d, 97)].mean()
    corner = lum(im[10:60, 10:60].reshape(-1, 3)).mean()
    small = np.asarray(Image.open(f).convert('L').resize((60, 60), Image.LANCZOS)).astype(float)
    print(f"{f.split('/')[-1]:32s} яркость {L.mean():.2f}  насыщ. {hsv[:,1].mean():.2f}  "
          f"контраст рисунка {ratio(figL, bgL):.1f}:1  край/середина {corner/max(bgL,1e-3):.2f}  "
          f"разброс в 60 px {small.std():.0f}")
