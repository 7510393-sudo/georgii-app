# Лист кадров: python3 video-sheet.py <имя> <кадр от> <до> <шаг> <куда.png> (из папки с видео)
import subprocess,sys
from PIL import Image,ImageDraw
k,a,b,step,out=sys.argv[1],int(sys.argv[2]),int(sys.argv[3]),int(sys.argv[4]),sys.argv[5]
raw=subprocess.check_output(['ffmpeg','-v','quiet','-i',f'turn-{k}.mp4','-vf',f"select='between(n,{a},{b})',scale=198:264",'-fps_mode','passthrough','-f','rawvideo','-pix_fmt','rgb24','-'])
n=len(raw)//(198*264*3); fs=[Image.frombytes('RGB',(198,264),raw[i*198*264*3:(i+1)*198*264*3]) for i in range(n)][::step]
c=9;r=-(-len(fs)//c);o=Image.new('RGB',(c*202,r*282),'red');d=ImageDraw.Draw(o)
for i,f in enumerate(fs):
    x,y=i%c*202,i//c*282;o.paste(f,(x,y+16));d.text((x+3,y+2),str(a+i*step),fill='white')
o.save(out);print(o.size)
