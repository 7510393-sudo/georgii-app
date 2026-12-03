# Варианты значка по правилам подбора цвета: слои из готовой тёмной иконки,
# цвета — в OKLCH (ровные ступени светлоты), без фактуры и затёртых краёв.
import sys, numpy as np
from PIL import Image, ImageFilter, ImageDraw
D, OUT = sys.argv[1], sys.argv[2]
K = np.asarray(Image.open(D + '/тёмная.png').convert('RGB')).astype(float)
N = 1024

def oklch(L, C, h):
    a, b = C*np.cos(np.radians(h)), C*np.sin(np.radians(h))
    l_, m_, s_ = L + 0.3963377774*a + 0.2158037573*b, L - 0.1055613458*a - 0.0638541728*b, L - 0.0894841775*a - 1.2914855480*b
    l, m, s = l_**3, m_**3, s_**3
    rgb = np.array([4.0767416621*l - 3.3077115913*m + 0.2309699292*s,
                    -1.2684380046*l + 2.6097574011*m - 0.3413193965*s,
                    -0.0041960863*l - 0.7034186147*m + 1.7076147010*s])
    rgb = np.clip(rgb, 0, 1)
    return 255*np.where(rgb <= 0.0031308, 12.92*rgb, 1.055*rgb**(1/2.4) - 0.055)

# --- слои
bg0 = np.array([0x2F, 0x4A, 0x6B], float)
dist = np.linalg.norm(K - bg0, axis=2)
def outside(free):
    # всё, до чего можно дойти от угла по `free` (заливка; floodfill Pillow 13 молчит)
    from collections import deque
    seen = np.zeros_like(free); q = deque([(0, 0)]); seen[0, 0] = True
    while q:
        y, x = q.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            v, u = y + dy, x + dx
            if 0 <= v < N and 0 <= u < N and free[v, u] and not seen[v, u]:
                seen[v, u] = True; q.append((v, u))
    return seen
Lt = np.asarray(Image.open(D + '/светлая.png').convert('RGB')).astype(float)
blue = (Lt[..., 2] - Lt[..., 0] + 40) / 100          # 1 — синий рисунок, 0 — бумага
front = blue > 0.85                                   # передняя карточка и улыбка — полным синим
card = ~outside(~front)                               # всё внутри её контура
card = np.asarray(Image.fromarray((card*255).astype('uint8')).filter(ImageFilter.MinFilter(5))
                  .filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.5))) > 127
near = np.asarray(Image.fromarray((card*255).astype('uint8')).filter(ImageFilter.MaxFilter(9))) > 127
# задние карточки — только верхние контуры над передней
ys = np.arange(N)[:, None]
top = np.argmax(card, axis=0); top = np.where(card.any(axis=0), top, N)
clean = np.asarray(Image.fromarray((np.where(blue < 0.3, 0, np.clip(blue, 0, 1))*255).astype('uint8')).filter(ImageFilter.MedianFilter(7))) / 255
outline = clean * (~near) * (ys < top[None, :] - 4)
outline = np.asarray(Image.fromarray((outline*255).astype('uint8')).filter(ImageFilter.GaussianBlur(0.7))) / 255
face = card & (blue > 0.5) & ~np.asarray(Image.fromarray((~card*255).astype('uint8')).filter(ImageFilter.MaxFilter(71))).astype(bool)
face = np.asarray(Image.fromarray((face*255).astype('uint8')).filter(ImageFilter.GaussianBlur(0.8))) / 255
cardA = np.asarray(Image.fromarray((card*255).astype('uint8')).filter(ImageFilter.GaussianBlur(1.0))) / 255
shadow = np.asarray(Image.fromarray((card*255).astype('uint8')).transform((N, N), Image.AFFINE, (1, 0, 0, 0, 1, -14)).filter(ImageFilter.GaussianBlur(22))) / 255

def lerp(a, b, t): return a*(1-t[..., None]) + b*t[..., None]
def grad(top_c, bot_c):
    t = np.linspace(0, 1, N)[:, None] * np.ones((1, N))
    return lerp(np.broadcast_to(top_c, (N, N, 3)), np.broadcast_to(bot_c, (N, N, 3)), t)

