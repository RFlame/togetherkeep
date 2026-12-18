import os,sys,subprocess as sp,time,uuid,concurrent.futures as cf
from PIL import Image
def call(args,stdin=None):
 p=sp.run(args,input=stdin,stdout=sp.PIPE,stderr=sp.PIPE,timeout=18)
 if p.returncode:raise RuntimeError('device command failed '+str(p.returncode))
 return p.stdout.decode('utf8','replace')
class D:
 def __init__(s,n):
  s.n=n;s.a=n=='a';s.cmd=['adb','-s','emulator-5554'] if s.a else ['hdc','-t','127.0.0.1:5557']
 def shell(s,cmd):return call(s.cmd+['shell',cmd])
 def act(s,cmd):return s.shell(('input ' if s.a else 'uitest uiInput ')+cmd)
 def tap(s,x,y):s.act(('tap' if s.a else 'click')+f' {x} {y}')
 def key(s,k):s.act(('keyevent ' if s.a else 'keyEvent ')+str(k))
 def back(s):s.key('4' if s.a else 'Back')
 def shot(s,name):
  time.sleep(.64)
  f=('/sdcard/' if s.a else '/data/local/tmp/')+'tkv'+uuid.uuid4().hex+'.png'
  path=s.n+'-'+name+'.png'
  s.shell(('screencap -p ' if s.a else 'uitest screenCap -p ')+f)
  call(s.cmd+(['pull'] if s.a else ['file','recv'])+[f,os.path.abspath(path)])
  s.shell('rm '+f)
  with Image.open(path) as im:
   im.thumbnail((360,810));im.save('p'+s.n+'.png')
 def do(s,actions):
  for act in actions.split():
   if act=='b':s.back()
   elif act[0]=='@':time.sleep(float(act[1:]))
   elif act[0]=='!':s.shot(act[1:])
   elif act[0]=='~':
    x,y=act[1:].split(',');s.act(f'swipe {x} {y} {x} {y} 700' if s.a else f'longClick {x} {y}')
   else:s.tap(*act.split(','))
def both(fn):
 with cf.ThreadPoolExecutor(2) as ex:list(ex.map(fn,[D('a'),D('h')]))
if __name__=='__main__':both(lambda d:d.do(sys.argv[1 if d.a else 2]))
