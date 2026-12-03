import sys, numpy as np
from PIL import Image, ImageDraw, ImageFont, ImageFilter
D, S = sys.argv[1], sys.argv[2]
L = np.asarray(Image.open(D+'/светлая.png').convert('RGB')).astype(float)
K = np.asarray(Image.open(D+'/тёмная.png').convert('RGB')).astype(float)
# рисунок светлой иконки: синее против тёплой бумаги
a0 = np.clip((L[...,2]-L[...,0]+40)/100, 0, 1)
a0 = np.where(a0 < 0.3, 0, a0)
m = Image.fromarray((a0*255).astype('uint8')).filter(ImageFilter.MedianFilter(7)).filter(ImageFilter.GaussianBlur(0.8))
a = (np.asarray(m).astype(float)/255)[...,None]
def hexc(h): return np.array([int(h[i:i+2],16) for i in (1,3,5)], float)
def flat(bg, ink, grad=0.0):
    h = np.linspace(-1,1,1024)[:,None,None]
    base = hexc(bg) * (1 + grad*h*-1)   # чуть светлее сверху
    img = base*(1-a) + hexc(ink)*a
    return np.broadcast_to(img,(1024,1024,3))
def shift_bg(img, src, dst):
    d = np.linalg.norm(img-hexc(src), axis=2)
    w = np.clip(1-d/60, 0, 1)[...,None]
    return img + (hexc(dst)-hexc(src))*w
V = {
 'А — сейчас, бумага': L,
 'Б — синяя: тёмная как главная': K,
 'В — синяя, светлый рисунок': flat('#2F4A6B', '#F3EBDD', 0.10),
 'Г — ярче синяя, карточка': shift_bg(K, '#2F4A6B', '#3D6FA8'),
 'Д — светлая, без старины': flat('#F7F2E8', '#2F4A6B', 0.03),
 'Е — белая с синим': flat('#FFFFFF', '#2F5FA0', 0.0),
}
def rounded(im, size):
    im = im.resize((size,size), Image.LANCZOS)
    m = Image.new('L',(size*4,size*4),0)
    ImageDraw.Draw(m).rounded_rectangle([0,0,size*4-1,size*4-1], radius=int(size*4*0.2237), fill=255)
    out = Image.new('RGBA',(size,size)); out.paste(im,(0,0),m.resize((size,size),Image.LANCZOS)); return out
font = ImageFont.truetype('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf', 26) if __import__('os').path.exists('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf') else ImageFont.load_default()
W, cols = 1530, 3
sheet = Image.new('RGB',(W, 2*400+30), '#E9E6E1')
dr = ImageDraw.Draw(sheet)
for i,(name,arr) in enumerate(V.items()):
    im = Image.fromarray(np.clip(arr,0,255).astype('uint8'))
    im.save(f'{S}/v-{i}.png')
    x, y = 30+(i%cols)*505, 25+(i//cols)*400
    sheet.paste(rounded(im,300),(x,y),rounded(im,300))
    # как на главном экране: маленькая на светлых и тёмных обоях
    for j,bgc in enumerate(['#CFD8E3','#1C1F26']):
        bx = x+320; by = y+20+j*150
        dr.rounded_rectangle([bx,by,bx+130,by+130], 18, fill=bgc)
        s=rounded(im,90); sheet.paste(s,(bx+20,by+20),s)
    dr.text((x,y+320), name, fill='#222', font=font)
sheet.save(f'{S}/иконка-варианты.png')
