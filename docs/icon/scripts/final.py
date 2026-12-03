exec(open('make.py').read().split("def on_paper")[0])
def mix(a,b,t):
    a=[int(a[i:i+2],16) for i in (1,3,5)]; b=[int(b[i:i+2],16) for i in (1,3,5)]
    return '#%02X%02X%02X'%tuple(round(a[i]*t+b[i]*(1-t)) for i in range(3))
PAPER='#EBDCBB'
INSET='''<filter id="inset" x="-20%" y="-20%" width="140%" height="140%">
<feFlood flood-color="#6E4520" flood-opacity="1" result="c"/>
<feComposite in="c" in2="SourceAlpha" operator="out" result="inv"/>
<feGaussianBlur in="inv" stdDeviation="34" result="b"/>
<feComposite in="b" in2="SourceAlpha" operator="in" result="sh"/>
<feMerge><feMergeNode in="SourceGraphic"/><feMergeNode in="sh"/></feMerge></filter>'''
def light():
    ink='#2F4A6B'; c=cards()
    s=H+f'<image href="{B}" width="1024" height="1024"/>'
    # задние карточки: сплошные цвета вместо прозрачности — контуры не складываются
    s+=f'<path d="{c[2][0]}" fill="none" stroke="{mix(ink,PAPER,.35)}" stroke-width="{26*c[2][1]}"/>'
    s+=f'<clipPath id="c1"><path d="{c[1][0]}"/></clipPath><image href="{B}" width="1024" height="1024" clip-path="url(#c1)"/>'
    s+=f'<path d="{c[1][0]}" fill="none" stroke="{mix(ink,PAPER,.6)}" stroke-width="{26*c[1][1]}"/>'
    s+=f'<clipPath id="f"><path d="{c[0][0]}"/></clipPath><image href="{B}" width="1024" height="1024" clip-path="url(#f)"/>'
    s+=f'<path d="{c[0][0]}" fill="none" stroke="{ink}" stroke-width="26"/>'
    return s+FACE.format(c=ink)+'</svg>'
def blue():
    bg='#2F4A6B'; ink='#EAD7B0'; c=cards()
    s=H+'<defs>'+INSET+f'<pattern id="pp" patternUnits="userSpaceOnUse" width="1024" height="1024"><image href="{P}" width="1024" height="1024"/></pattern></defs>'
    s+=f'<rect width="1024" height="1024" fill="{bg}"/>'
    s+=f'<path d="{c[2][0]}" fill="none" stroke="{mix(ink,bg,.35)}" stroke-width="{26*c[2][1]}"/>'
    s+=f'<path d="{c[1][0]}" fill="{bg}" stroke="{mix(ink,bg,.6)}" stroke-width="{26*c[1][1]}"/>'
    # передняя карточка — объёмная: края затёрты внутрь, как у светлого варианта
    s+=f'<g filter="url(#inset)"><path d="{c[0][0]}" fill="url(#pp)" stroke="{ink}" stroke-width="22"/></g>'
    return s+FACE.format(c=bg)+'</svg>'
open('final-paper.svg','w').write(light()); open('final-blue.svg','w').write(blue())
