# Где в видео turn-<имя>.mp4 меняется картинка: python3 video-changes.py <имя> (из папки с видео)
import subprocess,sys,numpy as np
k=sys.argv[1]
t=[float(x.strip(',')) for x in subprocess.check_output(['ffprobe','-v','error','-select_streams','v','-show_entries','frame=pts_time','-of','csv=p=0',f'turn-{k}.mp4'],text=True).split()]
raw=subprocess.check_output(['ffmpeg','-v','error','-i',f'turn-{k}.mp4','-vf','scale=90:120','-fps_mode','passthrough','-f','rawvideo','-pix_fmt','rgb24','-'])
a=np.frombuffer(raw,np.uint8).reshape(-1,120,90,3).astype(np.int16); n=min(len(t),len(a)); 
d=np.abs(np.diff(a[:n],axis=0)).mean((1,2,3))
last=-9
for i in np.where(d>0.8)[0]:
    print(f'{i+1}@{t[i+1]:.2f}:{d[i]:.1f}',end='\n' if t[i+1]-last>1.2 else ' '); last=t[i+1]
print()
