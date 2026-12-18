from device import *
import urllib.request as url,json,secrets
from pathlib import Path
host='http://127.0.0.1:18742'
def api(token,path,**kw):
 req=url.Request(host+path,json.dumps(kw).encode() if path!='/state' else None,{'Content-Type':'application/json','Authorization':'Bearer '+token})
 with url.urlopen(req,timeout=6) as r:return json.load(r)
tokens={};todo={};pw={};users={};leases={}
for n in ['a','h','partner']:
 pw[n]=''.join(secrets.choice('123456789') for _ in range(8))
 users[n]={'a':'qa17','h':'qh17','partner':'Zhou'}[n]
 tokens[n]=api('','/register',username=users[n],password=pw[n])['token']
def login(d):
 n=d.n
 if d.a:
  d.act('text '+users[n]);d.tap(300,850);time.sleep(.5)
  d.act('keyevent '+' '.join(str(7+int(k)) for k in pw[n]))
 else:
  d.act('inputText 410 697 '+users[n]);d.tap(350,880);time.sleep(.5)
  for k in pw[n]: d.key(2000+int(k))
 time.sleep(.6);d.back()
def seed(n,mode):
 t=tokens[n];p=tokens['partner']
 if mode=='empty':todo[n]=api(t,'/todos',title='周末采购')['id'];return
 path='/todos/'+todo[n]
 if mode=='items':
  for line in ['采购牛奶\n要无糖','带袋','苹果','面包','茶叶','纸巾']:api(t,path+'/items',text=line,requestId=uuid.uuid4().hex)
 if mode=='invite':
  x=api(p,'/todos',title='周末野餐')['id']
  api(p,'/todos/'+x+'/invites',username=users[n])
 if mode=='share':
  i=api(t,path+'/invites',username=users['partner'])['invite']['id']
  api(p,'/invites/'+i+'/accept')
 if mode=='lock': leases[n]=api(p,path+'/lock')['lease']
 if mode=='unlock':api(p,path+'/unlock',lease=leases[n])
 if mode=='archive':api(t,path+'/archive')
 if mode=='count':print(n,len(api(t,'/state')['todos']),flush=True)
both(login)
print('ready',flush=True)
for _ in range(2400):
 f=Path('action.txt')
 if f.exists():
  action=f.read_text('utf-8-sig').strip();f.unlink()
  if action=='end':break
  try:
   for n in ['a','h']:seed(n,action)
   print('done',action,flush=True)
  except Exception as e:print(type(e).__name__,str(e),flush=True)
 time.sleep(.5)