# Тонкий контур по внешнему краю передней карточки (3.12, автор; у задних
# убран — «выглядит так себе»): ~6 точек из 1024, около пикселя на экране.
def dil(m, k): return np.asarray(Image.fromarray((m*255).astype('uint8')).filter(ImageFilter.MaxFilter(k))) > 127
def soft(m): return np.asarray(Image.fromarray((m*255).astype('uint8')).filter(ImageFilter.GaussianBlur(0.9))) / 255
ring_card = soft(dil(card, 13) & ~card)

def make(bg_top, bg_bot, line, card_top, card_bot, face_c, shade=0.28, edge=None):
    img = grad(bg_top, bg_bot)
    img = lerp(img, np.broadcast_to(line, (N, N, 3)), outline)
    img = lerp(img, np.zeros((N, N, 3)), shadow*shade*(1-cardA))
    if edge is not None: img = lerp(img, np.broadcast_to(edge, (N, N, 3)), ring_card)
    img = lerp(img, grad(card_top, card_bot), cardA)
    img = lerp(img, np.broadcast_to(face_c, (N, N, 3)), face)
    return Image.fromarray(np.clip(img, 0, 255).astype('uint8'))

V = {
 # Ж: наш синий, но чище (насыщенность выше), свет сверху; карточка гладкая кремовая — дополнительный к синему
 'Ж-синяя-гладкая': make(oklch(.50, .095, 255), oklch(.40, .085, 258), oklch(.80, .045, 250),
                         oklch(.975, .022, 85), oklch(.93, .035, 80), oklch(.42, .09, 256)),
 # З: светлее и ярче синий, как у «Файлов» и почты, — заметнее на обоях
 'З-синяя-яркая': make(oklch(.62, .13, 252), oklch(.50, .14, 256), oklch(.86, .05, 250),
                       oklch(.985, .015, 85), oklch(.95, .025, 80), oklch(.50, .14, 256)),
 # И: тёплая, но без старины: синий фон тёмный, карточка тёплая с оранжевым — пара «дополнительных»
 'И-синяя-тёплая-карточка': make(oklch(.46, .09, 255), oklch(.37, .08, 258), oklch(.78, .04, 250),
                                 oklch(.95, .045, 78), oklch(.89, .065, 70), oklch(.40, .09, 256)),
}
EDGE = oklch(.24, .07, 258)                             # тёмно-синий, темнее фона
V['Ж2-гладкая-с-контуром'] = make(oklch(.50, .095, 255), oklch(.40, .085, 258), oklch(.80, .045, 250),
                                  oklch(.975, .022, 85), oklch(.93, .035, 80), oklch(.42, .09, 256), edge=EDGE)
V['И2-тёплая-с-контуром'] = make(oklch(.46, .09, 255), oklch(.37, .08, 258), oklch(.78, .04, 250),
                                 oklch(.95, .045, 78), oklch(.89, .065, 70), oklch(.40, .09, 256), edge=EDGE)
V['З2-ярче-с-контуром'] = make(oklch(.62, .13, 252), oklch(.50, .14, 256), oklch(.86, .05, 250),
                              oklch(.985, .015, 85), oklch(.95, .025, 80), oklch(.50, .14, 256), edge=oklch(.30, .09, 258))
# К (3.12, автор): как З, карточка белая, без контура, фон с переходом
V['К-ярче-белая-карточка'] = make(oklch(.62, .13, 252), oklch(.50, .14, 256), oklch(.86, .05, 250),
                                  oklch(1.0, 0, 0), oklch(.97, .006, 250), oklch(.50, .14, 256))
# К — тёмный вид для тёмной темы iPhone: тот же рисунок, приглушённый
V['К-тёмный-вид'] = make(oklch(.30, .06, 254), oklch(.20, .045, 258), oklch(.55, .06, 250),
                         oklch(.92, .004, 250), oklch(.85, .008, 250), oklch(.40, .10, 256), shade=0.5)
for k, im in V.items(): im.save(f'{OUT}/{k}.png')
# Тёмный вид iOS 18: рисунок на почти чёрном; тонированный — серый
dark = make(oklch(.25, .03, 255), oklch(.18, .02, 255), oklch(.55, .05, 250),
            oklch(.80, .03, 85), oklch(.74, .04, 80), oklch(.25, .03, 255), shade=0.5)
dark.save(f'{OUT}/Ж-тёмный-вид.png')
V['Ж-синяя-гладкая'].convert('L').save(f'{OUT}/Ж-серый-вид.png')
