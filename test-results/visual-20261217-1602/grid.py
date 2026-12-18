import sys
from PIL import Image,ImageDraw
from pathlib import Path
mode=sys.argv[1];ks=sys.argv[2:]
sz=int(sys.argv[3]) if mode=='one' else 210
if mode=='one':ks=[ks[0]]
cols=['ref-a','a','ref-h','h'] if mode in ('one','all') else (['ref-a','ref-h'] if mode=='ref' else ['a','h'])
H=round(2.23*sz)
out=Image.new('RGB',((sz+3)*len(cols),(H+18)*len(ks)),'#aaa')
for i,k in enumerate(ks):
 for j,n in enumerate(cols):
  f=f'{n}-{k}.png';x=j*(sz+3);y=i*(H+18)
  ImageDraw.Draw(out).text((x+4,y),f,fill='#111')
  if not Path(f).exists():continue
  im=Image.open(f)
  if n=='a':im=im.crop((0,0 if k=='scan' else 63,1080,2337))
  if n=='h':im=im.crop((0,136,1280,2734))
  im.thumbnail((sz,H));out.paste(im,(x,y+18))
out.save('grid.png')

