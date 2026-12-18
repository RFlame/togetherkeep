from PIL import Image,ImageDraw
import sys
keys=sys.argv[1:]
out=Image.new('RGB',(len(keys)*225,521),'white')
for i,k in enumerate(keys):
 im=Image.open("h-"+k+".png")
 im.thumbnail((222,495))
 out.paste(im,(225*i,24))
 ImageDraw.Draw(out).text((225*i+6,4),k,fill='black')
out.save("hproof.png")
