from device import *
import json,xml.etree.ElementTree as ET
def obs(d):
 f=('/sdcard/' if d.a else '/data/local/tmp/')+'tk'+uuid.uuid4().hex+('.xml' if d.a else '.json')
 d.shell(('uiautomator dump ' if d.a else 'uitest dumpLayout -p ')+f)
 raw=d.shell('cat '+f); d.shell('rm '+f)
 def flatten(h):
  yield h.get('attributes',{})
  for c in h.get('children',[]):yield from flatten(c)
 nodes=[i.attrib for i in ET.fromstring(raw).iter()] if d.a else list(flatten(json.loads(raw)))
 for i in nodes:
  t=i.get('text','')
  if i.get('type') in ['TextInput','Button'] or i.get('class','').endswith('EditText') or t in ['登录','注册','相互记','暂无 Todo','新建 Todo','允许','Allow','取消','网络错误','完成','创建','个人资料','用邀请码加入','服务地址','账户','协作邀请']:
   print(d.n,i.get('class',i.get('type')),i.get('bounds'),t if t in ['登录','注册','相互记','暂无 Todo','新建 Todo','允许','Allow','取消','网络错误','完成','创建','个人资料','用邀请码加入','服务地址','账户','协作邀请','http://127.0.0.1:18742'] else len(t),i.get('enabled'))
both(obs)
