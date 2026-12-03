import re,base64
src=open('../min/make.py').read()
exec(re.search(r"def _card\(.*?(?=\ndef grad)",src,re.S).group(0))
H='<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" width="1024" height="1024" viewBox="0 0 1024 1024">'
def img(f): return 'data:image/png;base64,'+base64.b64encode(open(f,'rb').read()).decode()
P=img('../paper-1024.png'); B=img('paper-burnt.png')
def cards():
    out=[]
    for i in range(3):
        k=0.84**i; w=620*k; h=w*0.62; x=512-w/2; y=480-i*115
        out.append((_card(x,y,w,h,w*0.38,w*0.11,w*0.06,x+w*0.06),k))
    return out
FACE='<path d="M352 640 Q402 598 452 640 M572 640 Q622 598 672 640" fill="none" stroke="{c}" stroke-width="26" stroke-linecap="round"/><path d="M332 718 Q512 838 692 718" fill="none" stroke="{c}" stroke-width="26" stroke-linecap="round"/>'
def on_paper(bgimg,ink,ops=(1,.6,.35)):
    s=H+f'<image href="{bgimg}" width="1024" height="1024"/>'
    c=cards()
    for i in (2,1):
        if i==1: s+=f'<clipPath id="c1"><path d="{c[1][0]}"/></clipPath><image href="{bgimg}" width="1024" height="1024" clip-path="url(#c1)"/>'
        s+=f'<path d="{c[i][0]}" fill="none" stroke="{ink}" stroke-width="{26*c[i][1]}" opacity="{ops[i]}"/>'
    s+=f'<clipPath id="f"><path d="{c[0][0]}"/></clipPath><image href="{bgimg}" width="1024" height="1024" clip-path="url(#f)"/>'
    s+=f'<path d="{c[0][0]}" fill="none" stroke="{ink}" stroke-width="26"/>'
    return s+FACE.format(c=ink)+'</svg>'
def paper_card(bg,ink,face,ops=(1,.6,.35),cardimg=None):
    s=H+f'<rect width="1024" height="1024" fill="{bg}"/>'
    c=cards()
    for i in (2,1):
        s+=f'<path d="{c[i][0]}" fill="{bg if i==1 else "none"}" stroke="none"/><path d="{c[i][0]}" fill="none" stroke="{ink}" stroke-width="{26*c[i][1]}" opacity="{ops[i]}"/>'
    s+=f'<clipPath id="f"><path d="{c[0][0]}"/></clipPath><image href="{cardimg or P}" width="1024" height="1024" clip-path="url(#f)"/>'
    s+=f'<path d="{c[0][0]}" fill="none" stroke="{ink}" stroke-width="22"/>'
    return s+FACE.format(c=face)+'</svg>'
I={
 '1-paper-brand-ink':on_paper(P,'#2F4A6B'),
 '2-paper-burnt-brown':on_paper(B,'#4A3520'),
 '3-paper-burnt-brand':on_paper(B,'#2F4A6B'),
 '4-black-paper-card':paper_card('#14161A','#EAD7B0','#2B2A2A',cardimg=P),
 '5-brand-paper-card':paper_card('#2F4A6B','#EAD7B0','#2F4A6B',cardimg=P),
 '6-paper-dark-ink':on_paper(P,'#22201C'),
}
for k,v in I.items(): open(k+'.svg','w').write(v)
